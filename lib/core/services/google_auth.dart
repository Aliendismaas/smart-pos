import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../utils/on_web.dart';
import '../../core/l10n/l10n.dart';
import 'google_desktop.dart';

/// The Web OAuth client id of the app's Google Cloud project. Google
/// issues the ID token for this id, and the server checks it (server .env
/// GOOGLE_CLIENT_ID). Client ids are public, not secrets.
const googleServerClientId =
    '124876161111-mj94j9j2i2nfhdjsmedc1qdlqucu2l9p.apps.googleusercontent.com';

/// A Google sign-in that failed for a reason worth showing.
class GoogleAuthError implements Exception {
  final String message;
  const GoogleAuthError(this.message);

  @override
  String toString() => message;
}

/// Continue with Google: Google's account picker on a phone, Google's page
/// in the browser on a computer. Returns the ID token to send to the server.
abstract final class GoogleAuth {
  /// Returns an ID token, or null when the person closes the picker.
  /// Throws [GoogleAuthError]. Replaced in tests.
  static Future<String?> Function() getIdToken = _getIdToken;

  @visibleForTesting
  static void reset() => getIdToken = _getIdToken;

  /// Everywhere: on Windows through the browser ([GoogleDesktop]).
  static bool get available => true;

  static Future<void>? _ready;

  /// Starts Google sign-in once; later calls share it.
  /// A browser signs in to the web client itself; the token is the same.
  static Future<void> ready() => _ready ??= GoogleSignIn.instance.initialize(
        clientId: onWeb ? googleServerClientId : null,
        serverClientId: onWeb ? null : googleServerClientId,
      );

  static String? _webToken;

  /// The token from Google's own button, for the next [getIdToken].
  static void keepWebToken(String token) => _webToken = token;

  static Future<String?> _getIdToken() async {
    if (onWindows) return GoogleDesktop.signIn();
    final google = GoogleSignIn.instance;
    if (onWeb) {
      // GoogleWebButton has asked Google already.
      final token = _webToken;
      _webToken = null;
      try {
        await google.signOut();
      } catch (_) {}
      return token;
    }
    try {
      await ready();
      if (!google.supportsAuthenticate()) {
        throw GoogleAuthError(
            tr("Google sign-in isn't available on this phone."));
      }
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      // Forget the choice so the picker shows again next time (another
      // account can be chosen). The shop's own sign-in is kept separately.
      try {
        await google.signOut();
      } catch (_) {}
      if (token == null || token.isEmpty) {
        throw GoogleAuthError(
            tr("Google didn't return a sign-in. Try again."));
      }
      return token;
    } on GoogleSignInException catch (e) {
      switch (e.code) {
        case GoogleSignInExceptionCode.canceled:
        case GoogleSignInExceptionCode.interrupted:
          return null;
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          debugPrint('Google sign-in config: ${e.description}');
          throw GoogleAuthError(
              tr("Google sign-in isn't set up for this version of the app yet."));
        case GoogleSignInExceptionCode.uiUnavailable:
          throw GoogleAuthError(
              tr("Google sign-in can't open right now. Try again."));
        default:
          debugPrint('Google sign-in: ${e.code} ${e.description}');
          throw GoogleAuthError(
              tr('Google sign-in failed. Check the internet and try again.'));
      }
    }
  }
}
