import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../inventory/presentation/widgets/expiry_widgets.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../reminders/reminders.dart';
import '../../../reminders/reminders_page.dart';
import '../../../sales/domain/entities/sale_transaction.dart';
import '../../../sales/presentation/bloc/sales_bloc.dart';
import '../../../sales/presentation/dashboard_summary.dart';
import '../../../staff/staff.dart';
import '../../../onboarding/onboarding.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../subscription/subscription_banner.dart';
import '../../../workers/pages/my_attendance_page.dart';
import '../../../desktop/desktop_dashboard.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../ai/ai_card.dart';
import '../../../customers/presentation/customers_cubit.dart';
import '../../../invoices/domain/invoice.dart';
import '../../../invoices/presentation/invoice_editor_page.dart';
import '../../../invoices/presentation/invoices_cubit.dart';

/// First tab: today's numbers, stock alerts, shortcuts and recent sales.
class HomeTabPage extends StatelessWidget
    implements DesktopLayout {
  /// Fixed "now" for tests; the real clock otherwise.
  final DateTime? now;

  const HomeTabPage({super.key, this.now});

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return DesktopDashboard(now: now);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: BlocBuilder<ShopBloc, ShopState>(
                builder: (context, state) {
                  final name =
                      state is ShopLoaded ? state.shop.name.trim() : '';
                  return TabHeader(
                    title: tr('Home'),
                    leading: _ShopBadge(name: name),
                    actions: [
                      if (StaffSession.instance.enabled)
                        HeaderAction(
                          icon: Icons.lock_outline_rounded,
                          tooltip: tr('Lock and switch person'),
                          onPressed: StaffSession.instance.lock,
                        ),
                      ListenableBuilder(
                        listenable: ReminderSettings.changes,
                        builder: (context, _) => Builder(
                          builder: (context) => HeaderAction(
                            icon: Icons.notifications_none_rounded,
                            tooltip: tr('Reminders'),
                            badge: remindersNow(context, now: now).length,
                            onPressed: () => context.push('/reminders'),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                  AppSpacing.page, 4, AppSpacing.page, bottom + 24),
              sliver: SliverList.list(
                children: [
                  const SubscriptionBanner(),
                  const ClockInCard(),
                  if (StaffSession.instance.can(Permission.manageShop))
                    const _SetupCard(),
                  BlocBuilder<ProductBloc, ProductState>(
                    buildWhen: (p, c) => p.products != c.products,
                    builder: (context, state) => _StockBanner(
                        needRestock: _needsRestock(state.products), now: now),
                  ),
                  if (StaffSession.instance.can(Permission.manageStock))
                    _ExpiryBanner(now: now),
                  const SizedBox(height: 16),
                  BlocBuilder<SalesBloc, SalesState>(
                    buildWhen: (p, c) => p.allSales != c.allSales,
                    builder: (context, state) => _TodayCard(
                      sales: _salesOn(state.allSales, now ?? DateTime.now()),
                      now: now ?? DateTime.now(),
                    ),
                  ),
                  SectionTitle(tr('Quick actions')),
                  const _QuickActions(),
                  const SizedBox(height: 16),
                  const _InvoicesAndAi(),
                  SectionTitle(
                    tr('Recent sales'),
                    actionLabel: tr('View all'),
                    onAction: () => context.go('/sales'),
                  ),
                  BlocBuilder<SalesBloc, SalesState>(
                    buildWhen: (p, c) => p.allSales != c.allSales,
                    builder: (context, state) => _RecentSales(
                      sales: state.allSales,
                      now: now ?? DateTime.now(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<Product> _needsRestock(List<Product> products) =>
      products.where((p) => p.isLowStock || p.isOutOfStock).toList();

  static List<SaleTransaction> _salesOn(
      List<SaleTransaction> sales, DateTime day) {
    return sales
        .where((s) =>
            s.dateTime.year == day.year &&
            s.dateTime.month == day.month &&
            s.dateTime.day == day.day)
        .toList();
  }
}

/// Shop initial in an indigo square, then the shop name.
class _ShopBadge extends StatelessWidget {
  final String name;

  const _ShopBadge({required this.name});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppTheme.primaryColor,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.storefront_rounded,
              color: Colors.white, size: 24),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name.isEmpty ? tr('My shop') : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: colors.textPrimary,
                ),
              ),
              Text(
                'Trezora',
                maxLines: 1,
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Green "all good" or amber "N need restock" strip.
class _StockBanner extends StatelessWidget {
  final List<Product> needRestock;

  final DateTime? now;

  const _StockBanner({required this.needRestock, this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final ok = needRestock.isEmpty;
    // Not "all caught up" above the warning about expired stock.
    if (ok &&
        StaffSession.instance.can(Permission.manageStock) &&
        expiryBook(context).expired(now ?? DateTime.now()).isNotEmpty) {
      return const SizedBox.shrink();
    }
    final out = needRestock.where((p) => p.isOutOfStock).length;
    final title = ok
        ? tr('You\'re all caught up')
        : needRestock.length == 1
            ? tr('1 product needs restocking')
            : tr('{count} products need restocking', {'count': needRestock.length});
    final subtitle = ok
        ? tr('Stock levels look healthy')
        : out > 0
            ? tr('{out} out of stock · tap to see them', {'out': out})
            : tr('Running low · tap to see them');

    return SectionCard(
      color: ok ? colors.successSoft : colors.warningSoft,
      radius: AppRadius.field + 2,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () =>
          context.go(ok ? '/products' : '/products?filter=restock'),
      child: Row(
        children: [
          Icon(
            ok
                ? Icons.check_circle_outline_rounded
                : Icons.warning_amber_rounded,
            color: ok ? colors.success : colors.warning,
            size: 28,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: colors.textMuted),
        ],
      ),
    );
  }
}

/// Red or amber strip when stock has expired or soon will.
class _ExpiryBanner extends StatelessWidget {
  final DateTime? now;

  const _ExpiryBanner({this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final at = now ?? DateTime.now();
    final book = expiryBook(context);
    final expired = book.expired(at);
    final soon = book.soon(at, ExpiryWarning.days);
    if (expired.isEmpty && soon.isEmpty) return const SizedBox.shrink();
    final bad = expired.isNotEmpty;
    final names =
        {for (final l in bad ? expired : soon) l.product.name}.join(', ');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SectionCard(
        key: const ValueKey('expiry-banner'),
        color: bad ? colors.dangerSoft : colors.warningSoft,
        radius: AppRadius.field + 2,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => context.push('/inventory/expiry'),
        child: Row(
          children: [
            Icon(
              bad ? Icons.event_busy_rounded : Icons.event_note_rounded,
              color: bad ? colors.danger : colors.warning,
              size: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bad
                        ? tr('Expired stock on the shelf')
                        : trn(soon.length, '{n} batch expires soon',
                            '{n} batches expire soon'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    names,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  final List<SaleTransaction> sales;
  final DateTime now;

  const _TodayCard({required this.sales, required this.now});

  @override
  Widget build(BuildContext context) {
    final total = sales.fold<double>(0, (sum, s) => sum + s.totalAmount);
    final units = sales.fold<int>(
        0, (sum, s) => sum + s.items.fold<int>(0, (n, i) => n + i.count));
    // Returns lower the total but aren't orders.
    final orders = sales.where((s) => !s.isReturn).length;
    final average = orders == 0 ? null : total / orders;

    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                tr('Today'),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 12),
              Flexible(
                  child: HeroPill(label: DateFormat('EEE, d MMM').format(now))),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            tr('Total sales'),
            style: TextStyle(
                fontSize: 14, color: Colors.white.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedAmount(
              value: total,
              format: formatTzs,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          if (sales.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                tr('No sales yet today'),
                style: TextStyle(
                    fontSize: 13, color: Colors.white.withValues(alpha: 0.75)),
              ),
            ),
          const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: HeroStatTile(
                    icon: Icons.receipt_long_outlined,
                    value: '$orders',
                    label: orders == 1 ? tr('order') : tr('orders'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: HeroStatTile(
                    icon: Icons.inventory_2_outlined,
                    value: '$units',
                    label: units == 1 ? tr('item') : tr('items'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: HeroStatTile(
                    icon: Icons.trending_up_rounded,
                    value: average == null ? '—' : formatAmount(average),
                    label: tr('avg. sale'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final actions = [
      (AppIcons.barcode, tr('New sale'), '/scan'),
      (AppIcons.addProduct, tr('Add product'), '/products/add'),
      (AppIcons.wallet, tr('Expense'), '/expenses/add'),
      (AppIcons.dayDone, tr('End of day'), '/end-of-day'),
    ];
    // People who can't open a screen get other shortcuts instead.
    final staff = StaffSession.instance;
    actions.removeWhere((a) {
      final need = permissionFor(a.$3);
      return need != null && !staff.can(need);
    });
    for (final extra in [
      (AppIcons.customers, tr('Customers'), '/customers'),
      (AppIcons.products, tr('Products'), '/products'),
      (AppIcons.sales, tr('Sales'), '/sales'),
    ]) {
      if (actions.length >= 4) break;
      actions.add(extra);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (icon, label, route) in actions)
          Expanded(
            child: QuickAction(
              icon: icon,
              label: label,
              onTap: () => const {'/products', '/sales'}.contains(route)
                  ? context.go(route)
                  : context.push(route),
            ),
          ),
      ],
    );
  }
}

class _RecentSales extends StatelessWidget {
  final List<SaleTransaction> sales;
  final DateTime now;

  const _RecentSales({required this.sales, required this.now});

  @override
  Widget build(BuildContext context) {
    if (sales.isEmpty) {
      return SectionCard(
        child: EmptyState(
          icon: Icons.receipt_long_rounded,
          title: tr('No sales yet'),
          message: tr('Scan a product or search by name to make your first sale.'),
          action: AppButton(
            label: tr('New sale'),
            icon: Icons.add_rounded,
            expand: false,
            height: 44,
            onPressed: () => context.push('/scan'),
          ),
        ),
      );
    }
    final recent = [...sales]..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    return MenuGroup(
      children: [
        for (final sale in recent.take(5))
          _RecentSaleTile(sale: sale, now: now),
      ],
    );
  }
}

class _RecentSaleTile extends StatelessWidget {
  final SaleTransaction sale;
  final DateTime now;

  const _RecentSaleTile({required this.sale, required this.now});

  String _when() {
    final diff = now.difference(sale.dateTime);
    if (diff.inMinutes < 1) return tr('Just now');
    if (diff.inMinutes < 60) return tr('{inMinutes} min ago', {'inMinutes': diff.inMinutes});
    final sameDay = now.year == sale.dateTime.year &&
        now.month == sale.dateTime.month &&
        now.day == sale.dateTime.day;
    if (sameDay) return DateFormat('HH:mm').format(sale.dateTime);
    return DateFormat('d MMM, HH:mm').format(sale.dateTime);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final method = PaymentSplit.normalize(sale.paymentMethod);
    final (IconData icon, Color fg, Color bg) = switch (method) {
      PaymentSplit.cash => (
          Icons.payments_outlined,
          colors.success,
          colors.successSoft
        ),
      PaymentSplit.mobileMoney => (
          Icons.phone_android_rounded,
          colors.accent,
          colors.accentSoft
        ),
      _ => (Icons.receipt_outlined, colors.warning, colors.warningSoft),
    };
    final units = sale.items.fold<int>(0, (n, i) => n + i.count);

    return InkWell(
      onTap: () => context.push('/sales/receipt/${sale.id}', extra: sale),
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          IconChip(icon: icon, color: fg, background: bg),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '#${sale.receiptNumber}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${trn(units, '{n} item', '{n} items')} · ${_when()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatTzs(sale.totalAmount),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  method,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}

/// First steps for a new shop. Gone once they're all done or hidden.
class _SetupCard extends StatefulWidget {
  const _SetupCard();

  @override
  State<_SetupCard> createState() => _SetupCardState();
}

class _SetupCardState extends State<_SetupCard> {
  bool _hidden = Onboarding.checklistHidden;

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final colors = PosColors.of(context);
    final shop = context.select((ShopBloc b) => b.state);
    final products = context.select((ProductBloc b) => b.state.products);
    final sales = context.select((SalesBloc b) => b.state.allSales);
    final name = shop is ShopLoaded ? shop.shop.name.trim() : '';
    final steps = [
      (
        tr('Add your shop details'),
        name.isNotEmpty && name != 'My Shop',
        Icons.storefront_outlined,
        '/shop',
      ),
      (
        tr('Add your first product'),
        products.isNotEmpty,
        Icons.inventory_2_outlined,
        '/products/add',
      ),
      (
        tr('Make your first sale'),
        sales.isNotEmpty,
        Icons.point_of_sale_rounded,
        '/scan',
      ),
    ];
    final done = steps.where((s) => s.$2).length;
    if (done == steps.length) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SectionCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Get set up'),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        tr('{done} of {count} done', {'done': done, 'count': steps.length}),
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Hide set-up steps'),
                  onPressed: () {
                    Onboarding.hideChecklist();
                    setState(() => _hidden = true);
                  },
                  icon: Icon(Icons.close_rounded, color: colors.textSecondary),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 8, 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: LinearProgressIndicator(
                  value: done / steps.length,
                  minHeight: 6,
                  color: colors.success,
                  backgroundColor: colors.stepperBg,
                ),
              ),
            ),
            for (final (title, ok, icon, route) in steps)
              InkWell(
                onTap: ok ? null : () => context.push(route),
                borderRadius: BorderRadius.circular(AppRadius.tile),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      ok
                          ? IconChip(
                              icon: Icons.check_rounded,
                              color: colors.success,
                              background: colors.successSoft,
                            )
                          : IconChip(icon: icon),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: ok ? colors.textSecondary : colors.textPrimary,
                            decoration: ok ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                      if (!ok)
                        Icon(Icons.chevron_right_rounded,
                            color: colors.textMuted),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Invoices to collect, and Trezora AI beside it for those who see the
/// shop's numbers.
class _InvoicesAndAi extends StatelessWidget {
  const _InvoicesAndAi();

  @override
  Widget build(BuildContext context) {
    final ai = canUseAi();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(child: _InvoicesCard()),
          if (ai) ...[
            const SizedBox(width: 12),
            const Expanded(child: TrezoraAiCard()),
          ],
        ],
      ),
    );
  }
}

class _InvoicesCard extends StatelessWidget {
  const _InvoicesCard();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final invoices =
        context.select((InvoicesCubit c) => c.state.of(InvoiceKind.invoice));
    final payments = context.select((CustomersCubit c) => c.state.payments);
    var toCollect = 0.0;
    for (final i in invoices) {
      if (i.status(payments) == InvoiceStatus.cancelled) continue;
      toCollect += i.balance(payments);
    }
    final radius = BorderRadius.circular(20);
    return Material(
      key: const ValueKey('home-invoices'),
      color: colors.card,
      shape: RoundedRectangleBorder(
          borderRadius: radius, side: BorderSide(color: colors.border)),
      child: InkWell(
        borderRadius: radius,
        onTap: () => context.push('/invoices'),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(AppIcons.invoice, size: 19, color: colors.accent),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: tr('New invoice'),
                    child: Material(
                      key: const ValueKey('home-new-invoice'),
                      color: colors.accent,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => openNewInvoice(context),
                        child: const SizedBox(
                          width: 32,
                          height: 32,
                          child: Icon(AppIcons.add, size: 17, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(tr('Invoices'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
              const SizedBox(height: 2),
              Text(
                  toCollect < 0.5
                      ? tr('Nothing to collect')
                      : tr('{amount} to collect',
                          {'amount': formatTzs(toCollect)}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      color: colors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
