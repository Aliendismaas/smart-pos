import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/businesses.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/db/app_db.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A phone: its own Hive folder. Only one phone is open at a time.
class TestPhone {
  final Directory dir;

  TestPhone._(this.dir);

  static Future<TestPhone> create(String name) async =>
      TestPhone._(await Directory.systemTemp.createTemp('sync_$name'));

  static bool _adapters = false;

  /// The phone whose data is open.
  static TestPhone? current;

  /// With [inMemory] nothing is written to disk: for widget tests, where
  /// file writes never finish.
  Future<void> open({bool inMemory = false}) async {
    final bytes = inMemory ? Uint8List(0) : null;
    current = this;
    await HiveDatabase.closeBusiness();
    AppDb.close();
    await Hive.close();
    Hive.init(dir.path);
    if (!_adapters) {
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      Hive.registerAdapter(ShopModelAdapter(), override: true);
      Hive.registerAdapter(SaleItemModelAdapter(), override: true);
      Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
      Hive.registerAdapter(ExpenseModelAdapter(), override: true);
      _adapters = true;
    }
    HiveDatabase.documents = () async => dir;
    await Hive.openBox(HiveDatabase.businessesBoxName, bytes: bytes);
    await HiveDatabase.openBusiness(Businesses.folderOf(Businesses.currentKey),
        bytes: bytes);
  }

