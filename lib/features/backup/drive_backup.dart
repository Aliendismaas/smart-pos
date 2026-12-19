import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;

import '../../core/data/businesses.dart';
import '../../core/data/hive_database.dart';
import '../../core/services/google_auth.dart';
import '../../core/services/sync_service.dart';
import 'backup_service.dart';
import '../../core/l10n/l10n.dart';

/// A backup kept in Google Drive.
class DriveFile {
  final String id;
  final String name;
  final DateTime created;
  final int size;

  /// The shop it belongs to; older backups don't say.
  final String? shopId;

  const DriveFile(
      {required this.id,
      required this.name,
      required this.created,
      required this.size,
      this.shopId});
}

/// Backups in the app's own hidden folder in the shopkeeper's Google Drive.
/// Only this app can see that folder; it shows in Drive as app storage.
abstract final class DriveBackup {
  static const scope = 'https://www.googleapis.com/auth/drive.appdata';
  static const _api = 'https://www.googleapis.com/drive/v3';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3';

  /// Newer backups are kept; older ones are deleted after each upload.
  static const keep = 5;

  static const dailyKey = 'backup_drive_daily';
  static const lastKey = 'backup_drive_last_at';
  static const emailKey = 'backup_drive_email';
  static const problemKey = 'backup_drive_problem';

  static http.Client client = http.Client();

  /// A Drive access token. With [prompt] Google may show its screens;
  /// without, null when the shopkeeper hasn't allowed Drive yet. Null too
  /// when they cancel.
  static Future<String?> Function({required bool prompt}) accessToken =
      _accessToken;

  static Future<void> Function(String token) forgetToken = _forgetToken;

  @visibleForTesting
  static void reset() {
    client = http.Client();
    accessToken = _accessToken;
    forgetToken = _forgetToken;
  }

  static Box get _settings => HiveDatabase.settingsBox;

  static bool get daily => _settings.get(dailyKey, defaultValue: false) == true;

  static DateTime? get lastBackup {
    final v = _settings.get(lastKey);
    return v is String ? DateTime.tryParse(v) : null;
  }

  /// The Google account the backups go to, once known.
  static String? get email => _settings.get(emailKey) as String?;

  /// Why the last daily backup didn't happen, if it didn't.
  static String? get problem => _settings.get(problemKey) as String?;

  static Future<String?> _accessToken({required bool prompt}) async {
    try {
      await GoogleAuth.ready();
      final auth = GoogleSignIn.instance.authorizationClient;
      final granted = await auth.authorizationForScopes(const [scope]) ??
          (prompt ? await auth.authorizeScopes(const [scope]) : null);
      return granted?.accessToken;
    } on GoogleSignInException catch (e) {
      switch (e.code) {
        case GoogleSignInExceptionCode.canceled:
        case GoogleSignInExceptionCode.interrupted:
          return null;
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          debugPrint('Drive authorization config: ${e.description}');
          throw BackupException(
              tr("Google Drive isn't set up for this version of the app yet."));
        default:
          debugPrint('Drive authorization: ${e.code} ${e.description}');
          if (!prompt) return null;
          throw BackupException(
              tr("Couldn't connect to Google Drive. Check the internet and try "
              'again.'));
      }
    }
  }

  static Future<void> _forgetToken(String token) async {
    try {
      await GoogleSignIn.instance.authorizationClient
          .clearAuthorizationToken(accessToken: token);
    } catch (_) {}
  }

  /// Runs [call] with a token; once more with a fresh one if Google says the
  /// token expired. Null when the shopkeeper cancels.
  static Future<T?> _withToken<T>(
      bool prompt, Future<T> Function(String token) call) async {
    var token = await accessToken(prompt: prompt);
    if (token == null) return null;
    try {
      return await call(token);
    } on _Expired {
      await forgetToken(token);
      token = await accessToken(prompt: prompt);
      if (token == null) return null;
      try {
        return await call(token);
      } on _Expired {
        throw BackupException(
            tr('Google Drive refused the sign-in. Try again.'));
      }
    }
  }

  static Map<String, String> _auth(String token) =>
      {'Authorization': 'Bearer $token'};

