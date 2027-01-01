import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:uuid/uuid.dart';

import '../data/businesses.dart';
import '../data/hive_database.dart';
import '../sync/photo_sync.dart';
import '../sync/sync_collections.dart';
import '../../core/l10n/l10n.dart';
import '../../features/subscription/subscription.dart';

class SyncResult {
  final bool success;
  final String message;

  /// Continue with Google for someone without an account yet: ask for the
  /// shop name, then try again with it.
  final bool needsBusinessName;
  final String? googleName;
  final String? googleEmail;

  /// Signing in stopped the account from being deleted.
  final bool deletionCancelled;

  /// The owner has several businesses: ask which one, then try again with
  /// its id.
  final List<OwnedBusiness> choices;

  /// The app went to another business on this phone; the page that asked is
  /// gone.
  final bool moved;

  const SyncResult({
    required this.success,
    required this.message,
    this.needsBusinessName = false,
    this.googleName,
    this.googleEmail,
    this.deletionCancelled = false,
    this.choices = const [],
    this.moved = false,
  });
}

/// One of the owner's businesses, as the server lists it.
class OwnedBusiness {
  final String id;
  final String name;
  final String code;

  /// Like `trial` or `active`; worked out by the server.
  final String status;
  final int daysLeft;

  /// When it's erased, if the owner asked for that.
  final DateTime? deleteAfter;

  const OwnedBusiness({
    required this.id,
    required this.name,
    this.code = '',
    this.status = '',
    this.daysLeft = 0,
    this.deleteAfter,
  });

  static List<OwnedBusiness> listFrom(Object? json) => [
        for (final b in json is List ? json : const [])
          if (b is Map)
            OwnedBusiness(
              id: '${b['id']}',
              name: '${b['business_name'] ?? ''}',
              code: '${b['code'] ?? ''}',
              status: '${b['status'] ?? ''}',
              daysLeft: b['days_left'] is int ? b['days_left'] as int : 0,
              deleteAfter:
                  DateTime.tryParse('${b['delete_after']}')?.toLocal(),
            ),
      ];
}

/// A phone signed in to the shop's account.
class SignedInPhone {
  final int id;
  final String name;

  /// This phone.
  final bool current;
  final DateTime? lastUsed;

  const SignedInPhone({
    required this.id,
    required this.name,
    required this.current,
    this.lastUsed,
  });

  factory SignedInPhone.fromJson(Map json) => SignedInPhone(
        id: json['id'] as int,
        name: '${json['name'] ?? ''}',
        current: json['current'] == true,
        lastUsed: DateTime.tryParse('${json['last_used_at']}')?.toLocal(),
      );
}

/// Keeps this phone and the shop's online account in step.
///
/// * Every local change is queued as an operation while signed in and
///   pushed to `/api/sync/push` (safe to resend: the server remembers
///   operation ids).
/// * Changes from other phones come from `/api/sync/pull?since=<cursor>`.
/// * Stock belongs to the server: phones send stock changes (+/-), so two
///   phones selling the same item both count.
/// * On first sign-in the phone pulls the account's data first, then
///   uploads whatever it has that the account doesn't.
class SyncService {
  // Settings keys.
  /// The server this business signed in to. Builds before the online
  /// server kept a typed-in address under 'sync_server_url'; that one is
  /// ignored, so a sign-in to an old test server ends (the online server
  /// refuses its pass) and the person signs in again online.
  static const serverUrlKey = 'sync_server';
  static const _kUrl = serverUrlKey;
  static const _kToken = 'sync_auth_token';
  static const _kUserName = 'sync_user_name';
  static const _kUserEmail = 'sync_user_email';
  static const _kBusiness = 'sync_business_name';
  static const _kCursor = 'sync_cursor';
  static const _kNeedsUpload = 'sync_needs_upload';
  static const _kLastSynced = 'sync_last_synced';
  static const _kUsesGoogle = 'sync_uses_google';
  static const _kHasPassword = 'sync_has_password';
  static const _kPhotoUrl = 'sync_user_photo_url';
  static const _kShopId = 'sync_shop_id';

  /// The shop whose data this is, remembered after signing out so another
  /// shop's data is never mixed into it.
  static const _kDataOf = 'sync_data_of';

  /// The account this phone was signed out of by the server (another phone
  /// did it, or the sign-in ended). Its unsent changes wait for the next
  /// sign-in.
  static const _kPausedFor = 'sync_paused_for';

  /// When the account this phone belonged to is erased, after "Delete
  /// account".
  static const _kClosingOn = 'sync_closing_on';

  /// Where live updates come from (sent with every pull); null when the
  /// server has none.
  static const liveKey = 'sync_live';

  /// The Google profile photo of the account, kept on the phone so it also
  /// shows offline (lock screen).
  static const photoKey = 'sync_user_photo';

  /// Trezora's online server. Shops never see or change it.
  static const onlineServer = 'https://api.trezorapos.co.tz';

