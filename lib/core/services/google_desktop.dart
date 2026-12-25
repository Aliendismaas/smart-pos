import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import 'google_auth.dart';

/// Continue with Google on a computer, where Google has no sign-in window
/// of its own: the person signs in on Google's page in their browser, which
/// then hands a one-time code back to this app on 127.0.0.1. The app trades
/// the code for the same ID token a phone gets (Google's way for installed
/// apps, with PKCE so the code is useless to anyone else).
abstract final class GoogleDesktop {
  /// The "Desktop app" OAuth client of the app's Google Cloud project. For
  /// installed apps Google does not treat this secret as confidential: it
  /// ships with the program, and PKCE protects the code. The server accepts
  /// tokens for this id too (GOOGLE_CLIENT_ID, comma separated).
  ///
  /// Kept out of git: windows/google_desktop.json (see the .example file
  /// beside it) is copied next to trezora.exe by the build, and read here.
  /// A build can give them with --dart-define instead.
  static String get clientId => _keys.id;
  static String get _clientSecret => _keys.secret;

  /// Replaced in tests.
  @visibleForTesting
  static ({String id, String secret})? keys;

  static ({String id, String secret}) get _keys =>
      keys ??= _readKeys() ?? (id: '', secret: '');

  static ({String id, String secret})? _readKeys() {
    const id = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
    const secret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');
    if (id.isNotEmpty && secret.isNotEmpty) return (id: id, secret: secret);
    try {
      final file = File(
          '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}google_desktop.json');
      final json = jsonDecode(file.readAsStringSync());
      final fileId = json is Map ? json['client_id'] : null;
      final fileSecret = json is Map ? json['client_secret'] : null;
      if (fileId is String && fileId.isNotEmpty &&
          fileSecret is String && fileSecret.isNotEmpty) {
        return (id: fileId, secret: fileSecret);
      }
    } catch (_) {}
    return null;
  }

  static const authUrl = 'https://accounts.google.com/o/oauth2/v2/auth';
  static const tokenUrl = 'https://oauth2.googleapis.com/token';

  /// How long the browser may take before the app gives up.
  static Duration timeout = const Duration(minutes: 5);

  /// True while the app waits for the browser; the Google button then
  /// offers Cancel.
  static final waiting = ValueNotifier<bool>(false);

  /// Opens the browser. Replaced in tests.
  @visibleForTesting
  static Future<bool> Function(Uri uri) openBrowser =
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  /// Talks to Google's token address. Replaced in tests.
  @visibleForTesting
  static http.Client Function() client = http.Client.new;

  static Completer<String?>? _pending;

  /// Stops waiting for the browser; [signIn] then returns null.
  static void cancel() {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(null);
  }

  static String _random(int length) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// Returns a Google ID token, or null when the person cancels.
  /// Throws [GoogleAuthError].
  static Future<String?> signIn() async {
    cancel(); // A second click starts over.
    if (clientId.isEmpty) {
      debugPrint('Google sign-in: windows/google_desktop.json is missing.');
      throw GoogleAuthError(
          tr("Google sign-in isn't set up in this copy of Trezora."));
    }
    final verifier = _random(64);
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _random(24);

    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (_) {
      throw GoogleAuthError(tr("Google sign-in can't open right now. Try again."));
    }
    final redirect = 'http://127.0.0.1:${server.port}';
    final pending = _pending = Completer<String?>();
    String? failure;

    server.listen((request) async {
      final q = request.uri.queryParameters;
      // The browser also asks for /favicon.ico and the like.
      if (request.uri.path != '/' || q['state'] != state) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final code = q['code'];
      final ok = code != null && code.isNotEmpty;
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..write(_page(ok));
      await request.response.close();
      if (pending.isCompleted) return;
      if (!ok && q['error'] != 'access_denied') {
        failure = tr('Google sign-in failed. Check the internet and try again.');
      }
      pending.complete(ok ? code : null);
    });

    final url = Uri.parse(authUrl).replace(queryParameters: {
      'client_id': clientId,
      'redirect_uri': redirect,
      'response_type': 'code',
      'scope': 'openid email profile',
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      'prompt': 'select_account',
    });

    waiting.value = true;
    try {
      var opened = false;
      try {
        opened = await openBrowser(url);
      } catch (_) {}
      if (!opened) {
        throw GoogleAuthError(tr("Couldn't open the browser for Google sign-in."));
      }
      final code = await pending.future.timeout(timeout, onTimeout: () {
        throw GoogleAuthError(tr('Google sign-in took too long. Try again.'));
      });
      if (failure != null) throw GoogleAuthError(failure!);
      if (code == null) return null;
      return await _exchange(code, verifier, redirect);
    } finally {
      waiting.value = false;
      if (identical(_pending, pending)) _pending = null;
      await server.close(force: true);
    }
  }

  static Future<String> _exchange(
      String code, String verifier, String redirect) async {
    final c = client();
    try {
      final response = await c.post(Uri.parse(tokenUrl), body: {
        'code': code,
        'client_id': clientId,
        'client_secret': _clientSecret,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
        'code_verifier': verifier,
      }).timeout(const Duration(seconds: 20));
      final body = jsonDecode(response.body);
      final token = body is Map ? body['id_token'] : null;
      if (response.statusCode != 200 || token is! String || token.isEmpty) {
        debugPrint('Google token: ${response.statusCode} ${response.body}');
        throw GoogleAuthError(tr("Google didn't return a sign-in. Try again."));
      }
      return token;
    } on GoogleAuthError {
      rethrow;
    } catch (_) {
      throw GoogleAuthError(
          tr('Google sign-in failed. Check the internet and try again.'));
    } finally {
      c.close();
    }
  }

  /// What the browser shows once Google sends the person back.
  static String _page(bool ok) {
    const esc = HtmlEscape();
    final title = esc.convert(ok
        ? tr('You are signed in')
        : tr('Sign-in was not finished'));
    final text = esc.convert(ok
        ? tr('Go back to Trezora. You can close this tab.')
        : tr('Go back to Trezora and try again. You can close this tab.'));
    return '<!DOCTYPE html><html><head><meta charset="utf-8">'
        '<title>Trezora</title><style>'
        'body{margin:0;min-height:100vh;display:flex;align-items:center;'
        'justify-content:center;background:#F4F5FB;'
        'font-family:Inter,Segoe UI,Arial,sans-serif;color:#1F2246}'
        '.c{background:#fff;border-radius:20px;padding:40px 48px;'
        'box-shadow:0 10px 40px rgba(73,83,207,.15);text-align:center;'
        'max-width:420px}'
        '.i{width:56px;height:56px;border-radius:16px;margin:0 auto 18px;'
        'background:${ok ? '#4953CF' : '#E5484D'};color:#fff;font-size:30px;'
        'line-height:56px}'
        'h1{font-size:22px;margin:0 0 8px}p{margin:0;color:#5B5F7A;'
        'line-height:1.5}</style></head><body><div class="c">'
        '<div class="i">${ok ? '&#10003;' : '!'}</div>'
        '<h1>$title</h1><p>$text</p></div></body></html>';
  }
}
