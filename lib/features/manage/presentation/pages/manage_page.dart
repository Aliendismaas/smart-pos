import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/utils/on_web.dart';
import '../../../../core/data/businesses.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/l10n/language_picker.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/theme_reveal.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../backup/backup_service.dart';
import '../../../customers/presentation/widgets/customer_sheets.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../reminders/reminders.dart';
import '../../../reminders/reminders_page.dart';
import '../../../settings/presentation/bloc/printer_bloc.dart';
import '../../../settings/presentation/bloc/printer_state.dart';
import '../../../staff/staff.dart';
import '../../../workers/pages/work_ui.dart';
import '../../../workers/work_store.dart';
import '../widgets/plan_card.dart';
import '../widgets/profile_card.dart';

/// Last tab: who and which shop, then plain groups of links to every other
/// feature. A row is one line; the right side only shows what is worth
/// knowing now (money owed, a printer connected).
class ManagePage extends StatelessWidget {
  const ManagePage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final staff = StaffSession.instance;

    return ListenableBuilder(
      // Hides what the signed-in person can't open.
      listenable: staff,
      builder: (context, _) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottom + 24),
            children: [
              const ProfileCard(),
              if (staff.can(Permission.manageAccount)) const PlanCard(),
              const _MyAttendance(),
              ..._groups(context, staff.can),
              const SizedBox(height: 24),
              Text(
                'Trezora',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The menu, without the rows (and groups) this person can't use.
  List<Widget> _groups(BuildContext context, bool Function(Permission) can) {
    final colors = PosColors.of(context);

    Widget link(String key, IconData icon, String title, String path) =>
        MenuTile(
          key: ValueKey(key),
          icon: icon,
          title: title,
          onTap: () => context.push(path),
        );

    final groups = <List<Widget>>[
      // Money.
      [
        if (can(Permission.viewReports))
          link('manage-day', AppIcons.dayDone, tr('End of day'), '/end-of-day'),
        AccountsBuilder(builder: (context, accounts) {
          final owed = accounts.values
              .where((a) => a.balance > 0.5)
              .fold<double>(0, (sum, a) => sum + a.balance);
          return MenuTile(
            key: const ValueKey('manage-customers'),
            icon: AppIcons.customers,
            title: tr('Customers'),
            value: owed > 0 ? formatTzs(owed) : null,
            valueColor: colors.warning,
            onTap: () => context.push('/customers'),
          );
        }),
        link('manage-invoices', AppIcons.invoice, tr('Invoices & estimates'),
            '/invoices'),
        if (can(Permission.manageExpenses))
          link('manage-expenses', AppIcons.wallet, tr('Expenses'), '/expenses'),
        if (can(Permission.manageAccounts))
          link(
              'manage-accounts', AppIcons.bank, tr('Cash & bank'), '/accounts'),
        if (can(Permission.viewReports)) ...[
          link('manage-profit', AppIcons.trend, tr('Profit & loss'),
              '/profit-loss'),
          link('manage-reports', AppIcons.chart, tr('Reports'), '/dashboard'),
        ],
        if (can(Permission.manageShop))
          link('manage-loyalty', AppIcons.gift, tr('Loyalty points'),
              '/loyalty'),
      ],
      // Stock. Products have their own tab.
      [
        if (can(Permission.manageStock))
          BlocBuilder<ProductBloc, ProductState>(
            builder: (context, state) {
              final restock = state.products
                  .where((p) => p.isLowStock || p.isOutOfStock)
                  .length;
              return MenuTile(
                key: const ValueKey('manage-inventory'),
                icon: AppIcons.stock,
                title: tr('Inventory'),
                value: restock == 0
                    ? null
                    : tr('{n} to restock', {'n': '$restock'}),
                valueColor: colors.warning,
                onTap: () => context.push('/inventory'),
              );
            },
          ),
        link('manage-catalogue', AppIcons.catalogue, tr('Catalogue'),
            '/catalogue'),
        if (can(Permission.manageProducts))
          link('manage-labels', AppIcons.labels, tr('Print labels'),
              '/products/labels'),
      ],
      // The shop and the people in it.
      [
        if (can(Permission.manageShop))
          link('manage-shop', AppIcons.shop, tr('Shop details'), '/shop'),
        if (can(Permission.manageAccount))
          MenuTile(
            key: const ValueKey('manage-businesses'),
            icon: AppIcons.businesses,
            title: tr('My businesses'),
            value: Businesses.others.isEmpty
                ? null
                : '${Businesses.others.length + 1}',
            onTap: () => context.push('/businesses'),
          ),
        if (can(Permission.manageStaff))
          link('manage-staff', AppIcons.staff, tr('Staff'), '/staff'),
        if (can(Permission.manageAttendance))
          link('manage-workers', AppIcons.attendance, tr('Attendance & salary'),
              '/workers'),
        if (can(Permission.manageShop))
          link('receipt-look', AppIcons.sales, tr('Receipt look'),
              '/shop/receipt'),
        if (!onComputer)
        BlocBuilder<PrinterBloc, PrinterState>(
          builder: (context, state) {
            final name = state.connectedName;
            return MenuTile(
              key: const ValueKey('manage-printer'),
              icon: AppIcons.printer,
              title: tr('Receipt printer'),
              value: name == null || name.isEmpty ? null : name,
              onTap: () => context.push('/settings'),
            );
          },
        ),
        if (can(Permission.manageStaff))
          link('manage-activity', AppIcons.history, tr('Activity log'),
              '/activity'),
        if (can(Permission.manageProducts))
          link(
              'manage-bin', AppIcons.delete, tr('Recycle bin'), '/recycle-bin'),
      ],
      // Keeping the data safe.
      if (can(Permission.manageAccount))
        [
          _Settings(
            keys: const [BackupService.lastBackupKey],
            builder: (context) {
              final never = !HiveDatabase.isOpen(HiveDatabase.settingsBoxName) ||
                  BackupService.lastBackup == null;
              return MenuTile(
                key: const ValueKey('manage-backup'),
                icon: never ? AppIcons.unsafe : AppIcons.safe,
                title: tr('Backup & Restore'),
                iconColor: never ? colors.danger : colors.success,
                iconBackground: never ? colors.dangerSoft : colors.successSoft,
                onTap: () => context.push('/backup'),
              );
            },
          ),
          link('manage-export', AppIcons.sheet, tr('Export to Excel'),
              '/export'),
          _Settings(
            // Signing in or out, and syncs, update the row.
            keys: const ['sync_auth_token'],
            also: SyncService.busy,
            builder: (context) => MenuTile(
              key: const ValueKey('manage-account'),
              icon: AppIcons.sync,
              title: tr('Online account'),
              value: !SyncService.isConnected
                  ? tr('Off')
                  : SyncService.busy.value
                      ? tr('Syncing…')
                      : tr('On'),
              onTap: () => context.push('/account'),
            ),
          ),
        ],
      // The app itself.
      [
        _ThemeTile(dark: colors.isDark),
        const LanguageTile(),
        if (can(Permission.manageStock))
          ListenableBuilder(
            listenable: ReminderSettings.changes,
            builder: (context, _) {
              final s = ReminderSettings.current;
              return MenuTile(
                key: const ValueKey('manage-reminders'),
                icon: AppIcons.bell,
                title: tr('Reminders'),
                value: onComputer
                    ? null
                    : s.on
                        ? timeLabel(s.hour, s.minute)
                        : tr('Off'),
                onTap: () => context.push('/reminders/settings'),
              );
            },
          ),
        link('manage-help', AppIcons.help, tr('Help & support'), '/help'),
        link('manage-about', AppIcons.info, tr('About'), '/about'),
      ],
    ];
    return [
      for (final rows in groups)
        if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xl),
            child: MenuGroup(children: rows),
          ),
    ];
  }
}