  /// Only for trying the app against a server on a developer's computer:
  /// --dart-define=TREZORA_SERVER=http://… (never in builds for shops).
  static const _builtInServer = String.fromEnvironment('TREZORA_SERVER');

  static const String defaultServerUrl =
      _builtInServer == '' ? onlineServer : _builtInServer;

  /// Without timeouts a dead network leaves the request (and the "Syncing…"
  /// spinner) hanging forever.
  static const Duration _loginTimeout = Duration(seconds: 20);
  static const Duration _syncTimeout = Duration(seconds: 45);
  static const int _pushChunk = 200;
  static const Duration autoSyncDelay = Duration(seconds: 4);

  /// Replaced in tests.
  @visibleForTesting
  static http.Client client = http.Client();

  /// Turned off in tests that run syncs by hand.
  @visibleForTesting
  static bool autoSync = true;

  /// Name sent with sign-in so the owner can tell phones apart later.
  static String deviceName = 'Trezora phone';

  /// True while a sync runs (drives spinners).
  static final ValueNotifier<bool> busy = ValueNotifier(false);

  /// Goes up each time data from the server was saved on this phone, so
  /// screens can reload.
  static final ValueNotifier<int> dataVersion = ValueNotifier(0);

  static Timer? _autoTimer;
  static Future<SyncResult>? _running;
  static int _seq = 0;

  static Box? get _settings => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  static Box? get _queue => HiveDatabase.isOpen(HiveDatabase.syncQueueBoxName)
      ? HiveDatabase.syncQueueBox
      : null;

  static bool get isSyncing => busy.value;

  static String get serverUrl =>
      _settings?.get(_kUrl, defaultValue: defaultServerUrl) as String? ??
      defaultServerUrl;

  static String? get token => _settings?.get(_kToken) as String?;

  static bool get isConnected => token != null;

  static String get userName =>
      _settings?.get(_kUserName, defaultValue: '') as String? ?? '';

  static String get userEmail =>
      _settings?.get(_kUserEmail, defaultValue: '') as String? ?? '';

  /// The account can sign in with Google / has a password (an account made
  /// with Google has none).
  static bool get usesGoogle =>
      _settings?.get(_kUsesGoogle, defaultValue: false) == true;
  static bool get hasPassword =>
      _settings?.get(_kHasPassword, defaultValue: true) != false;

  /// The account's Google profile photo (image bytes), if it has one.
  static Uint8List? get userPhoto {
    final bytes = _settings?.get(photoKey);
    return bytes is Uint8List && bytes.isNotEmpty ? bytes : null;
  }

  static String get businessName =>
      _settings?.get(_kBusiness, defaultValue: '') as String? ?? '';

