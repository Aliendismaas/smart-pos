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
          idToken: idToken!, businessId: id),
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
    idToken: idToken,
    businessName: name,
    phone: phone,
  );
  return result;
}
