import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/google_auth.dart';
import '../../core/services/sync_service.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../businesses/business_choice.dart';

/// Continue with Google from set-up or the "connect your account" screen:
/// Google's account picker, then the server. A Google account without a
/// shop yet gets one named [businessName]; if that's empty the person is
/// asked for a name; an owner of several businesses is asked which one.
/// Returns null when they back out (nothing changed).
Future<SyncResult?> continueWithGoogle(
  BuildContext context, {
  required String serverUrl,
  String? businessName,
  String? phone,
}) async {
  final String? idToken;
  try {
    idToken = await GoogleAuth.getIdToken();
  } on GoogleAuthError catch (e) {
    return SyncResult(success: false, message: e.message);
  }
  if (idToken == null || !context.mounted) return null;

  var result = await SyncService.signInWithGoogle(
    serverUrl: serverUrl,
    idToken: idToken,
    businessName: businessName,
    phone: phone,
  );
  if (!context.mounted) return result;
  if (result.choices.isNotEmpty) {
    return chooseBusiness(
      context,
      result,
      (id) => SyncService.signInWithGoogle(
          serverUrl: serverUrl, idToken: idToken!, businessId: id),
    );
  }
  if (!result.needsBusinessName) return result;

  final name = await showTextPromptSheet(
    context: context,
    title: tr('Name your shop'),
    subtitle: tr(
        'No account uses {email} yet. A new one will be made for your shop.',
        {'email': result.googleEmail ?? tr('this Google account')}),
    hint: tr('e.g. Duka la Asha'),
    actionLabel: tr('Create account'),
  );
  if (name == null || name.trim().isEmpty) return null;
  result = await SyncService.signInWithGoogle(
    serverUrl: serverUrl,
    idToken: idToken,
    businessName: name,
    phone: phone,
  );
  return result;
}

/// "Server · http://…" row that lets the address be changed (local
/// development and self-hosted servers).
class ServerAddressRow extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const ServerAddressRow({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      key: const ValueKey('server-address'),
      onPressed: () async {
        final url = await showTextPromptSheet(
          context: context,
          title: tr('Server address'),
          hint: tr('e.g. http://192.168.1.20:8000'),
          actionLabel: tr('Save'),
          initial: value,
          keyboardType: TextInputType.url,
        );
        if (url != null && url.trim().isNotEmpty) onChanged(url.trim());
      },
      icon: const Icon(Icons.dns_outlined, size: 18),
      label: Text(
        tr('Server: {address}', {'address': value}),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13),
      ),
    );
  }
}
