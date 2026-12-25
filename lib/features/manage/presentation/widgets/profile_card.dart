import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/data/businesses.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../account/account_photo.dart';
import '../../../backup/backup_service.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../staff/staff.dart';

/// Top of Manage: who is using the app, in which shop, and whether the data
/// is backed up.
///
/// The person is whoever signed in with a PIN, else the online account, else
/// the shop itself.
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context) {
    final hasSettings = HiveDatabase.isOpen(HiveDatabase.settingsBoxName);
    return AnimatedBuilder(
      animation: Listenable.merge([
        StaffSession.instance,
        if (hasSettings)
          HiveDatabase.settingsBox.listenable(keys: const [
            'sync_auth_token',
            BackupService.lastBackupKey,
          ]),
      ]),
      builder: (context, _) => BlocBuilder<ShopBloc, ShopState>(
        builder: (context, state) {
          final shop = state is ShopLoaded ? state.shop : null;
          return _card(
            context,
            shopName: (shop?.name ?? '').trim(),
            contact: [
              shop?.phoneNumber ?? '',
              shop?.addressLine1 ?? '',
            ].where((s) => s.trim().isNotEmpty).join(' · '),
            lastBackup: hasSettings ? BackupService.lastBackup : null,
          );
        },
      ),
    );
  }

  Widget _card(
    BuildContext context, {
    required String shopName,
    required String contact,
    required DateTime? lastBackup,
  }) {
    final colors = PosColors.of(context);
    final session = StaffSession.instance;
    final staff = session.current;
    final editsShop = session.can(Permission.manageShop);
    final ownsAccount = session.can(Permission.manageAccount);
    final account = staff == null && SyncService.isConnected
        ? SyncService.userName.trim()
        : '';

    final shopTitle = shopName.isEmpty ? tr('Set up your shop') : shopName;
    final isShop = staff == null && account.isEmpty;
    final title = staff?.name ?? (isShop ? shopTitle : account);
    final subtitle = staff?.role.label ??
        (isShop
            ? (contact.isEmpty
                ? tr('Add your name, phone and address')
                : contact)
            : SyncService.userEmail);

    final Widget action;
    if (staff != null) {
      action = HeaderAction(
        key: const ValueKey('manage-lock'),
        icon: AppIcons.lock,
        tooltip: tr('Lock'),
        tonal: true,
        onPressed: session.lock,
      );
    } else {
      action = HeaderAction(
        key: const ValueKey('manage-edit'),
        icon: AppIcons.edit,
        tooltip: isShop ? tr('Edit shop details') : tr('Online account'),
        tonal: true,
        onPressed: () => context.push(isShop ? '/shop' : '/account'),
      );
    }

    // With more than one shop, its name is where you switch.
    final shopPath = ownsAccount && Businesses.others.isNotEmpty
        ? '/businesses'
        : editsShop
            ? '/shop'
            : null;

    return FadeSlideIn(
      child: Container(
        clipBehavior: Clip.antiAlias,
        padding: EdgeInsets.fromLTRB(16, 16, 16, ownsAccount ? 6 : 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: colors.border),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.55],
            colors: [
              Color.alphaBlend(
                  colors.accentSoft.withValues(alpha: 0.8), colors.card),
              colors.card,
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Avatar(
                  name: title,
                  usePhoto: staff == null
                      ? account.isNotEmpty
                      : staff.role == StaffRole.owner,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13.5, color: colors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!isShop || editsShop) ...[
                  const SizedBox(width: 10),
                  action,
                ],
              ],
            ),
            if (!isShop) ...[
              const SizedBox(height: 14),
              _ShopPill(
                name: shopTitle,
                onTap: shopPath == null ? null : () => context.push(shopPath),
              ),
            ],
            if (ownsAccount) ...[
              const SizedBox(height: 4),
              _BackupLine(last: lastBackup),
            ],
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String name;
  final bool usePhoto;

  const _Avatar({required this.name, required this.usePhoto});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final words =
        name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
    const size = 54.0;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(shape: BoxShape.circle, color: colors.card),
      child: AccountPhoto(
        name: name,
        size: size,
        circle: true,
        usePhoto: usePhoto,
        placeholder: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppTheme.primaryColor, AppTheme.primaryDeep],
            ),
          ),
          child: Text(
            words.map((w) => w.characters.first.toUpperCase()).join(),
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShopPill extends StatelessWidget {
  final String name;
  final VoidCallback? onTap;

  const _ShopPill({required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.panel,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('manage-shop-pill'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: colors.card),
                child: Icon(AppIcons.shop, size: 17, color: colors.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (onTap != null)
                Icon(AppIcons.forward, size: 18, color: colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// "● Backed up 57 min ago"; a tap opens Backup & Restore.
class _BackupLine extends StatelessWidget {
  final DateTime? last;

  const _BackupLine({required this.last});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final color = last == null ? colors.warning : colors.success;
    return InkWell(
      key: const ValueKey('manage-backup-line'),
      borderRadius: BorderRadius.circular(AppRadius.chip),
      onTap: () => context.push('/backup'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(left: 2),
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                last == null
                    ? tr('Not backed up yet')
                    : tr('Backed up {when}', {'when': _ago(last!)}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _ago(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return tr('just now');
  if (diff.inMinutes < 60) {
    return tr('{inMinutes} min ago', {'inMinutes': diff.inMinutes});
  }
  if (diff.inHours < 24) {
    return tr('{inHours} h ago', {'inHours': diff.inHours});
  }
  if (diff.inDays == 1) return tr('yesterday');
  return tr('{inDays} days ago', {'inDays': diff.inDays});
}
