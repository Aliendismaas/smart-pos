import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/businesses.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../billing/presentation/bloc/billing_bloc.dart';
import '../safety/phone_wipe.dart';
import 'owner_check.dart';

/// Deletes the shop's online account after the owner proves who they are
/// and, when asked to, everything on this phone.
Future<void> showDeleteAccountSheet(BuildContext context) async {
  // Signing out replaces the page under the sheet, so these are taken now.
  final router = GoRouter.of(context);
  final billing = context.read<BillingBloc?>();
  var erase = false;
  final done = await showAppSheet<bool>(
    context: context,
    title: tr('Delete the online account?'),
    builder: (_) => _DeleteAccount(onEraseChanged: (v) => erase = v),
  );
  if (done != true) return;
  if (erase) {
    billing?.add(ClearCartEvent());
    await wipePhone();
    if (Businesses.others.firstOrNull case final PhoneBusiness next) {
      await Businesses.open(next.key, name: next.name, forget: true);
      return;
    }
  }
  router.go(erase ? '/welcome' : '/connect');
}

class _DeleteAccount extends StatefulWidget {
  final ValueChanged<bool> onEraseChanged;

  const _DeleteAccount({required this.onEraseChanged});

  @override
  State<_DeleteAccount> createState() => _DeleteAccountState();
}

class _DeleteAccountState extends State<_DeleteAccount> {
  bool _erase = false;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: colors.textSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                      fontSize: 14.5, height: 1.4, color: colors.textPrimary),
                ),
              ),
            ],
          ),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          point(Icons.phonelink_erase_rounded,
              tr('Every phone of the shop is signed out now.')),
          point(
              Icons.event_busy_outlined,
              tr('After 30 days all sales, products, customers and photos in '
                  'the account are erased. This cannot be undone.')),
          point(Icons.undo_rounded,
              tr('Sign in again before that and nothing is lost.')),
          point(
              Icons.settings_backup_restore_rounded,
              tr('Want to keep a copy? Make a backup or export your data '
                  'first.')),
          if (Businesses.others.isNotEmpty)
            point(
                Icons.storefront_outlined,
                tr('Only {name} is deleted. Your other businesses stay.',
                    {'name': SyncService.businessName})),
          SwitchListTile.adaptive(
            key: const ValueKey('erase-phone'),
            contentPadding: EdgeInsets.zero,
            value: _erase,
            onChanged: (v) {
              setState(() => _erase = v);
              widget.onEraseChanged(v);
            },
            title: Text(
              Businesses.others.isEmpty
                  ? tr('Also erase everything on this phone')
                  : tr('Also erase this business from this phone'),
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary),
            ),
            subtitle: Text(
              _erase
                  ? tr('Data, photos and restore points go right away. Only a '
                      'backup you saved elsewhere can bring them back.')
                  : tr('Off: the shop stays saved on this phone.'),
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          OwnerCheck(
            onPassword: (p) => SyncService.closeAccount(password: p),
            onGoogle: (t) => SyncService.closeAccount(idToken: t),
            actionLabel: tr('Delete account'),
            style: AppButtonStyle.danger,
          ),
        ],
      ),
    );
  }
}
