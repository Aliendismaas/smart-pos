import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/google_auth.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/web/browser.dart';

/// Google's own button, for browsers: Google doesn't let an app's button
/// open its sign-in there. Once the person has signed in, [onSignedIn]
/// runs and [GoogleAuth.getIdToken] has their token.
class GoogleWebButton extends StatefulWidget {
  final VoidCallback onSignedIn;

  const GoogleWebButton({super.key, required this.onSignedIn});

  @override
  State<GoogleWebButton> createState() => _GoogleWebButtonState();
}

class _GoogleWebButtonState extends State<GoogleWebButton> {
  StreamSubscription<GoogleSignInAuthenticationEvent>? _events;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _events = GoogleSignIn.instance.authenticationEvents
        .listen(_signedIn, onError: (Object e) {
      debugPrint('Google sign-in: $e');
    });
    // Google's script comes from the internet.
    GoogleAuth.ready().timeout(const Duration(seconds: 20)).catchError((e) {
      debugPrint('Google sign-in could not start: $e');
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  void _signedIn(GoogleSignInAuthenticationEvent event) {
    if (event is! GoogleSignInAuthenticationEventSignIn || !mounted) return;
    // A button on a page underneath must not answer too.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final token = event.user.authentication.idToken;
    if (token == null || token.isEmpty) return;
    GoogleAuth.keepWebToken(token);
    widget.onSignedIn();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    if (_failed) {
      return Text(
        tr("Google sign-in can't open right now. Try again."),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: colors.textSecondary),
      );
    }
    return SizedBox(
      height: 52,
      child: LayoutBuilder(
        builder: (context, box) => Center(
          child: googleWebButton(
            width: box.maxWidth.clamp(200, 400).toDouble(),
            dark: colors.isDark,
            language: L10n.current.locale.languageCode,
          ),
        ),
      ),
    );
  }
}