  static Future<http.Response> _send(Future<http.Response> request) async {
    final http.Response response;
    try {
      response = await request.timeout(const Duration(minutes: 3));
    } on TimeoutException {
      throw BackupException(
          tr('Google Drive took too long. Check the internet and try again.'));
    } catch (_) {
      throw BackupException(
          tr("Can't reach Google Drive. Check the internet and try again."));
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    if (response.statusCode == 401) throw _Expired();
    final body = response.body;
    if (body.contains('accessNotConfigured') ||
        body.contains('SERVICE_DISABLED')) {
      throw BackupException(
          tr("Google Drive isn't switched on for this app yet (Google Cloud: "
          'enable the Google Drive API).'));
    }
    if (body.contains('storageQuotaExceeded')) {
      throw BackupException(
          tr('Your Google Drive is full. Free some space, then try again.'));
    }
    debugPrint('Drive ${response.statusCode}: $body');
    throw BackupException(
        tr('Google Drive answered with an error ({statusCode}). Try '
        'again.', {'statusCode': response.statusCode}));
  }

  /// Uploads a backup file. False when the shopkeeper cancelled.
  static Future<bool> upload(Uint8List bytes, String fileName,
      {bool prompt = true}) async {
    final done = await _withToken(prompt, (token) async {
      final start = await _send(client.post(
        Uri.parse('$_upload/files?uploadType=resumable'),
        headers: {
          ..._auth(token),
          'Content-Type': 'application/json; charset=UTF-8',
          'X-Upload-Content-Type': 'application/octet-stream',
          'X-Upload-Content-Length': '${bytes.length}',
        },
        body: jsonEncode({
          'name': fileName,
          'parents': ['appDataFolder'],
          // The owner's businesses share one Drive: each tidies its own.
          if (SyncService.shopId case final String shop)
            'appProperties': {_shopProperty: shop},
        }),
      ));
      final location = start.headers['location'];
      if (location == null) {
        throw BackupException(
            tr('Google Drive answered with an error. Try again.'));
      }
      await _send(client.put(
        Uri.parse(location),
        headers: {
          ..._auth(token),
          'Content-Type': 'application/octet-stream',
        },
        body: bytes,
      ));
      await _rememberEmail(token);
      await _prune(token);
      return true;
    });
    if (done != true) return false;
    await _settings.putAll({
      lastKey: BackupService.now().toIso8601String(),
    });
    await _settings.delete(problemKey);
    await BackupService.markBackedUp('drive');
    return true;
  }

  /// Newest first. Null when the shopkeeper cancelled.
  static Future<List<DriveFile>?> list() =>
      _withToken(true, (token) => _list(token));

  static Future<List<DriveFile>> _list(String token) async {
    final uri = Uri.parse('$_api/files').replace(queryParameters: {
      'spaces': 'appDataFolder',
      'fields': 'files(id,name,size,createdTime,appProperties)',
      'orderBy': 'createdTime desc',
      'pageSize': '100',
    });
    final response = await _send(client.get(uri, headers: _auth(token)));
    final files = (jsonDecode(response.body) as Map)['files'];
    if (files is! List) return const [];
    return [
      for (final f in files.whereType<Map>())
        if ('${f['name']}'.endsWith('.${BackupService.extension}'))
          DriveFile(
            id: '${f['id']}',
            name: '${f['name']}',
            created: DateTime.tryParse('${f['createdTime']}')?.toLocal() ??
                DateTime.fromMillisecondsSinceEpoch(0),
            size: int.tryParse('${f['size']}') ?? 0,
            shopId: f['appProperties'] is Map
                ? (f['appProperties'] as Map)[_shopProperty] as String?
                : null,
          ),
    ];
  }

  /// Null when the shopkeeper cancelled.
  static Future<Uint8List?> download(DriveFile file) =>
      _withToken(true, (token) async {
        final response = await _send(client.get(
            Uri.parse('$_api/files/${file.id}?alt=media'),
            headers: _auth(token)));
        return response.bodyBytes;
      });

  static Future<void> _prune(String token) async {
    try {
      final files = await _list(token);
      for (final old in files.where(_isOurs).skip(keep)) {
        await _send(client.delete(Uri.parse('$_api/files/${old.id}'),
            headers: _auth(token)));
      }
    } catch (_) {
      // Old backups are tidied next time.
    }
  }

  static const _shopProperty = 'shop';

  /// A backup of the business that is open. Older backups don't say whose
  /// they are: with one business on the phone they are its own, otherwise
  /// the shop's name in the file name tells.
  static bool _isOurs(DriveFile f) {
    if (f.shopId != null) return f.shopId == SyncService.shopId;
    if (Businesses.others.isEmpty) return true;
    final stamp = RegExp(r'\d{4}-\d{2}-\d{2}-\d{4}\..*$');
    return f.name.replaceFirst(stamp, '') ==
        BackupService.fileName().replaceFirst(stamp, '');
  }

  static Future<void> _rememberEmail(String token) async {
    try {
      final response = await _send(client.get(
          Uri.parse('$_api/about?fields=user(emailAddress)'),
          headers: _auth(token)));
      final user = (jsonDecode(response.body) as Map)['user'];
      final email = user is Map ? user['emailAddress'] : null;
      if (email is String && email.isNotEmpty) {
        await _settings.put(emailKey, email);
      }
    } catch (_) {}
  }

  static Future<void> setDaily(bool on) => _settings.put(dailyKey, on);

  /// Once a day, when the app opens, if daily Drive backups are on. Never
  /// shows Google screens and never throws.
  static Future<void> dailyBackup() async {
    try {
      if (!daily) return;
      final last = lastBackup;
      if (last != null &&
          BackupService.now().difference(last) < const Duration(hours: 22)) {
        return;
      }
      final token = await accessToken(prompt: false);
      if (token == null) {
        await _settings.put(
            problemKey,
            tr('Google Drive needs you to allow it again. Tap Back up to Google '
            'Drive.'));
        return;
      }
      final bytes = await BackupService.create(
          includePhotos: BackupService.includePhotos);
      await upload(bytes, BackupService.fileName(), prompt: false);
    } on BackupException catch (e) {
      await _settings.put(problemKey, e.message);
    } catch (_) {}
  }
}

class _Expired implements Exception {}