  static DateTime? get lastSynced {
    final ms = _settings?.get(_kLastSynced);
    return ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  /// The server's id of the shop whose data is open, also while signed out.
  static String? get shopId =>
      (_settings?.get(_kShopId) ?? _settings?.get(_kDataOf))?.toString();

  /// Changes made on this phone that haven't reached the server yet.
  static int get pendingCount => _queue?.length ?? 0;

  /// [pendingCount] as the shopkeeper counts: one edit is one change, though
  /// its activity line and recycle bin entry are queued too.
  static int get unsentChanges => [
        for (final op in _queue?.values ?? const [])
          if (op is Map && op['table'] != 'activity' && op['table'] != 'trash')
            op,
      ].length;

  /// Signed out by the server, with changes kept for the next sign-in.
  static bool get isPaused => _settings?.get(_kPausedFor) is String;

  /// The day the shop's account is erased, if its owner deleted it here.
  static DateTime? get closingOn =>
      DateTime.tryParse('${_settings?.get(_kClosingOn)}')?.toLocal();

  static String _accountKey(Object? shopId, Object? email) =>
      '${shopId ?? ''}|${'${email ?? ''}'.toLowerCase()}';

  // ------------------------------------------------------------ queueing

  /// Queues a change for the server. Does nothing while signed out: the
  /// first sync after signing in uploads everything anyway.
  static Future<void> queueOperation({
    required String table,
    required String action,
    required Map<String, dynamic> data,
  }) async {
    final queue = _queue;
    if (queue == null || !(isConnected || isPaused)) return;
    final opId = const Uuid().v4();
    // Hive keeps string keys sorted, so this key keeps operations in the
    // order they were made (a product is created before its stock moves).
    final key = '${DateTime.now().microsecondsSinceEpoch}'
        '-${(_seq++ % 1000000).toString().padLeft(6, '0')}';
    await queue.put(key, {
      'id': opId,
      'table': table,
      'action': action,
      'data': data,
    });
    syncSoon();
  }

  /// Saves (creates or replaces) an item on the server.
  static Future<void> record(
          String collection, String id, Map<String, dynamic> data) =>
      queueOperation(
          table: collection, action: 'upsert', data: {...data, 'id': id});

  /// Deletes an item on the server.
  static Future<void> remove(String collection, String id) =>
      queueOperation(table: collection, action: 'delete', data: {'id': id});

  /// The live-updates details from the last pull, if the server has them.
  static Map<String, dynamic>? get liveInfo {
    final v = _settings?.get(liveKey);
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  /// The server's id of this device's sign-in ("12|secret" → 12), so its
  /// own changes can be told apart from other devices'.
  static int? get tokenId => int.tryParse((token ?? '').split('|').first);

  /// Syncs run by themselves (off in tests that sync by hand).
  static bool get runsByItself => autoSync;

  /// Posts JSON to the server as the signed-in account.
  static Future<http.Response> postSignedIn(String path, Object body,
          {Duration timeout = const Duration(seconds: 15)}) =>
      client
          .post(Uri.parse('$serverUrl$path'),
              headers: _headers(token), body: jsonEncode(body))
          .timeout(timeout);

  /// Another device changed something: fetch it now, not in a few seconds.
  static void syncNow() {
    if (!autoSync || !isConnected) return;
    _autoTimer?.cancel();
    _autoTimer = Timer(const Duration(milliseconds: 300), () {
      _autoTimer = null;
      performSync();
    });
  }

  /// Starts a sync a few seconds from now (batching quick changes), when
  /// signed in.
  static void syncSoon() {
    if (!autoSync || !isConnected) return;
    _autoTimer?.cancel();
    _autoTimer = Timer(autoSyncDelay, () {
      _autoTimer = null;
      performSync();
    });
  }

  // ------------------------------------------------------------- account

  static String _clean(String url) {
    var clean = url.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (clean.isNotEmpty && !clean.contains('://')) clean = 'http://$clean';
    return clean;
  }

  static Map<String, String> _headers([String? token]) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (token != null) ...{
          'Authorization': 'Bearer $token',
          // Headers only carry plain ASCII.
          'X-Device-Name': deviceName.replaceAll(RegExp(r'[^\x20-\x7E]'), ''),
        },
      };

  static String _errorFrom(http.Response response, String fallback) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map) {
        final errors = body['errors'];
        if (errors is Map && errors.isNotEmpty) {
          final first = errors.values.first;
          if (first is List && first.isNotEmpty) return '${first.first}';
        }
        if (body['message'] is String) return body['message'] as String;
      }
    } catch (_) {}
    if (response.statusCode == 429) {
      return tr('Too many tries. Wait a minute and try again.');
    }
    return '$fallback (${response.statusCode})';
  }

  /// Signs in to an existing shop account. [serverUrl] is only for tests;
  /// the app always uses [defaultServerUrl].
  static Future<SyncResult> connect({
    String serverUrl = defaultServerUrl,
    required String email,
    required String password,
    String? businessId,
  }) =>
      _startSession(serverUrl, 'login', {
        'email': email.trim(),
        'password': password,
        ..._whichBusiness(businessId),
      });

  /// Lets the server ask which business, unless this phone knows.
  static Map<String, dynamic> _whichBusiness(String? id) => {
        'choose': true,
        if (id ?? shopId case final String known) 'business_id': known,
      };

  /// Creates a new shop account and signs this phone in.
  static Future<SyncResult> register({
    String serverUrl = defaultServerUrl,
    required String businessName,
    required String name,
    required String email,
    String? phone,
    required String password,
  }) =>
      _startSession(serverUrl, 'register', {
        'business_name': businessName.trim(),
        'name': name.trim(),
        'email': email.trim(),
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        'password': password,
      });

  /// Continue with Google: [idToken] comes from [GoogleAuth]. A new
  /// account also needs [businessName]; without one the result has
  /// `needsBusinessName` and nothing is created.
  static Future<SyncResult> signInWithGoogle({
    String serverUrl = defaultServerUrl,
    required String idToken,
    String? businessName,
    String? phone,
    String? businessId,
  }) =>
      _startSession(serverUrl, 'auth/google', {
        'id_token': idToken,
        ..._whichBusiness(businessId),
        if (businessName != null && businessName.trim().isNotEmpty)
          'business_name': businessName.trim(),
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      });

  static Future<SyncResult> _startSession(
      String url, String path, Map<String, dynamic> body) async {
    final cleanUrl = _clean(url);
    if (cleanUrl.isEmpty) {
      return SyncResult(
          success: false, message: tr('Enter the server address.'));
    }
    final http.Response response;
    try {
      response = await client
          .post(Uri.parse('$cleanUrl/api/$path'),
              headers: _headers(),
              body: jsonEncode({...body, 'device_name': deviceName}))
          .timeout(_loginTimeout);
    } on TimeoutException {
      return SyncResult(
          success: false, message: tr('The server did not respond in time.'));
    } catch (_) {
      return SyncResult(
          success: false,
          message: tr("Can't reach the server. Connect to the internet and try "
              'again.'));
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      return SyncResult(
          success: false,
          message: _errorFrom(
              response,
              path == 'register'
                  ? tr('Could not create the account')
                  : tr('Could not sign in')));
    }
    final Map data;
    try {
      data = jsonDecode(response.body) as Map;
    } catch (_) {
      return SyncResult(
          success: false, message: tr('The server sent an unexpected answer.'));
    }
    if (data['needs_business_name'] == true) {
      return SyncResult(
        success: false,
        message: tr('Enter the shop name to create the account.'),
        needsBusinessName: true,
        googleName: data['name'] as String?,
        googleEmail: data['email'] as String?,
      );
    }
    if (data['needs_business'] == true) {
      return SyncResult(
        success: false,
        message: tr('Choose which business to open.'),
        choices: OwnedBusiness.listFrom(data['businesses']),
      );
    }
    if (data['token'] is! String) {
      return SyncResult(
          success: false, message: tr('The server sent an unexpected answer.'));
    }
    final created = response.statusCode == 201;
    final google = path == 'auth/google';
    final place = _placeFor(data, created: created);
    return place == null
        ? _adopt(data, cleanUrl, created: created, google: google)
        : _enter(place, data, cleanUrl, google: google);
  }

  /// Where on this phone the business in [data] belongs, when that isn't
  /// the place that's open: it's here already, or what's open is another
  /// shop's. A shop made just now takes over what's open, so data from
  /// before it had an account (or after the old one was erased) comes along.
  static String? _placeFor(Map data, {required bool created}) {
    final shop = _tenantOf(data)['id']?.toString();
    final open = shopId;
    if (shop == null || shop == open) return null;
    final here = Businesses.byShop(shop);
    if (here != null) return here.key;
    return open == null || created ? null : Businesses.newKey();
  }

  static Map _tenantOf(Map data) =>
      data['tenant'] is Map ? data['tenant'] as Map : const {};

  /// Opens the business in [data] at [place] on this phone, signed in.
  /// [prepare] fills in what is already known about a new one.
  static Future<SyncResult> _enter(
    String place,
    Map data,
    String url, {
    bool? google,
    Future<void> Function()? prepare,
    String? welcome,
  }) async {
    final name = '${_tenantOf(data)['business_name'] ?? ''}';
    var result = const SyncResult(success: false, message: '');
    final ok = await Businesses.open(
      place,
      name: name,
      then: () async {
        await Businesses.skipSetup();
        await prepare?.call();
        result = await _adopt(data, url, google: google);
      },
      message: () => result.deletionCancelled
          ? tr('The account will not be deleted')
          : welcome,
    );
    return SyncResult(
      success: ok && result.success,
      message: result.message,
      deletionCancelled: result.deletionCancelled,
      moved: true,
    );
  }

  /// Signs the open business in with the server's answer, then syncs.
  static Future<SyncResult> _adopt(Map data, String cleanUrl,
      {bool created = false, bool? google}) async {
    final user = data['user'] is Map ? data['user'] as Map : const {};
    final tenant = _tenantOf(data);

    final settings = HiveDatabase.settingsBox;
    final old = token;
    final same = old != null &&
        tenant['id'] != null &&
        settings.get(_kShopId) == tenant['id'];
    // Changes kept since the server signed this phone out still go to the
    // same account; anything else would mix two shops.
    if (!same &&
        settings.get(_kPausedFor) !=
            _accountKey(tenant['id'], user['email'])) {
      await _queue?.clear();
    }
    if (same) unawaited(_revoke('$cleanUrl/api', old));
    await settings.deleteAll(const [_kPausedFor, _kClosingOn]);
    await settings.putAll({
      _kUrl: cleanUrl,
      _kShopId: tenant['id'],
      _kDataOf: tenant['id'],
      _kToken: '${data['token']}',
      _kUserName: '${user['name'] ?? ''}',
      _kUserEmail: '${user['email'] ?? ''}',
      _kBusiness: '${tenant['business_name'] ?? ''}',
      _kCursor: 0,
      _kNeedsUpload: true,
      PhotoSync.uploadedKey: <String>[],
      _kUsesGoogle: user['google'] == true || google == true,
      _kHasPassword: user['has_password'] != false,
    });
    await settings.delete(_kLastSynced);
    await SubscriptionStore.save(data['subscription']);
    await _savePhoto(user['photo_url']);
    await Businesses.remember();

    final sync = await performSync();
    return SyncResult(
      success: true,
      deletionCancelled: data['deletion_cancelled'] == true,
      message: sync.success
          ? (created ? tr('Account created') : tr('Signed in'))
          : tr('Signed in, but the first sync failed: {message}', {'message': sync.message}),
    );
  }

  /// Ends a sign-in this phone no longer needs. Best effort.
  static Future<void> _revoke(String api, String token) async {
    try {
      await client
          .post(Uri.parse('$api/logout'), headers: _headers(token))
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  /// Downloads the Google profile photo once (bigger than Google's default
  /// 96 px) and keeps it. Without internet or a photo it's simply left out.
  static Future<void> _savePhoto(Object? url) async {
    final settings = _settings;
    if (settings == null) return;
    if (url is! String || !url.startsWith('https://')) {
      await settings.deleteAll(const [_kPhotoUrl, photoKey]);
      return;
    }
    if (url == settings.get(_kPhotoUrl) && userPhoto != null) return;
    try {
      final big = url.replaceFirst(RegExp(r'=s\d+(-c)?$'), '=s256-c');
      final response =
          await client.get(Uri.parse(big)).timeout(const Duration(seconds: 10));
      final type = response.headers['content-type'] ?? '';
      if (response.statusCode == 200 &&
          type.startsWith('image/') &&
          response.bodyBytes.length < 2000000) {
        await settings.putAll({_kPhotoUrl: url, photoKey: response.bodyBytes});
      }
    } catch (_) {
      // Shown next time the photo can be fetched.
    }
  }

  /// Checks the account password of the signed-in owner (used to reset a
  /// forgotten owner PIN). The token made for the check is revoked again.
  static Future<SyncResult> verifyPassword(String password) async {
    if (!isConnected) {
      return SyncResult(
          success: false, message: tr('This phone is not signed in to an account.'));
    }
    final url = serverUrl;
    try {
      final response = await client
          .post(Uri.parse('$url/api/login'),
              headers: _headers(),
              body: jsonEncode({
                'email': userEmail,
                'password': password,
                if (shopId != null) 'business_id': shopId,
                'device_name': '$deviceName (PIN reset)',
              }))
          .timeout(_loginTimeout);
      if (response.statusCode != 200) {
        return SyncResult(
            success: false,
            message: _errorFrom(response, tr('Could not check the password')));
      }
      final token = (jsonDecode(response.body) as Map)['token'];
      if (token is String) {
        await _revoke('$url/api', token);
      }
      return SyncResult(success: true, message: tr('Password correct'));
    } on TimeoutException {
      return SyncResult(
          success: false, message: tr('The server did not respond in time.'));
    } catch (_) {
      return SyncResult(
          success: false,
          message: tr("Can't reach the server. Connect to the internet and try "
              'again.'));
    }
  }

  /// Checks that [idToken] (from [GoogleAuth]) belongs to the signed-in
  /// owner's Google account (used to reset a forgotten owner PIN). The token
  /// made for the check is revoked again.
  static Future<SyncResult> verifyGoogle(String idToken) async {
    if (!isConnected) {
      return SyncResult(
          success: false, message: tr('This phone is not signed in to an account.'));
    }
    final url = serverUrl;
    try {
      final response = await client
          .post(Uri.parse('$url/api/auth/google'),
              headers: _headers(),
              body: jsonEncode({
                'id_token': idToken,
                if (shopId != null) 'business_id': shopId,
                'device_name': '$deviceName (PIN reset)',
              }))
          .timeout(_loginTimeout);
      if (response.statusCode != 200) {
        return SyncResult(
            success: false,
            message: _errorFrom(response, tr('Could not check with Google')));
      }
      final data = jsonDecode(response.body) as Map;
      final token = data['token'];
      if (token is String) {
        await _revoke('$url/api', token);
      }
      final email = data['user'] is Map ? (data['user'] as Map)['email'] : null;
      if (token is! String ||
          '$email'.toLowerCase() != userEmail.toLowerCase()) {
        return SyncResult(
            success: false,
            message: tr("That Google account isn't the owner of this shop."));
      }
      return SyncResult(success: true, message: tr('Confirmed'));
    } on TimeoutException {
      return SyncResult(
          success: false, message: tr('The server did not respond in time.'));
    } catch (_) {
      return SyncResult(
          success: false,
          message: tr("Can't reach the server. Connect to the internet and try "
              'again.'));
    }
  }

  /// Signs this phone out. Data stays on the phone. With [byServer] the
  /// server already ended the sign-in: changes not sent yet are kept for
  /// the next sign-in to the same account.
  static Future<void> disconnect({bool byServer = false}) async {
    _autoTimer?.cancel();
    _autoTimer = null;
    final current = token;
    final url = serverUrl;
    if (current != null && !byServer) {
      // Signing out works offline too.
      await _revoke('$url/api', current);
    }
    final settings = _settings;
    if (settings != null) {
      if (byServer && current != null) {
        await settings.put(
            _kPausedFor, _accountKey(settings.get(_kShopId), userEmail));
      } else if (!byServer) {
        await settings.delete(_kPausedFor);
      }
      if (settings.get(_kShopId) case final Object shop) {
        await settings.put(_kDataOf, shop);
      }
      await settings.deleteAll(const [
        _kToken,
        _kShopId,
        _kUserName,
        _kUserEmail,
        _kBusiness,
        _kCursor,
        _kNeedsUpload,
        _kLastSynced,
        _kUsesGoogle,
        _kHasPassword,
        _kPhotoUrl,
        photoKey,
        PhotoSync.uploadedKey,
      ]);
    }
    if (!byServer) await _queue?.clear();
    await SubscriptionStore.clear();
  }

  // ------------------------------------------------- phones and deletion

  /// Sends a signed-in request; [onOk] reads the answer. Problems come back
  /// as a message for the shopkeeper.
  static Future<SyncResult> _ask(
    Future<http.Response> Function(String url, Map<String, String> headers)
        send, {
    required String failed,
    FutureOr<void> Function(Map body)? onOk,
  }) async {
    final current = token;
    if (current == null) {
      return SyncResult(
          success: false, message: tr('Sign in to sync with your account.'));
    }
    try {
      final response =
          await send('$serverUrl/api', _headers(current)).timeout(_loginTimeout);
      if (token != current) return _tooLate;
      if (response.statusCode == 401) {
        await disconnect(byServer: true);
        return SyncResult(
            success: false,
            message: tr('You were signed out. Sign in again to keep syncing.'));
      }
      if (response.statusCode != 200 && response.statusCode != 201) {
        return SyncResult(success: false, message: _errorFrom(response, failed));
      }
      await onOk?.call(jsonDecode(response.body) as Map);
      return const SyncResult(success: true, message: '');
    } on TimeoutException {
      return SyncResult(
          success: false, message: tr('The server did not respond in time.'));
    } on http.ClientException catch (_) {
      return SyncResult(success: false, message: _unreachable);
    } on SocketException catch (_) {
      return SyncResult(success: false, message: _unreachable);
    } catch (_) {
      return SyncResult(
          success: false, message: tr('The server sent an unexpected answer.'));
    }
  }

  /// An answer for a business that isn't open any more.
  static const _tooLate = SyncResult(success: false, message: '');

  static String get _unreachable =>
      tr("Can't reach the server. Connect to the internet and try again.");

  /// The phones signed in to this shop.
  static Future<({SyncResult result, List<SignedInPhone> phones})>
      phones() async {
    var list = const <SignedInPhone>[];
    final result = await _ask(
      (url, headers) => client.get(Uri.parse('$url/devices'), headers: headers),
      failed: tr('Could not load the phones'),
      onOk: (body) => list = [
        for (final d in body['devices'] as List)
          if (d is Map) SignedInPhone.fromJson(d),
      ],
    );
    return (result: result, phones: list);
  }

  static Future<SyncResult> signOutPhone(int id) => _ask(
        (url, headers) =>
            client.delete(Uri.parse('$url/devices/$id'), headers: headers),
        failed: tr('Could not sign the phone out'),
      );

  /// Signs out every phone of this shop except this one.
  static Future<SyncResult> signOutOtherPhones() => _ask(
        (url, headers) => client.post(
            Uri.parse('$url/devices/sign-out-others'),
            headers: headers),
        failed: tr('Could not sign the phones out'),
      );

  /// Asks the server to delete the shop's account, proven with the owner's
  /// [password] or a fresh Google [idToken]. Every phone is signed out,
  /// this one too; [closingOn] then says when the data is erased.
  static Future<SyncResult> closeAccount(
      {String? password, String? idToken}) async {
    String? on;
    final result = await _ask(
      (url, headers) => client.post(Uri.parse('$url/account/close'),
          headers: headers,
          body: jsonEncode({
            if (password != null) 'password': password,
            if (idToken != null) 'id_token': idToken,
          })),
      failed: tr('Could not delete the account'),
      onOk: (body) => on = '${body['delete_after']}',
    );
    if (!result.success) return result;
    await _settings?.put(_kClosingOn, on);
    await disconnect();
    return result;
  }

  // ---------------------------------------------------------- businesses

  /// Every business of this shop's owner.
  static Future<({SyncResult result, List<OwnedBusiness> list})>
      businesses() async {
    var list = const <OwnedBusiness>[];
    final result = await _ask(
      (url, headers) =>
          client.get(Uri.parse('$url/businesses'), headers: headers),
      failed: tr('Could not load your businesses'),
      onOk: (body) => list = OwnedBusiness.listFrom(body['businesses']),
    );
    return (result: result, list: list);
  }

  /// Registers one more business for the owner and opens it on this phone,
  /// next to the others. [prepare] saves its details once it's open.
  static Future<SyncResult> addBusiness({
    required String name,
    String? phone,
    Future<void> Function()? prepare,
  }) =>
      _openWith(
        'businesses',
        {
          'business_name': name.trim(),
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        },
        failed: tr('Could not add the business'),
        prepare: prepare,
        welcome: tr('Business added'),
      );

  /// Opens another of the owner's businesses, signed in with this one's
  /// account. Its data is downloaded if it isn't on this phone yet.
  static Future<SyncResult> openBusiness(String id) => _openWith(
        'businesses/$id/open',
        const {},
        failed: tr('Could not open the business'),
      );

  static Future<SyncResult> _openWith(
    String path,
    Map<String, dynamic> body, {
    required String failed,
    Future<void> Function()? prepare,
    String? welcome,
  }) async {
    Map? data;
    final url = serverUrl;
    final asked = await _ask(
      (api, headers) => client.post(Uri.parse('$api/$path'),
          headers: headers,
          body: jsonEncode({...body, 'device_name': deviceName})),
      failed: failed,
      onOk: (answer) => data = answer,
    );
    if (!asked.success) return asked;
    final answer = data!;
    if (answer['token'] is! String) {
      return SyncResult(
          success: false, message: tr('The server sent an unexpected answer.'));
    }
    return _enter(
      Businesses.byShop('${_tenantOf(answer)['id']}')?.key ??
          Businesses.newKey(),
      answer,
      url,
      prepare: prepare,
      welcome: welcome,
    );
  }

  /// Asks the server for the shop's subscription (Manage › Subscription,
  /// "Check now", and at start-up). Syncs bring it along too.
  static Future<SyncResult> refreshSubscription() async {
    final current = token;
    if (current == null) {
      return SyncResult(
          success: false, message: tr('Sign in to sync with your account.'));
    }
    try {
      final response = await client
          .get(Uri.parse('$serverUrl/api/subscription'),
              headers: _headers(current))
          .timeout(_loginTimeout);
      if (token != current) return _tooLate;
      if (response.statusCode == 401) {
        await disconnect(byServer: true);
        return SyncResult(
            success: false,
            message: tr('You were signed out. Sign in again to keep syncing.'));
      }
      if (response.statusCode != 200) {
        return SyncResult(
            success: false,
            message: _errorFrom(response, tr('Could not check the subscription')));
      }
      final body = jsonDecode(response.body);
      if (body is! Map || Subscription.fromJson(body['subscription']) == null) {
        return SyncResult(
            success: false,
            message: tr('The server sent an unexpected answer.'));
      }
      await SubscriptionStore.save(body['subscription']);
      return SyncResult(success: true, message: tr('Subscription is up to date'));
    } on TimeoutException {
      return SyncResult(
          success: false, message: tr('The server did not respond in time.'));
    } catch (_) {
      return SyncResult(
          success: false,
          message: tr("Can't reach the server. Connect to the internet and try "
              'again.'));
    }
  }

  // ---------------------------------------------------------------- sync

  /// Pushes this phone's changes, then pulls everyone else's. Calls made
  /// while a sync runs share its result.
  static Future<SyncResult> performSync() {
    if (!isConnected) {
      return Future.value(SyncResult(
          success: false, message: tr('Sign in to sync with your account.')));
    }
    return _running ??= _sync().whenComplete(() => _running = null);
  }

  static bool _stopping = false;

  /// Ends any request still running, so its answer can't land in another
  /// business. What wasn't sent yet stays queued.
  static Future<void> stop() async {
    _autoTimer?.cancel();
    _autoTimer = null;
    final old = client;
    if (old is IOClient) {
      client = http.Client();
      old.close();
    }
    final running = _running;
    if (running == null) return;
    _stopping = true;
    try {
      await running;
    } finally {
      _stopping = false;
      _autoTimer?.cancel();
      _autoTimer = null;
    }
  }

  static void _stopIfAsked() {
    if (_stopping) throw _Stopped();
  }

  static Future<SyncResult> _sync() async {
    _autoTimer?.cancel();
    busy.value = true;
    final settings = HiveDatabase.settingsBox;
    final url = serverUrl;
    final auth = token!;
    try {
      // Photos go up before the products that name them.
      await PhotoSync.nameOldPhotos();
      await PhotoSync.upload(client, url, _photoHeaders(auth));
      _stopIfAsked();
      var pushed = await _push(url, auth);
      final pulled = await _pull(url, auth);

      if (settings.get(_kNeedsUpload) == true) {
        await _queueLocalData(except: pulled.ids);
        await settings.put(_kNeedsUpload, false);
      }
      if (pendingCount > 0) {
        _stopIfAsked();
        await PhotoSync.upload(client, url, _photoHeaders(auth));
        pushed += await _push(url, auth);
      }
      _stopIfAsked();
      final photos = await PhotoSync.download(client, url, _photoHeaders(auth));

      await settings.put(_kLastSynced, DateTime.now().millisecondsSinceEpoch);
      if (pulled.count > 0 || photos > 0) dataVersion.value++;
      return SyncResult(
        success: true,
        message: pushed == 0 && pulled.count == 0
            ? tr('Everything is up to date')
            : tr('Synced: sent {pushed}, received {count}', {'pushed': pushed, 'count': pulled.count}),
      );
    } on _AuthExpired {
      await disconnect(byServer: true);
      return SyncResult(
          success: false,
          message: tr('You were signed out. Sign in again to keep syncing.'));
    } on TimeoutException {
      return SyncResult(
          success: false,
          message: tr('Sync timed out. Check your connection and try again.'));
    } on _ServerError catch (e) {
      return SyncResult(success: false, message: e.message);
    } catch (_) {
      return SyncResult(
          success: false,
          message: tr("Can't reach the server. Changes are kept and will be "
              'sent later.'));
    } finally {
      busy.value = false;
      if (pendingCount == 0) {
        _autoTimer?.cancel();
        _autoTimer = null;
      }
    }
  }

  static Map<String, String> _photoHeaders(String auth) =>
      {'Accept': 'application/json', 'Authorization': 'Bearer $auth'};

  static void _check(http.Response response) {
    if (response.statusCode == 401) throw _AuthExpired();
    if (response.statusCode != 200) {
      throw _ServerError(_errorFrom(response, tr('Server error')));
    }
  }

  /// Sends queued operations, oldest first. Returns how many were applied.
  static Future<int> _push(String url, String auth) async {
    final queue = HiveDatabase.syncQueueBox;
    var sent = 0;
    while (queue.isNotEmpty) {
      _stopIfAsked();
      final keyOf = <String, dynamic>{};
      final batch = <Map<String, dynamic>>[];
      for (final key in queue.keys) {
        final value = queue.get(key);
        if (value is! Map) {
          await queue.delete(key);
          continue;
        }
        final op = _plainOp(value);
        keyOf['${op['id']}'] = key;
        batch.add(op);
        if (batch.length == _pushChunk) break;
      }
      if (batch.isEmpty) break;

      final response = await client
          .post(Uri.parse('$url/api/sync/push'),
              headers: _headers(auth),
              body: jsonEncode({
                'operations': [
                  for (final op in batch)
                    {
                      'id': op['id'],
                      'table': op['table'],
                      'action': op['action'],
                      'data': op['data'],
                    },
                ],
              }))
          .timeout(_syncTimeout);
      _check(response);
      final body = jsonDecode(response.body) as Map;
      final synced = [
        for (final id in (body['synced_operations'] as List? ?? const [])) '$id'
      ];
      // Rejected operations hold data the server can never accept; drop
      // them so they don't block everything behind them.
      final rejected = [
        for (final r in (body['rejected'] as List? ?? const []))
          if (r is Map) '${r['id']}',
      ];
      await queue.deleteAll([
        for (final id in [...synced, ...rejected])
          if (keyOf.containsKey(id)) keyOf[id],
      ]);
      sent += synced.length;
      if (synced.isEmpty && rejected.isEmpty) {
        throw _ServerError(tr('The server did not accept the changes.'));
      }
    }
    return sent;
  }

  static Map<String, dynamic> _plainOp(Map op) => {
        for (final e in op.entries) '${e.key}': _plain(e.value),
      };

  static dynamic _plain(dynamic v) {
    if (v is Map)
      return {for (final e in v.entries) '${e.key}': _plain(e.value)};
    if (v is List) return v.map(_plain).toList();
    return v;
  }

  /// Saves everything changed on the server since the last pull, except
  /// items with changes still waiting to be sent from this phone.
  static Future<({int count, Set<String> ids})> _pull(
      String url, String auth) async {
    final settings = HiveDatabase.settingsBox;
    final pending = <String>{
      for (final op in HiveDatabase.syncQueueBox.values)
        if (op is Map && op['data'] is Map)
          '${op['table']}:${(op['data'] as Map)['id']}',
    };
    final ids = <String>{};
    var count = 0;
    var cursor = (settings.get(_kCursor) as int?) ?? 0;

    while (true) {
      _stopIfAsked();
      final response = await client
          .get(Uri.parse('$url/api/sync/pull?since=$cursor'),
              headers: _headers(auth))
          .timeout(_syncTimeout);
      _check(response);
      final body = jsonDecode(response.body) as Map;
      // The subscription rides along with every pull.
      if (body['subscription'] != null) {
        await SubscriptionStore.save(body['subscription']);
      }
      // So does where live updates come from (null: the server has none).
      if (body.containsKey('live')) {
        final live = body['live'];
        await settings.put(
            liveKey, live is Map ? Map<String, dynamic>.from(live) : null);
      }
      for (final change in (body['changes'] as List? ?? const [])) {
        if (change is! Map) continue;
        final name = '${change['collection']}';
        final id = '${change['id']}';
        final collection = SyncCollections.byName(name);
        if (collection == null) continue;
        ids.add('$name:$id');
        if (pending.contains('$name:$id')) continue;
        final data = change['deleted'] == true || change['data'] is! Map
            ? null
            : Map<String, dynamic>.from(_plain(change['data']) as Map);
        if (collection is SettingsListSync) {
          final merged = await collection.merge(id, data);
          if (merged != null) {
            await record(name, id, SettingsListSync.toSync(id, merged));
          }
        } else {
          await collection.apply(id, data);
        }
        count++;
      }
      final next = body['cursor'];
      if (next is int && next > cursor) {
        cursor = next;
        await settings.put(_kCursor, cursor);
      }
      if (body['has_more'] != true) break;
    }
    return (count: count, ids: ids);
  }

  /// First sync with an account: queue everything on this phone that the
  /// account doesn't have yet.
  static Future<void> _queueLocalData({required Set<String> except}) async {
    for (final collection in SyncCollections.all) {
      for (final item in collection.snapshot().toList()) {
        if (except.contains('${collection.name}:${item.key}')) continue;
        await record(collection.name, item.key, item.value);
      }
    }
  }
}

class _AuthExpired implements Exception {}

class _Stopped implements Exception {}

class _ServerError implements Exception {
  final String message;
  _ServerError(this.message);
}
