import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/google_auth.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import 'google_button.dart';

/// Proves it's the owner of the online account, by password or Google.
/// [onPassword] and [onGoogle] do the work; pops true when one succeeds.
class OwnerCheck extends StatefulWidget {
  final Future<SyncResult> Function(String password) onPassword;
  final Future<SyncResult> Function(String idToken) onGoogle;

  /// On the password button; "Continue" when left out.
  final String? actionLabel;
  final AppButtonStyle style;

  const OwnerCheck({
    super.key,
    required this.onPassword,
    required this.onGoogle,
    this.actionLabel,
    this.style = AppButtonStyle.primary,
  });

  @override
  State<OwnerCheck> createState() => _OwnerCheckState();
}

class _OwnerCheckState extends State<OwnerCheck> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.onPassword(_password.text);
    if (!mounted) return;
    _done(result);
  }

  Future<void> _checkGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? idToken;
    try {
      idToken = await GoogleAuth.getIdToken();
    } on GoogleAuthError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (!mounted) return;
    if (idToken == null) {
      setState(() => _busy = false);
      return;
    }
    final result = await widget.onGoogle(idToken);
    if (!mounted) return;
    _done(result);
  }

  void _done(SyncResult result) {
    if (result.success) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final password = SyncService.hasPassword;
    final google = SyncService.usesGoogle && GoogleAuth.available;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!google && !password)
          Text(
            tr('This account signs in with Google, which is only on the '
                'phone app for now. Do this on your phone.'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 14, color: PosColors.of(context).textSecondary),
          ),
        if (google) ...[
          GoogleButton(
            label: tr('Confirm with Google'),
            busy: _busy && _password.text.isEmpty,
            onPressed: _busy ? null : _checkGoogle,
          ),
          if (!password && _error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: PosColors.of(context).danger,
                ),
              ),
            ),
          if (password) OrDivider(text: tr('or use the password')),
        ],
        if (password) ...[
          TextField(
            key: const ValueKey('reset-password'),
            controller: _password,
            obscureText: true,
            autofocus: !google,
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              labelText: tr('Account password'),
              errorText: _error,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: _busy && _password.text.isNotEmpty
                ? tr('Checking…')
                : widget.actionLabel ?? tr('Continue'),
            style: widget.style,
            onPressed: _busy || _password.text.isEmpty ? null : _check,
          ),
        ],
      ],
    );
  }
}
