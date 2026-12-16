import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// The Web OAuth client id of the Smart POS Google Cloud project. Google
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

/// Continue with Google on the phone: shows Google's account picker and
/// returns the ID token to send to the server.
abstract final class GoogleAuth {
  /// Returns an ID token, or null when the person closes the picker.
  /// Throws [GoogleAuthError]. Replaced in tests.
  static Future<String?> Function() getIdToken = _getIdToken;

  @visibleForTesting
  static void reset() => getIdToken = _getIdToken;

  static Future<void>? _ready;

  static Future<String?> _getIdToken() async {
    final google = GoogleSignIn.instance;
    try {
      await (_ready ??=
          google.initialize(serverClientId: googleServerClientId));
      if (!google.supportsAuthenticate()) {
        throw const GoogleAuthError(
            "Google sign-in isn't available on this phone.");
      }
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      // Forget the choice so the picker shows again next time (another
      // account can be chosen). The shop's own sign-in is kept separately.
      try {
        await google.signOut();
      } catch (_) {}
      if (token == null || token.isEmpty) {
        throw const GoogleAuthError(
            "Google didn't return a sign-in. Try again.");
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
          throw const GoogleAuthError(
              "Google sign-in isn't set up for this version of the app yet.");
        case GoogleSignInExceptionCode.uiUnavailable:
          throw const GoogleAuthError(
              "Google sign-in can't open right now. Try again.");
        default:
          debugPrint('Google sign-in: ${e.code} ${e.description}');
          throw const GoogleAuthError(
              'Google sign-in failed. Check the internet and try again.');
      }
    }
  }
}
