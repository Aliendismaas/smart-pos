import 'dart:convert';
import 'dart:io';

import 'package:billing_app/core/services/google_auth.dart';
import 'package:billing_app/core/services/google_desktop.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Plays the browser: follows Google's page back to the app with [query]
/// and returns what the app shows there.
Future<String> _comeBack(Uri auth, Map<String, String> query) async {
  final redirect = Uri.parse(auth.queryParameters['redirect_uri']!);
  final c = HttpClient();
  try {
    final req = await c.getUrl(redirect.replace(queryParameters: query));
    final res = await req.close();
    return await res.transform(utf8.decoder).join();
  } finally {
    c.close(force: true);
  }
}

void main() {
  late Uri opened;
  String? sentVerifier;

  setUp(() {
    sentVerifier = null;
    GoogleDesktop.keys = (id: 'desktop-id.apps.googleusercontent.com', secret: 'desktop-secret');
    GoogleDesktop.timeout = const Duration(seconds: 10);
    GoogleDesktop.client = () => MockClient((request) async {
          expect(request.url.toString(), GoogleDesktop.tokenUrl);
          final body = Uri.splitQueryString(request.body);
          expect(body['code'], 'one-time-code');
          expect(body['client_id'], 'desktop-id.apps.googleusercontent.com');
          expect(body['client_secret'], 'desktop-secret');
          expect(body['grant_type'], 'authorization_code');
          expect(body['redirect_uri'], opened.queryParameters['redirect_uri']);
          sentVerifier = body['code_verifier'];
          return http.Response(jsonEncode({'id_token': 'google-id-token'}), 200);
        });
  });

  test('signs in through the browser and gets the ID token', () async {
    late String page;
    GoogleDesktop.openBrowser = (uri) async {
      opened = uri;
      final q = uri.queryParameters;
      expect(uri.host, 'accounts.google.com');
      expect(q['client_id'], GoogleDesktop.clientId);
      expect(q['code_challenge_method'], 'S256');
      expect(q['scope'], 'openid email profile');
      expect(q['redirect_uri'], startsWith('http://127.0.0.1:'));
      expect(GoogleDesktop.waiting.value, isTrue);
      // A stray request first, as browsers ask for an icon.
      final icon = HttpClient();
      final r = await (await icon.getUrl(
              Uri.parse('${q['redirect_uri']}/favicon.ico')))
          .close();
      expect(r.statusCode, 404);
      icon.close(force: true);
      // Google sends the person back a moment later.
      Future(() async => page = await _comeBack(
          uri, {'code': 'one-time-code', 'state': q['state']!}));
      return true;
    };
    final token = await GoogleDesktop.signIn();
    expect(token, 'google-id-token');
    expect(GoogleDesktop.waiting.value, isFalse);
    // PKCE: the secret half matches what was shown to Google.
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(sentVerifier!)).bytes)
        .replaceAll('=', '');
    expect(opened.queryParameters['code_challenge'], challenge);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(page, contains('You are signed in'));
  });

  test('a code with the wrong state is ignored', () async {
    GoogleDesktop.openBrowser = (uri) async {
      opened = uri;
      Future(() async {
        await _comeBack(uri, {'code': 'stolen', 'state': 'not-ours'});
        await _comeBack(uri,
            {'code': 'one-time-code', 'state': uri.queryParameters['state']!});
      });
      return true;
    };
    expect(await GoogleDesktop.signIn(), 'google-id-token');
  });

  test('saying no on Google is a quiet cancel', () async {
    GoogleDesktop.openBrowser = (uri) async {
      opened = uri;
      Future(() => _comeBack(uri,
          {'error': 'access_denied', 'state': uri.queryParameters['state']!}));
      return true;
    };
    expect(await GoogleDesktop.signIn(), isNull);
  });

  test('Cancel in the app stops waiting', () async {
    GoogleDesktop.openBrowser = (uri) async {
      opened = uri;
      Future(GoogleDesktop.cancel);
      return true;
    };
    expect(await GoogleDesktop.signIn(), isNull);
    expect(GoogleDesktop.waiting.value, isFalse);
  });

  test('no browser or no answer is an error worth showing', () async {
    GoogleDesktop.openBrowser = (uri) async => false;
    await expectLater(
        GoogleDesktop.signIn(), throwsA(isA<GoogleAuthError>()));

    GoogleDesktop.timeout = const Duration(milliseconds: 200);
    GoogleDesktop.openBrowser = (uri) async => true;
    await expectLater(
        GoogleDesktop.signIn(), throwsA(isA<GoogleAuthError>()));

    // Google refuses the code.
    GoogleDesktop.timeout = const Duration(seconds: 10);
    GoogleDesktop.client = () => MockClient(
        (_) async => http.Response('{"error":"invalid_grant"}', 400));
    GoogleDesktop.openBrowser = (uri) async {
      Future(() => _comeBack(uri,
          {'code': 'old', 'state': uri.queryParameters['state']!}));
      return true;
    };
    await expectLater(
        GoogleDesktop.signIn(), throwsA(isA<GoogleAuthError>()));
  });

  test('without the keys file it says sign-in is not set up', () async {
    GoogleDesktop.keys = (id: '', secret: '');
    var opened = false;
    GoogleDesktop.openBrowser = (uri) async => opened = true;
    await expectLater(GoogleDesktop.signIn(), throwsA(isA<GoogleAuthError>()));
    expect(opened, isFalse);
  });
}
