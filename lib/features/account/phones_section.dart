import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/on_web.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../safety/activity_log.dart';

/// The phones signed in to the shop, and signing them out from here: for a
/// lost phone, or someone who left. On a computer they are "devices", since
/// phones and computers share the shop.
class PhonesSection extends StatefulWidget {
  const PhonesSection({super.key});

  @override
  State<PhonesSection> createState() => _PhonesSectionState();
}

class _PhonesSectionState extends State<PhonesSection> {
  List<SignedInPhone>? _phones;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (:result, :phones) = await SyncService.phones();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = result.success ? null : result.message;
      if (result.success) _phones = phones;
    });
  }

  Future<void> _run(Future<SyncResult> Function() task, String who) async {
    setState(() => _busy = true);
    final result = await task();
    if (result.success) {
      await ActivityLog.add(ActivityKind.phonesSignedOut, subject: who);
    }
    if (!mounted) return;
    if (!result.success) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.message),
        backgroundColor: AppTheme.errorColor,
        behavior: SnackBarBehavior.floating,
      ));
    }
    await _load();
  }

  Future<void> _signOut(SignedInPhone phone) async {
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Sign out {phone}?', {'phone': phone.name}),
      message: onComputer
          ? tr('It stops working until someone signs in on it again. What '
              'it already saved stays on that device.')
          : tr('It stops working until someone signs in on it again. What '
              'it already saved stays on that phone.'),
      actionLabel: tr('Sign out'),
    );
    if (yes) await _run(() => SyncService.signOutPhone(phone.id), phone.name);
  }

  Future<void> _signOutOthers() async {
    final yes = await showConfirmSheet(
      context: context,
      title: onComputer
          ? tr('Sign out all other devices?')
          : tr('Sign out all other phones?'),
      message: onComputer
          ? tr('Every device except this one has to sign in again. Changes '
              'they have not sent yet are sent after that.')
          : tr('Every phone except this one has to sign in again. Changes '
              'they have not sent yet are sent after that.'),
      actionLabel: _signOutAllLabel,
    );
    if (yes) {
      await _run(SyncService.signOutOtherPhones,
          onComputer ? tr('All other devices') : tr('All other phones'));
    }
  }

  static String get _signOutAllLabel => onComputer
      ? tr('Sign out all other devices')
      : tr('Sign out all other phones');

  /// A device's icon: a computer's name says Windows (or a browser's does).
  static IconData _iconOf(SignedInPhone p) {
    if (!onComputer) return Icons.phone_android_rounded;
    final name = p.name.toLowerCase();
    return RegExp(r'windows|desktop|laptop|pc\b|browser|chrome|edge|mac')
            .hasMatch(name)
        ? Icons.computer_rounded
        : Icons.phone_android_rounded;
  }

  static String _seen(DateTime? time) {
    if (time == null) return tr('Not used yet');
    if (DateTime.now().difference(time).inMinutes < 10) {
      return tr('Active now');
    }
    return tr(
        'Last used {time}', {'time': DateFormat('d MMM, HH:mm').format(time)});
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final phones = _phones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
            onComputer ? tr('Signed-in devices') : tr('Signed-in phones')),
        MenuGroup(children: [
          if (phones == null)
            MenuTile(
              icon: _error == null
                  ? (onComputer
                      ? Icons.devices_rounded
                      : Icons.phone_android_rounded)
                  : Icons.wifi_off_rounded,
              title: _error == null
                  ? (onComputer
                      ? tr('Looking for devices…')
                      : tr('Looking for phones…'))
                  : (onComputer
                      ? tr('Could not load the devices')
                      : tr('Could not load the phones')),
              subtitle: _error == null ? null : tr('Tap to try again'),
              showChevron: false,
              onTap: _error == null
                  ? null
                  : () {
                      setState(() => _error = null);
                      _load();
                    },
            )
          else
            for (final p in phones)
              MenuTile(
                key: ValueKey('phone-${p.id}'),
                icon: p.current && onComputer
                    ? Icons.computer_rounded
                    : _iconOf(p),
                title: p.name.isEmpty
                    ? (onComputer ? tr('Device') : tr('Phone'))
                    : p.name,
                subtitle: p.current
                    ? (onComputer ? tr('This computer') : tr('This phone'))
                    : _seen(p.lastUsed),
                showChevron: false,
                iconColor: p.current ? colors.success : null,
                iconBackground: p.current ? colors.successSoft : null,
                trailing: p.current
                    ? null
                    : IconButton(
                        tooltip: tr('Sign out'),
                        onPressed: _busy ? null : () => _signOut(p),
                        icon: Icon(Icons.logout_rounded, color: colors.danger),
                      ),
              ),
        ]),
        if (phones != null && phones.any((p) => !p.current)) ...[
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: _signOutAllLabel,
            icon: Icons.phonelink_erase_rounded,
            style: AppButtonStyle.secondary,
            onPressed: _busy ? null : _signOutOthers,
          ),
        ],
      ],
    );
  }
}
