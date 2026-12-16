import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/data/hive_database.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../customers/presentation/widgets/customer_sheets.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../settings/presentation/bloc/printer_bloc.dart';
import '../../../settings/presentation/bloc/printer_state.dart';
import '../../../../core/widgets/theme_reveal.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../staff/staff.dart';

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
            const TabHeader(title: 'Manage'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _ShopCard(),
                  if (staff.current != null) _SignedInCard(member: staff.current!),
                  const SectionTitle('Money'),
                  MenuGroup(children: [
                    if (staff.can(Permission.viewReports))
                    MenuTile(
                      icon: Icons.point_of_sale_rounded,
                      title: 'End of day',
                      subtitle: 'Count the cash and close the day',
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
                        title: 'Customers',
                        subtitle: owed > 0
                            ? 'Owed to you: ${formatTzs(owed)}'
                            : 'Sell on credit and track who owes you',
                        iconColor: colors.warning,
                        iconBackground: colors.warningSoft,
                        onTap: () => context.push('/customers'),
                      );
                    }),
                    if (staff.can(Permission.viewReports))
                    MenuTile(
                      icon: Icons.trending_up_rounded,
                      title: 'Profit & loss',
                      subtitle: 'What you made after costs, by month',
                      iconColor: colors.success,
                      iconBackground: colors.successSoft,
                      onTap: () => context.push('/profit-loss'),
                    ),
                    if (staff.can(Permission.viewReports))
                    MenuTile(
                      icon: Icons.insights_rounded,
                      title: 'Reports',
                      subtitle: 'Sales, profit and how customers paid',
                      onTap: () => context.push('/dashboard'),
                    ),
                    if (staff.can(Permission.manageExpenses))
                    MenuTile(
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'Expenses',
                      subtitle: 'Rent, salaries and other costs',
                      iconColor: colors.coral,
                      iconBackground: colors.coralSoft,
                      onTap: () => context.push('/expenses'),
                    ),
                  ]),
                  const SectionTitle('Stock'),
                  MenuGroup(children: [
                    if (staff.can(Permission.manageStock))
                    BlocBuilder<ProductBloc, ProductState>(
                      builder: (context, state) {
                        final restock = state.products
                            .where((p) => p.isLowStock || p.isOutOfStock)
                            .length;
                        return MenuTile(
                          icon: Icons.warehouse_outlined,
                          title: 'Inventory',
                          subtitle: restock == 0
                              ? 'Receive stock, counts and write-offs'
                              : '$restock ${restock == 1 ? 'product needs' : 'products need'} restocking',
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
                        title: 'Products',
                        value: '${state.products.length}',
                        onTap: () => context.go('/products'),
                      ),
                    ),
                    if (staff.can(Permission.manageProducts))
                    MenuTile(
                      icon: Icons.add_box_outlined,
                      title: 'Add product',
                      onTap: () => context.push('/products/add'),
                    ),
                    if (staff.can(Permission.manageProducts))
                    MenuTile(
                      icon: Icons.qr_code_2_rounded,
                      title: 'Print labels',
                      subtitle: 'Barcodes for items without one',
                      onTap: () => context.push('/products/labels'),
                    ),
                  ]),
                  const SectionTitle('Shop & devices'),
                  MenuGroup(children: [
                    if (staff.can(Permission.manageShop))
                    MenuTile(
                      icon: Icons.storefront_outlined,
                      title: 'Shop details',
                      subtitle: 'Name, ways to pay, VAT and receipt',
                      onTap: () => context.push('/shop'),
                    ),
                    BlocBuilder<PrinterBloc, PrinterState>(
                      builder: (context, state) {
                        final name = state.connectedName;
                        return MenuTile(
                          icon: Icons.print_outlined,
                          title: 'Receipt printer',
                          subtitle: name == null || name.isEmpty
                              ? 'Not connected'
                              : 'Connected · $name',
                          onTap: () => context.push('/settings'),
                        );
                      },
                    ),
                    if (staff.can(Permission.manageStaff))
                    MenuTile(
                      icon: Icons.groups_2_outlined,
                      title: 'Staff',
                      subtitle: staff.enabled
                          ? '${staff.members.length} ${staff.members.length == 1 ? 'person' : 'people'} · PIN login on'
                          : 'Give everyone their own PIN',
                      onTap: () => context.push('/staff'),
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
                        title: 'Online account',
                        subtitle: !SyncService.isConnected
                            ? 'Off · back up and use more phones'
                            : SyncService.busy.value
                                ? 'Syncing…'
                                : 'On · ${SyncService.businessName}',
                        iconColor: colors.success,
                        iconBackground: colors.successSoft,
                        onTap: () => context.push('/account'),
                      ),
                    ),
                  ]),
                  const SectionTitle('App'),
                  MenuGroup(children: [
                    _ThemeTile(dark: isDark),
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
                        name.isEmpty ? 'Set up your shop' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        contact.isEmpty
                            ? 'Add your name, phone and address'
                            : contact,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const HeroPill(
                        label: 'Edit shop details',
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
      title: 'Theme',
      subtitle: widget.dark ? 'Dark' : 'Light',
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
            LetterAvatar(text: member.name, size: 40),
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
              label: const Text('Lock'),
            ),
          ],
        ),
      ),
    );
  }
}
