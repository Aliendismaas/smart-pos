import '../../../loyalty/loyalty.dart';
import '../../../reminders/reminders.dart';
import '../../../reminders/reminders_page.dart';
import '../../../subscription/subscription.dart';
import '../../../subscription/subscription_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../account/account_photo.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../customers/presentation/widgets/customer_sheets.dart';
import '../../../invoices/domain/invoice.dart';
import '../../../invoices/presentation/invoices_cubit.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../settings/presentation/bloc/printer_bloc.dart';
import '../../../settings/presentation/bloc/printer_state.dart';
import '../../../../core/widgets/theme_reveal.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../backup/backup_service.dart';
import '../../../staff/staff.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/l10n/language_picker.dart';
import '../../../safety/recycle_bin.dart';
import '../../../../core/data/businesses.dart';
import '../../../workers/pages/work_ui.dart';
import '../../../workers/work_store.dart';

/// Last tab: the shop card and grouped links to every other feature.
class ManagePage extends StatelessWidget {
  const ManagePage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final isDark = colors.isDark;

    final staff = StaffSession.instance;
    return ListenableBuilder(
      // Hides what the signed-in person can't open.
      listenable: staff,
      builder: (context, _) => Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.only(bottom: bottom + 24),
          children: [
            TabHeader(title: tr('Manage')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _ShopCard(),
                  if (staff.can(Permission.manageAccount))
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: MenuGroup(children: [
                        Builder(builder: (context) {
                          final others = Businesses.others.length;
                          return MenuTile(
                            key: const ValueKey('manage-businesses'),
                            icon: Icons.add_business_outlined,
                            title: tr('My businesses'),
                            subtitle: others == 0
                                ? tr('Have another business? Add it here')
                                : tr('Switch to another one or add more'),
                            value: others == 0 ? null : '${others + 1}',
                            onTap: () => context.push('/businesses'),
                          );
                        }),
                      ]),
                    ),
                  if (staff.current != null) _SignedInCard(member: staff.current!),
                  ListenableBuilder(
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
                            icon: Icons.schedule_rounded,
                            title: tr('My attendance'),
                            subtitle: open == null
                                ? tr('Clock in and see your days')
                                : timesLabel(open),
                            onTap: () => context.push('/my-attendance'),
                          ),
                        ]),
                      );
                    },
                  ),
                  SectionTitle(tr('Money')),
                  MenuGroup(children: [
                    if (staff.can(Permission.viewReports))
                    MenuTile(
                      icon: Icons.point_of_sale_rounded,
                      title: tr('End of day'),
                      subtitle: tr('Count the cash and close the day'),
                      iconColor: colors.success,
                      iconBackground: colors.successSoft,
                      onTap: () => context.push('/end-of-day'),
                    ),
                    AccountsBuilder(builder: (context, accounts) {
                      final owed = accounts.values
                          .where((a) => a.balance > 0.5)
                          .fold<double>(0, (sum, a) => sum + a.balance);
                      return MenuTile(
                        icon: Icons.people_alt_outlined,
                        title: tr('Customers'),
                        subtitle: owed > 0
                            ? tr('Owed to you: {amount}', {'amount': formatTzs(owed)})
                            : tr('Sell on credit and track who owes you'),
                        iconColor: colors.warning,
                        iconBackground: colors.warningSoft,
                        onTap: () => context.push('/customers'),
                      );
                    }),
                    if (staff.can(Permission.manageShop))
                    ListenableBuilder(
                      listenable: LoyaltyStore.changes,
                      builder: (context, _) => MenuTile(
                        key: const ValueKey('manage-loyalty'),
                        icon: Icons.stars_outlined,
                        title: tr('Loyalty points'),
                        subtitle: LoyaltyStore.rules.on
                            ? tr('1 point for every {amount}',
                                {'amount': formatTzs(LoyaltyStore.rules.spend)})
                            : tr('Thank customers who come back'),
                        onTap: () => context.push('/loyalty'),
                      ),
                    ),
                    Builder(builder: (context) {
                      final state = context.watch<InvoicesCubit?>()?.state;
                      final invoices = state?.of(InvoiceKind.invoice).length ?? 0;
                      final estimates =
                          state?.of(InvoiceKind.estimate).length ?? 0;
                      return MenuTile(
                        key: const ValueKey('manage-invoices'),
                        icon: Icons.description_outlined,
                        title: tr('Invoices & estimates'),
                        subtitle: invoices + estimates == 0
                            ? tr('A4 invoices and price quotes to share')
                            : '${trn(invoices, '{n} invoice', '{n} invoices')} · '
                                '${trn(estimates, '{n} estimate', '{n} estimates')}',
                        onTap: () => context.push('/invoices'),
                      );
                    }),
                    if (staff.can(Permission.manageAccounts))
                    MenuTile(
                      key: const ValueKey('manage-accounts'),
                      icon: Icons.account_balance_outlined,
                      title: tr('Cash & bank'),
                      subtitle: tr('What is in the drawer, mobile money and '
                          'bank'),
                      onTap: () => context.push('/accounts'),
                    ),
                    if (staff.can(Permission.viewReports))
                    MenuTile(
                      icon: Icons.trending_up_rounded,
                      title: tr('Profit & loss'),
                      subtitle: tr('What you made after costs, by month'),
                      iconColor: colors.success,
                      iconBackground: colors.successSoft,
                      onTap: () => context.push('/profit-loss'),
                    ),
                    if (staff.can(Permission.viewReports))
                    MenuTile(
                      icon: Icons.insights_rounded,
                      title: tr('Reports'),
                      subtitle: tr('Sales, profit and how customers paid'),
                      onTap: () => context.push('/dashboard'),
                    ),
                    if (staff.can(Permission.manageExpenses))
                    MenuTile(
                      icon: Icons.account_balance_wallet_outlined,
                      title: tr('Expenses'),
                      subtitle: tr('Rent, salaries and other costs'),
                      iconColor: colors.coral,
                      iconBackground: colors.coralSoft,
                      onTap: () => context.push('/expenses'),
                    ),
                  ]),
                  SectionTitle(tr('Stock')),
                  MenuGroup(children: [
                    if (staff.can(Permission.manageStock))
                    BlocBuilder<ProductBloc, ProductState>(
                      builder: (context, state) {
                        final restock = state.products
                            .where((p) => p.isLowStock || p.isOutOfStock)
                            .length;
                        return MenuTile(
                          icon: Icons.warehouse_outlined,
                          title: tr('Inventory'),
                          subtitle: restock == 0
                              ? tr('Receive stock, counts and write-offs')
                              : trn(restock, '{n} product needs restocking',
                                  '{n} products need restocking'),
                          iconColor: colors.warning,
                          iconBackground: colors.warningSoft,
                          onTap: () => context.push('/inventory'),
                        );
                      },
                    ),
                    BlocBuilder<ProductBloc, ProductState>(
                      buildWhen: (p, c) =>
                          p.products.length != c.products.length,
                      builder: (context, state) => MenuTile(
                        icon: Icons.inventory_2_outlined,
                        title: tr('Products'),
                        value: '${state.products.length}',
                        onTap: () => context.go('/products'),
                      ),
                    ),
                    MenuTile(
                      key: const ValueKey('manage-catalogue'),
                      icon: Icons.menu_book_outlined,
                      title: tr('Catalogue'),
                      subtitle: tr('Send products and prices to customers'),
                      iconColor: colors.success,
                      iconBackground: colors.successSoft,
                      onTap: () => context.push('/catalogue'),
                    ),
                    if (staff.can(Permission.manageProducts))
                    MenuTile(
                      icon: Icons.add_box_outlined,
                      title: tr('Add product'),
                      onTap: () => context.push('/products/add'),
                    ),
                    if (staff.can(Permission.manageProducts))
                    MenuTile(
                      icon: Icons.qr_code_2_rounded,
                      title: tr('Print labels'),
                      subtitle: tr('Barcodes for items without one'),
                      onTap: () => context.push('/products/labels'),
                    ),
                  ]),
                  SectionTitle(tr('Shop & devices')),
                  MenuGroup(children: [
                    if (staff.can(Permission.manageShop))
                    MenuTile(
                      icon: Icons.storefront_outlined,
                      title: tr('Shop details'),
                      subtitle: tr('Name, ways to pay, VAT and receipt'),
                      onTap: () => context.push('/shop'),
                    ),
                    if (staff.can(Permission.manageShop))
                    MenuTile(
                      key: const ValueKey('receipt-look'),
                      icon: Icons.receipt_long_outlined,
                      title: tr('Receipt look'),
                      subtitle: tr('Layout, what it shows and paper size'),
                      onTap: () => context.push('/shop/receipt'),
                    ),
                    BlocBuilder<PrinterBloc, PrinterState>(
                      builder: (context, state) {
                        final name = state.connectedName;
                        return MenuTile(
                          icon: Icons.print_outlined,
                          title: tr('Receipt printer'),
                          subtitle: name == null || name.isEmpty
                              ? tr('Not connected')
                              : tr('Connected · {name}', {'name': name}),
                          onTap: () => context.push('/settings'),
                        );
                      },
                    ),
                    if (staff.can(Permission.manageAttendance))
                    MenuTile(
                      key: const ValueKey('manage-workers'),
                      icon: Icons.event_available_outlined,
                      title: tr('Attendance & salary'),
                      subtitle: staff.can(Permission.managePay)
                          ? tr('Who came to work and what to pay them')
                          : tr('Mark who came to work'),
                      iconColor: colors.success,
                      iconBackground: colors.successSoft,
                      onTap: () => context.push('/workers'),
                    ),
                    if (staff.can(Permission.manageStaff))
                    MenuTile(
                      icon: Icons.groups_2_outlined,
                      title: tr('Staff'),
                      subtitle: staff.enabled
                          ? trn(staff.members.length, '{n} person · PIN login on',
                              '{n} people · PIN login on')
                          : tr('Give everyone their own PIN'),
                      onTap: () => context.push('/staff'),
                    ),
                    if (staff.can(Permission.manageAccount))
                    AnimatedBuilder(
                      animation: Listenable.merge([
                        if (Hive.isBoxOpen(HiveDatabase.settingsBoxName))
                          HiveDatabase.settingsBox.listenable(
                              keys: [BackupService.lastBackupKey]),
                      ]),
                      builder: (context, _) {
                        final last =
                            Hive.isBoxOpen(HiveDatabase.settingsBoxName)
                                ? BackupService.lastBackup
                                : null;
                        return MenuTile(
                          icon: Icons.settings_backup_restore_rounded,
                          title: tr('Backup & Restore'),
                          subtitle: last == null
                              ? tr('Not backed up yet')
                              : tr('Last backup {last}', {'last': _backupAgo(last)}),
                          iconColor: last == null ? colors.danger : null,
                          iconBackground:
                              last == null ? colors.dangerSoft : null,
                          onTap: () => context.push('/backup'),
                        );
                      },
                    ),
                    if (staff.can(Permission.manageAccount))
                    MenuTile(
                      icon: Icons.file_download_outlined,
                      title: tr('Export to Excel'),
                      subtitle: tr('Sales, stock and customers in one file'),
                      onTap: () => context.push('/export'),
                    ),
                    if (staff.can(Permission.manageStaff))
                    MenuTile(
                      icon: Icons.manage_search_rounded,
                      title: tr('Activity log'),
                      subtitle: tr('Who changed, deleted or refunded what'),
                      onTap: () => context.push('/activity'),
                    ),
                    if (staff.can(Permission.manageProducts))
                    ListenableBuilder(
                      listenable:
                          RecycleBin.changes ?? Listenable.merge(const []),
                      builder: (context, _) {
                        final count = RecycleBin.items().length;
                        return MenuTile(
                          icon: Icons.delete_outline_rounded,
                          title: tr('Recycle bin'),
                          subtitle: tr('Bring back what was deleted'),
                          value: count == 0 ? null : '$count',
                          onTap: () => context.push('/recycle-bin'),
                        );
                      },
                    ),
                    if (staff.can(Permission.manageAccount))
                    ValueListenableBuilder<Subscription?>(
                      valueListenable: SubscriptionStore.current,
                      builder: (context, sub, _) {
                        final status = sub?.statusAt(SubscriptionStore.now);
                        final warn = sub != null &&
                            sub.needsAttentionAt(SubscriptionStore.now);
                        final bad = status != null && !status.canSell ||
                            status == SubStatus.grace;
                        return MenuTile(
                          key: const ValueKey('subscription-tile'),
                          icon: Icons.workspace_premium_outlined,
                          title: tr('Subscription'),
                          subtitle: subscriptionSummary(sub),
                          iconColor: bad
                              ? colors.danger
                              : warn
                                  ? colors.warning
                                  : null,
                          iconBackground: bad
                              ? colors.dangerSoft
                              : warn
                                  ? colors.warningSoft
                                  : null,
                          onTap: () => context.push('/subscription'),
                        );
                      },
                    ),
                    if (staff.can(Permission.manageAccount))
                    AnimatedBuilder(
                      // Signing in or out, and syncs, update the row.
                      animation: Listenable.merge([
                        SyncService.busy,
                        if (Hive.isBoxOpen(HiveDatabase.settingsBoxName))
                          HiveDatabase.settingsBox.listenable(
                              keys: ['sync_auth_token', 'sync_business_name']),
                      ]),
                      builder: (context, _) => MenuTile(
                        icon: Icons.cloud_sync_outlined,
                        title: tr('Online account'),
                        subtitle: !SyncService.isConnected
                            ? tr('Off · back up and use more phones')
                            : SyncService.busy.value
                                ? tr('Syncing…')
                                : tr('On · {businessName}', {'businessName': SyncService.businessName}),
                        iconColor: colors.success,
                        iconBackground: colors.successSoft,
                        onTap: () => context.push('/account'),
                      ),
                    ),
                  ]),
                  SectionTitle(tr('App')),
                  MenuGroup(children: [
                    _ThemeTile(dark: isDark),
                    if (staff.can(Permission.manageStock))
                    ListenableBuilder(
                      listenable: ReminderSettings.changes,
                      builder: (context, _) {
                        final s = ReminderSettings.current;
                        return MenuTile(
                          key: const ValueKey('manage-reminders'),
                          icon: Icons.notifications_active_outlined,
                          title: tr('Reminders'),
                          subtitle: s.on
                              ? tr('Every day at {time}',
                                  {'time': timeLabel(s.hour, s.minute)})
                              : tr('Debts, stock and expiry dates, once a day'),
                          onTap: () => context.push('/reminders/settings'),
                        );
                      },
                    ),
                    const LanguageTile(),
                    MenuTile(
                      key: const ValueKey('manage-help'),
                      icon: Icons.help_outline_rounded,
                      title: tr('Help & support'),
                      subtitle: tr('Answers to questions, or talk to us'),
                      onTap: () => context.push('/help'),
                    ),
                    MenuTile(
                      key: const ValueKey('manage-about'),
                      icon: Icons.info_outline_rounded,
                      title: tr('About'),
                      onTap: () => context.push('/about'),
                    ),
                  ]),
                  const SizedBox(height: 24),
                  Text(
                    'Smart POS',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// Indigo card with the shop's initials, name and contact line.
class _ShopCard extends StatelessWidget {
  const _ShopCard();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ShopBloc, ShopState>(
      builder: (context, state) {
        final shop = state is ShopLoaded ? state.shop : null;
        final name = (shop?.name ?? '').trim();
        final contact = [
          shop?.phoneNumber ?? '',
          shop?.addressLine1 ?? '',
        ].where((s) => s.trim().isNotEmpty).join(' · ');
        final initials = name.isEmpty
            ? 'S'
            : name
                .split(RegExp(r'\s+'))
                .where((w) => w.isNotEmpty)
                .take(2)
                .map((w) => w[0].toUpperCase())
                .join();

        return GestureDetector(
          onTap: () => context.push('/shop'),
          child: HeroCard(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.16),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35), width: 2),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initials,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? tr('Set up your shop') : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        contact.isEmpty
                            ? tr('Add your name, phone and address')
                            : contact,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(height: 10),
                      HeroPill(
                        label: tr('Edit shop details'),
                        trailingIcon: Icons.chevron_right_rounded,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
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
      icon: widget.dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
      title: tr('Theme'),
      subtitle: widget.dark ? tr('Dark') : tr('Light'),
      onTap: _flip,
      trailing: ThemeToggle(key: _toggle, dark: widget.dark, onTap: _flip),
    );
  }
}

/// Who is signed in (PIN login on), with a quick way to hand over.
class _SignedInCard extends StatelessWidget {
  final StaffMember member;

  const _SignedInCard({required this.member});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: SectionCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        child: Row(
          children: [
            StaffAvatar(member: member, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    member.role.label,
                    style:
                        TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: StaffSession.instance.lock,
              icon: const Icon(Icons.lock_outline_rounded, size: 18),
              label: Text(tr('Lock')),
            ),
          ],
        ),
      ),
    );
  }
}

String _backupAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return tr('just now');
  if (diff.inMinutes < 60) return tr('{inMinutes} min ago', {'inMinutes': diff.inMinutes});
  if (diff.inHours < 24) return tr('{inHours} h ago', {'inHours': diff.inHours});
  if (diff.inDays == 1) return tr('yesterday');
  return tr('{inDays} days ago', {'inDays': diff.inDays});
}