  Future<void> destroy() async {
    // Its database file can't be deleted while open.
    if (AppDb.path?.startsWith(dir.path) ?? false) {
      await HiveDatabase.closeBusiness();
    }
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// The server's sync rules in memory (same as the Laravel SyncEngine):
/// versioned changes, stock moved only by stock_delta, operations applied
/// once, sales never changed after they are made.
class FakeSyncServer {
  final accounts = <String, Map<String, String>>{}; // email -> account
  final _data =
      <String, Map<String, Map<String, dynamic>>>{}; // tenant -> key -> row
  final _version = <String, int>{};
  final _ops = <String, Set<String>>{};
  final requests = <http.Request>[];
  final photoRequests = <String>[];

  /// Product photos stored per shop: tenant -> name -> bytes.
  final photos = <String, Map<String, List<int>>>{};

  /// Photo names uploaded (each PUT, repeats included).
  final photoUploads = <String>[];

  Map<String, List<int>> photosOf(String email) =>
      photos[accounts[email]!['tenant']] ?? {};

  /// A 1×1 PNG.
  static const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42'
      'mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
  final pushes = <List<Map<String, dynamic>>>[];

  /// Set to make the next requests fail like a dead network.
  bool offline = false;

  /// Ids of operations to reject as invalid.
  final rejectIds = <String>{};

  int pullLimit = 500;

  /// Sent with sign-in, every pull and GET /api/subscription, when set
  /// (the Laravel server always sends one).
  Map<String, dynamic>? subscription;

  /// A subscription answer like the server's: [days] left from [now].
  static Map<String, dynamic> subscriptionJson({
    required DateTime now,
    int days = 30,
    bool paid = false,
    bool suspended = false,
    int graceDays = 3,
    String code = 'SP-0042',
  }) {
    final ends = now.add(Duration(days: days)).toUtc().toIso8601String();
    return {
      'shop_code': code,
      'plan': 'Trezora',
      'status': 'trial',
      'can_sell': true,
      'on_trial': !paid,
      'trial_ends_at': ends,
      'paid_until': paid ? ends : null,
      'ends_at': ends,
      'days_left': days,
      'grace_days': graceDays,
      'suspended': suspended,
      'suspended_reason': suspended ? 'Payment reversed' : null,
      'server_time': now.toUtc().toIso8601String(),
      'price': {'currency': 'TZS', 'month': 20000, 'year': 200000},
      'pay_to': [
        {'network': 'M-Pesa', 'number': '5123456', 'name': 'TREZORA LTD'},
      ],
      'contact': {'whatsapp': '255712000000', 'phone': '0712000000'},
      'pay_note': '',
      'payments': [
        if (paid)
          {
            'id': 1,
            'paid_on': now.toIso8601String().substring(0, 10),
            'amount': 20000,
            'months': 1,
            'method': 'M-Pesa',
            'reference': 'QK12AB34',
            'period_from': now.toUtc().toIso8601String(),
            'period_to': ends,
          },
      ],
    };
  }

  http.Client get client => MockClient(_handle);

  /// Phones signed in: token -> id, tenant and name. The first token of a
  /// shop is `token-<tenant>`.
  final devices = <String, Map<String, dynamic>>{};
  final _signedOut = <String>{};
  var _lastDevice = 0;

  /// Shops whose account is waiting to be erased.
  final closing = <String>{};

  String _signIn(String tenant, String name) {
    final id = ++_lastDevice;
    final first = 'token-$tenant';
    final token = devices.containsKey(first) || _signedOut.contains(first)
        ? '$first.$id'
        : first;
    devices[token] = {'id': id, 'tenant': tenant, 'name': name};
    return token;
  }

  void _drop(bool Function(String token, Map<String, dynamic> d) test) {
    final gone = [
      for (final e in devices.entries)
        if (test(e.key, e.value)) e.key,
    ];
    gone.forEach(devices.remove);
    _signedOut.addAll(gone);
  }

  /// Businesses added after the first: tenant -> email and name.
  final added = <String, Map<String, String>>{};

  /// The owner's businesses as the server lists them, oldest first.
  List<Map<String, dynamic>> businessesOf(String email) => [
        for (final (tenant, name) in [
          (accounts[email]!['tenant']!, accounts[email]!['business']!),
          for (final e in added.entries)
            if (e.value['email'] == email) (e.key, e.value['name']!),
        ])
          {
            'id': tenant,
            'business_name': name,
            'code': 'SP-000${tenant.substring(1)}',
            'status': 'trial',
            'days_left': 30,
            'delete_after':
                closing.contains(tenant) ? '2027-01-17T09:00:00Z' : null,
          },
      ];

  String? _ownerOf(String tenant) =>
      added[tenant]?['email'] ??
      accounts.entries
          .where((e) => e.value['tenant'] == tenant)
          .firstOrNull
          ?.key;

  /// Signs in to the business asked for, or asks which one.
  Map<String, dynamic> _session(
      String email, Map body, Map<String, dynamic> user) {
    final mine = businessesOf(email);
    final wanted =
        mine.where((b) => b['id'] == body['business_id']).firstOrNull;
    if (wanted == null && body['choose'] == true && mine.length > 1) {
      return {'needs_business': true, 'businesses': mine};
    }
    final shop = wanted ?? mine.first;
    return {
      'token': _signIn(shop['id'], '${body['device_name']}'),
      'deletion_cancelled': closing.remove(shop['id']),
      'user': user,
      'tenant': shop,
      if (subscription != null) 'subscription': subscription,
    };
  }

  Map<String, Map<String, dynamic>> rowsOf(String tenant) =>
      _data[tenant] ?? {};

  Map<String, Map<String, dynamic>> rows(String email) =>
      _data[accounts[email]!['tenant']] ?? {};

  Map<String, dynamic>? row(String email, String collection, String id) =>
      rows(email)['$collection:$id']?['data'] as Map<String, dynamic>?;

  Future<http.Response> _handle(http.Request request) async {
    if (offline) throw const SocketException('offline');
    requests.add(request);
    final path = request.url.path;
    http.Response json(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status,
            headers: {'content-type': 'application/json; charset=utf-8'});

    // Google profile photos.
    if (request.url.host == 'lh3.googleusercontent.com') {
      photoRequests.add(request.url.toString());
      return http.Response.bytes(base64Decode(_png), 200,
          headers: {'content-type': 'image/png'});
    }

    if (path == '/api/auth/google') {
      // Fake Google ID tokens: 'google|<id>|<email>|<name>'.
      final body = jsonDecode(request.body) as Map;
      final parts = '${body['id_token']}'.split('|');
      if (parts.length != 4 || parts[0] != 'google') {
        return json({'message': 'Google sign-in failed. Try again.'}, 422);
      }
      final email = parts[2].toLowerCase();
      var a = accounts[email];
      var created = false;
      if (a == null) {
        final business = '${body['business_name'] ?? ''}'.trim();
        if (business.isEmpty) {
          return json(
              {'needs_business_name': true, 'name': parts[3], 'email': email});
        }
        a = accounts[email] = {
          'tenant': 't${accounts.length + added.length + 1}',
          'name': parts[3],
          'business': business,
          'password': '',
        };
        created = true;
      }
      a['google'] = parts[1];
      return json(
          _session(email, body, {
            'name': a['name'],
            'email': email,
            'google': true,
            'has_password': a['password']!.isNotEmpty,
            'photo_url':
                'https://lh3.googleusercontent.com/a/${parts[1]}=s96-c',
          }),
          created ? 201 : 200);
    }

    if (path == '/api/register' || path == '/api/login') {
      final body = jsonDecode(request.body) as Map;
      final email = '${body['email']}'.toLowerCase();
      if (path == '/api/register') {
        if (accounts.containsKey(email)) {
          return json({
            'message': 'taken',
            'errors': {
              'email': [
                'An account with this email already exists. Sign in instead.'
              ],
            },
          }, 422);
        }
        accounts[email] = {
          'tenant': 't${accounts.length + added.length + 1}',
          'name': '${body['name']}',
          'business': '${body['business_name']}',
          'password': '${body['password']}',
        };
      } else {
        final a = accounts[email];
        if (a == null || a['password'] != body['password']) {
          return json({'message': 'Wrong email or password.'}, 422);
        }
      }
      final a = accounts[email]!;
      return json(_session(email, body, {'name': a['name'], 'email': email}),
          path == '/api/register' ? 201 : 200);
    }

    final auth = request.headers['Authorization'] ?? '';
    final token = auth.startsWith('Bearer ') ? auth.substring(7) : '';
    final tenant = token.startsWith('token-')
        ? token.substring(6).split('.').first
        : null;
    if (tenant == null ||
        _signedOut.contains(token) || _ownerOf(tenant) == null) {
      return json({'message': 'Unauthenticated.'}, 401);
    }
    final data = _data.putIfAbsent(tenant, () => {});

    if (path == '/api/logout') {
      _drop((t, _) => t == token);
      return json({'success': true});
    }
    devices[token]?['name'] = request.headers['X-Device-Name'];
    if (path == '/api/devices') {
      return json({
        'devices': [
          for (final e in devices.entries)
            if (e.value['tenant'] == tenant)
              {
                'id': e.value['id'],
                'name': e.value['name'],
                'current': e.key == token,
                'last_used_at': '2026-12-18T09:00:00Z',
                'signed_in_at': '2026-12-01T09:00:00Z',
              },
        ],
      });
    }
    if (path == '/api/devices/sign-out-others') {
      _drop((t, d) => d['tenant'] == tenant && t != token);
      return json({'success': true});
    }
    if (path.startsWith('/api/devices/')) {
      final id = int.parse(path.split('/').last);
      _drop((_, d) => d['tenant'] == tenant && d['id'] == id);
      return json({'success': true});
    }
    if (path == '/api/businesses' && request.method == 'GET') {
      return json({'businesses': businessesOf(_ownerOf(tenant)!)});
    }
    if (path.startsWith('/api/businesses')) {
      final email = _ownerOf(tenant)!;
      final body = jsonDecode(request.body) as Map;
      final user = {'name': accounts[email]!['name'], 'email': email};
      if (path.endsWith('/open')) {
        final id = path.split('/')[3];
        if (!businessesOf(email).any((b) => b['id'] == id)) {
          return json({'message': 'That business is not on this account.'}, 404);
        }
        return json(_session(email, {...body, 'business_id': id}, user));
      }
      final name = '${body['business_name']}';
      if (businessesOf(email).any((b) => b['business_name'] == name)) {
        return json({'message': 'You already have this business.'}, 422);
      }
      final id = 't${accounts.length + added.length + 1}';
      added[id] = {'email': email, 'name': name};
      return json(_session(email, {...body, 'business_id': id}, user), 201);
    }
    if (path == '/api/account/close') {
      final body = jsonDecode(request.body) as Map;
      final a = accounts[_ownerOf(tenant)]!;
      if (body['password'] != null && body['password'] != a['password']) {
        return json({'message': 'Wrong password.'}, 422);
      }
      closing.add(tenant);
      _drop((_, d) => d['tenant'] == tenant);
      return json({'success': true, 'delete_after': '2027-01-17T09:00:00Z'});
    }

    // Product photos, named by the SHA-256 of their bytes.
    if (path.startsWith('/api/photos/')) {
      final name = path.substring('/api/photos/'.length);
      final mine = photos.putIfAbsent(tenant, () => {});
      if (!RegExp(r'^[a-f0-9]{64}\.(jpg|png)$').hasMatch(name)) {
        return json({'message': 'Bad photo name.'}, 422);
      }
      if (request.method == 'PUT') {
        photoUploads.add(name);
        final bytes = request.bodyBytes;
        if ('${sha256.convert(bytes)}' != name.substring(0, 64)) {
          return json({'message': 'The photo does not match its name.'}, 422);
        }
        mine[name] = bytes;
        return json({'success': true, 'name': name});
      }
      final bytes = mine[name];
      return bytes == null
          ? json({'message': 'Photo not found.'}, 404)
          : http.Response.bytes(bytes, 200);
    }

    if (path == '/api/subscription') {
      return subscription == null
          ? json({'message': 'Not found'}, 404)
          : json({'subscription': subscription});
    }

    if (path == '/api/sync/push') {
      final ops = [
        for (final op
            in (jsonDecode(request.body) as Map)['operations'] as List)
          Map<String, dynamic>.from(op as Map),
      ];
      pushes.add(ops);
      final done = _ops.putIfAbsent(tenant, () => {});
      final synced = <String>[];
      final rejected = <Map<String, String>>[];
      for (final op in ops) {
        final id = '${op['id']}';
        if (rejectIds.contains(id)) {
          rejected.add({'id': id, 'message': 'bad'});
          continue;
        }
        if (done.add(id)) _apply(tenant, data, op);
        synced.add(id);
      }
      return json(
          {'success': true, 'synced_operations': synced, 'rejected': rejected});
    }

    if (path == '/api/sync/pull') {
      final since = int.parse(request.url.queryParameters['since'] ?? '0');
      final changes = data.values
          .where((r) => (r['version'] as int) > since)
          .toList()
        ..sort((a, b) => (a['version'] as int).compareTo(b['version'] as int));
      final page = changes.take(pullLimit).toList();
      return json({
        'cursor': page.isEmpty ? since : page.last['version'],
        'has_more': changes.length > pullLimit,
        'changes': [
          for (final r in page)
            {
              'collection': r['collection'],
              'id': r['id'],
              'version': r['version'],
              'deleted': r['data'] == null,
              'data': r['data'],
            },
        ],
        if (subscription != null) 'subscription': subscription,
      });
    }
    return json({'message': 'Not found'}, 404);
  }

  void _apply(String tenant, Map<String, Map<String, dynamic>> data,
      Map<String, dynamic> op) {
    final collection = '${op['table']}';
    final body = Map<String, dynamic>.from(op['data'] as Map);
    final id = '${body['id']}';
    final key = '$collection:$id';
    int next() => _version[tenant] = (_version[tenant] ?? 0) + 1;
    final existing = data[key];

    if (op['action'] == 'delete') {
      data[key] = {
        'collection': collection,
        'id': id,
        'version': next(),
        'data': null
      };
      return;
    }
    if (collection == 'sales' && existing != null) return;
    if (collection == 'products') {
      final delta = (body.remove('stock_delta') as num?) ?? 0;
      final old = existing?['data'] as Map?;
      if (old != null) {
        // Decimal stock (1.5 kg), kept to 3 places like the server.
        final stock = ((old['stock'] as num) + delta) * 1000;
        body['stock'] = stock < 0 ? 0 : stock.round() / 1000;
      }
    }
    data[key] = {
      'collection': collection,
      'id': id,
      'version': next(),
      'data': body
    };
  }
}
