import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/sync_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../staff.dart';
import '../../../core/l10n/l10n.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/table_parts.dart';

part 'staff_desktop.dart';

/// Everyone who uses the till, and turning PIN login on or off.
/// Route: /staff.
class StaffPage extends StatelessWidget implements DesktopLayout {
  const StaffPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopStaff(this);
    final colors = PosColors.of(context);
    final session = StaffSession.instance;
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final enabled = session.enabled;
            final people = session.members;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: tr('Back'),
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go('/manage'),
                        icon: Icon(AppIcons.back,
                            size: 26, color: colors.textPrimary),
                      ),
                      Expanded(
                        child: Text(
                          tr('Staff'),
                          style: TextStyle(
                            fontSize: AppSize.pageTitle,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (enabled)
                        HeaderAction(
                          icon: Icons.person_add_alt_1_rounded,
                          tooltip: tr('Add staff'),
                          filled: true,
                          onPressed: () => context.push('/staff/edit'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    // Starts at the top when PIN login is turned on or off.
                    key: ValueKey(enabled),
                    padding: EdgeInsets.fromLTRB(
                        AppSpacing.page,
                        4,
                        AppSpacing.page,
                        MediaQuery.paddingOf(context).bottom + 24),
                    children: enabled
                        ? _list(context, colors, session, people)
                        : _intro(context, colors),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _intro(BuildContext context, PosColors colors) => [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.groups_2_outlined,
                  color: Colors.white, size: 34),
              const SizedBox(height: 12),
              Text(
                tr('Give everyone their own PIN'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr('See who made each sale, and keep prices, stock and reports '
                'for the people you trust. Works without internet.'),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 15,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        SectionTitle(tr('What each role can do')),
        const _Roles(),
        if (!SyncService.isConnected) ...[
          const SizedBox(height: AppSpacing.md),
          _Tip(
            text: tr('Tip: set up an online account first (Manage → Online '
                'account). Then a forgotten owner PIN can be reset with the '
                'account password, and staff can use their PIN on every '
                'phone.'),
            colors: colors,
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        AppButton(
          label: tr('Set up staff'),
          icon: Icons.lock_person_outlined,
          onPressed: () => context.push('/staff/edit?setup=1'),
        ),
      ];

  List<Widget> _list(BuildContext context, PosColors colors,
      StaffSession session, List<StaffMember> people) {
    final me = session.current;
    return [
      MenuGroup(children: [
        for (final m in people)
          MenuTile(
            icon: m.role.icon,
            title: m.name,
            subtitle: [
              m.role.label,
              if (m.id == me?.id) tr('You'),
              if (!m.active) tr("Can't sign in"),
            ].join(' · '),
            iconColor: m.active ? null : colors.textMuted,
            iconBackground: m.active ? null : colors.stepperBg,
            onTap: () => context.push('/staff/edit/${m.id}'),
          ),
      ]),
      const SizedBox(height: AppSpacing.lg),
      AppButton(
        label: tr('Add staff'),
        icon: Icons.person_add_alt_1_rounded,
        style: AppButtonStyle.tonal,
        onPressed: () => context.push('/staff/edit'),
      ),
      SectionTitle(tr('What each role can do')),
      const _Roles(),
      const SizedBox(height: AppSpacing.xl),
      AppButton(
        label: tr('Turn off PIN login'),
        icon: Icons.lock_open_rounded,
        style: AppButtonStyle.dangerTonal,
        onPressed: () => _turnOff(context, session),
      ),
    ];
  }

  Future<void> _turnOff(BuildContext context, StaffSession session) async {
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Turn off PIN login?'),
      message: tr('All staff and their PINs are removed, on every phone '
          'of this shop. Anyone using the app can then do everything. '
          'Past sales keep the name of who served them.'),
      actionLabel: tr('Turn off'),
    );
    if (yes) await session.turnOff();
  }
}

class _Roles extends StatelessWidget {
  const _Roles();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      child: Column(
        children: [
          for (final role in StaffRole.values) ...[
            if (role != StaffRole.owner) const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconChip(icon: role.icon, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        role.label,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        role.description,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final String text;
  final PosColors colors;

  const _Tip({required this.text, required this.colors});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.warningSoft,
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: colors.warning, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                    fontSize: 14, height: 1.35, color: colors.textPrimary),
              ),
            ),
          ],
        ),
      );
}