/// Rebuilds when one of these settings (or [also]) changes.
class _Settings extends StatelessWidget {
  final List<String> keys;
  final Listenable? also;
  final WidgetBuilder builder;

  const _Settings({required this.keys, required this.builder, this.also});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        also,
        if (HiveDatabase.isOpen(HiveDatabase.settingsBoxName))
          HiveDatabase.settingsBox.listenable(keys: keys),
      ]),
      builder: (context, _) => builder(context),
    );
  }
}

/// Clock in and out, for someone whose PIN is linked to a worker.
class _MyAttendance extends StatelessWidget {
  const _MyAttendance();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: WorkStore.changes,
      builder: (context, _) {
        final me = WorkStore.mine;
        if (me == null) return const SizedBox.shrink();
        final open = WorkStore.openDay(me.id);
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: MenuGroup(children: [
            MenuTile(
              key: const ValueKey('my-attendance'),
              icon: AppIcons.clock,
              title: tr('My attendance'),
              value: open == null ? null : timesLabel(open),
              onTap: () => context.push('/my-attendance'),
            ),
          ]),
        );
      },
    );
  }
}

/// "Theme" row with a sun/moon switch; the new theme spreads out from it.
class _ThemeTile extends StatefulWidget {
  final bool dark;

  const _ThemeTile({required this.dark});

  @override
  State<_ThemeTile> createState() => _ThemeTileState();
}

class _ThemeTileState extends State<_ThemeTile> {
  final _toggle = GlobalKey();

  void _flip() {
    final origin = _toggle.currentContext == null
        ? null
        : centreOf(_toggle.currentContext!);
    setDarkMode(context, !widget.dark, origin: origin);
  }

  @override
  Widget build(BuildContext context) {
    return MenuTile(
      icon: widget.dark ? AppIcons.moon : AppIcons.sun,
      title: tr('Theme'),
      value: widget.dark ? tr('Dark') : tr('Light'),
      onTap: _flip,
      trailing: ThemeToggle(key: _toggle, dark: widget.dark, onTap: _flip),
    );
  }
}
