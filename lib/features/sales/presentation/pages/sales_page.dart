import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/services/csv_export_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../shell/presentation/app_shell.dart';
import '../../domain/entities/sale_transaction.dart';
import '../bloc/sales_bloc.dart';
import '../dashboard_summary.dart';
import '../sales_overview.dart';
import '../widgets/payment_style.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../help/tips.dart';
import '../../../../core/widgets/ui/app_icons.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';
import '../../domain/sales_queries.dart';

part 'sales_desktop.dart';

/// The Sales tab: what was collected in a period, by payment method, and
/// every sale grouped by day.
class SalesPage extends StatefulWidget implements DesktopLayout {
  /// Fixed clock for tests.
  final DateTime? now;

  const SalesPage({super.key, this.now});

  @override
  State<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends State<SalesPage> {
  SalesPeriod _period = SalesPeriod.today;
  String? _method;
  String _query = '';
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    context.read<SalesBloc>().add(LoadDashboardEvent());
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) => setState(change);

  DateTime get _now => widget.now ?? DateTime.now();

  Future<void> _pickPeriod(SalesQueries sales) async {
    final now = _now;
    final picked = await showAppPickerSheet<SalesPeriod>(
      context: context,
      title: tr('Show sales for'),
      selected: _period,
      options: [
        for (final p in SalesPeriod.values)
          PickerOption(
            p,
            p.label,
            icon: p == SalesPeriod.allTime
                ? Icons.all_inclusive_rounded
                : Icons.calendar_today_rounded,
            tag: '${countIn(sales, p, now)}',
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() {
        _period = picked;
        _method = null;
      });
    }
  }

  void _showAll() => setState(() {
        _period = SalesPeriod.allTime;
        _method = null;
      });

  void _clearFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _method = null;
    });
  }

  void _openSale(SaleTransaction sale) =>
      context.push('/sales/receipt/${sale.id}', extra: sale);

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopSales(this);
    final colors = PosColors.of(context);
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: BlocBuilder<SalesBloc, SalesState>(
          builder: (context, state) {
            final now = _now;
            final sold = state.queries;
            // Only the period's sales are read; the rest is counted.
            final inPeriod = salesIn(sold, _period, now);
            final overview = SalesOverview.compute(
              sales: inPeriod,
              period: _period,
              query: _query,
              method: _method,
              now: now,
              matchesInAll:
                  _query.trim().isEmpty ? null : sold.countMatching(_query),
            );
            final none = sold.isEmpty;

            final children = <Widget>[
              const TipCard(
                Tip.sales,
                padding: EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                child: AppSearchField(
                  controller: _search,
                  hint: tr('Receipt, item or customer'),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: _CollectedCard(
                  overview: overview,
                  period: _period,
                  onPickPeriod: () => _pickPeriod(sold),
                ),
              ),
              if (overview.orders > 0)
                _PaymentFilters(
                  payments: overview.payments,
                  selected: _method,
                  onChanged: (m) => setState(() => _method = m),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page, AppSpacing.xl, AppSpacing.page, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Transactions'),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (overview.shownCount > 0)
                      Text(
                        '${overview.shownCount}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ];

            if (state.isLoading && none) {
              children.add(const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              ));
            } else if (overview.days.isEmpty) {
              children.add(Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: SectionCard(child: _empty(none, overview)),
              ));
            } else {
              for (final day in overview.days) {
                children
                  ..add(_DayHeader(day: day, now: now))
                  ..add(Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                    child: MenuGroup(
                      children: [
                        for (final sale in day.sales)
                          _SaleTile(sale: sale, onTap: () => _openSale(sale)),
                      ],
                    ),
                  ));
              }
            }

            return Column(
              children: [
                TabHeader(
                  title: tr('Sales'),
                  leading: canPop ? _BackTitle(title: tr('Sales')) : null,
                  actions: [
                    HeaderAction(
                      icon: Icons.ios_share_rounded,
                      tooltip: tr('Export these sales as CSV'),
                      onPressed: inPeriod.isEmpty
                          ? null
                          : () => CsvExportService().exportSales(inPeriod),
                    ),
                    HeaderAction(
                      icon: Icons.add_rounded,
                      tooltip: tr('New sale'),
                      filled: true,
                      onPressed: () => context.push('/scan'),
                    ),
                  ],
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async =>
                        context.read<SalesBloc>().add(LoadDashboardEvent()),
                    child: ListView(
                      padding: EdgeInsets.only(
                          bottom: AppSpacing.lg + AppShell.barInset(context)),
                      children: children,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _empty(bool none, SalesOverview overview) {
    if (none) {
      return EmptyState(
        icon: Icons.receipt_long_rounded,
        title: tr('No sales yet'),
        message: tr('Sales you complete will show up here.'),
        action: AppButton(
          label: tr('New sale'),
          icon: Icons.add_rounded,
          expand: false,
          height: 44,
          onPressed: () => context.push('/scan'),
        ),
      );
    }
    final filtered = _query.trim().isNotEmpty || _method != null;
    if (filtered) {
      final elsewhere = overview.matchesOutsidePeriod;
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: tr('Nothing matches'),
        message: elsewhere > 0 && _period != SalesPeriod.allTime
            ? trn(elsewhere, '{n} matching sale '
                'in other periods.', '{n} matching sales '
                'in other periods.')
            : tr('Try another receipt number or item name.'),
        action: elsewhere > 0 && _period != SalesPeriod.allTime
            ? AppButton(
                label: tr('Search all time'),
                style: AppButtonStyle.tonal,
                expand: false,
                height: 44,
                onPressed: _showAll,
              )
            : AppButton(
                label: tr('Clear search'),
                style: AppButtonStyle.tonal,
                expand: false,
                height: 44,
                onPressed: _clearFilters,
              ),
      );
    }
    return EmptyState(
      icon: Icons.event_busy_rounded,
      title: switch (_period) {
        SalesPeriod.today => tr('No sales today'),
        SalesPeriod.yesterday => tr('No sales yesterday'),
        SalesPeriod.thisWeek => tr('No sales this week'),
        SalesPeriod.thisMonth => tr('No sales this month'),
        SalesPeriod.lastMonth => tr('No sales last month'),
        SalesPeriod.allTime => tr('No sales yet'),
      },
      message: tr('Earlier sales are still here under another period.'),
      action: AppButton(
        label: tr('Show all sales'),
        style: AppButtonStyle.tonal,
        expand: false,
        height: 44,
        onPressed: _showAll,
      ),
    );
  }
}

class _BackTitle extends StatelessWidget {
  final String title;

  const _BackTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      children: [
        IconButton(
          tooltip: tr('Back'),
          onPressed: () => context.pop(),
          icon: Icon(AppIcons.back,
              size: 26, color: colors.textPrimary),
        ),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppSize.pageTitle,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Collected card ──

class _CollectedCard extends StatelessWidget {
  final SalesOverview overview;
  final SalesPeriod period;
  final VoidCallback onPickPeriod;

  const _CollectedCard({
    required this.overview,
    required this.period,
    required this.onPickPeriod,
  });

  @override
  Widget build(BuildContext context) {
    final average = overview.averageBill;
    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Collected'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: tr('Period: {label}', {'label': period.label}),
                excludeSemantics: true,
                child: HeroPill(
                  label: period.label,
                  trailingIcon: Icons.keyboard_arrow_down_rounded,
                  onTap: onPickPeriod,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedAmount(
              value: overview.collected,
              format: formatTzs,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          if (overview.onCredit > 0)
            Text(
              tr('+ {amount} sold on credit', {'amount': formatTzs(overview.onCredit)}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          if (overview.refunds > 0)
            Text(
              trn(overview.returnCount, 'After {amount} refunded ({n} return)',
                  'After {amount} refunded ({n} returns)',
                  {'amount': formatTzs(overview.refunds)}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.85),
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
                    value: '${overview.orders}',
                    label: overview.orders == 1 ? tr('order') : tr('orders'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: HeroStatTile(
                    icon: Icons.inventory_2_outlined,
                    value: '${overview.items}',
                    label: overview.items == 1 ? tr('item') : tr('items'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: HeroStatTile(
                    icon: Icons.trending_up_rounded,
                    value: average == null
                        ? '—'
                        : formatAmount(average.roundToDouble()),
                    label: tr('avg. bill'),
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

// ── Payment filters ──

class _PaymentFilters extends StatelessWidget {
  final List<PaymentSplit> payments;
  final String? selected;
  final ValueChanged<String?> onChanged;

  const _PaymentFilters({
    required this.payments,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    // Two per row, so every method is visible without sideways scrolling.
    final rows = <Widget>[];
    for (var i = 0; i < payments.length; i += 2) {
      Widget chip(PaymentSplit p) => Expanded(
            child: _PaymentChip(
              split: p,
              selected: selected == p.method,
              onTap: () => onChanged(selected == p.method ? null : p.method),
            ),
          );
      rows.add(Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              chip(payments[i]),
              const SizedBox(width: 8),
              if (i + 1 < payments.length)
                chip(payments[i + 1])
              else
                const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
      child: Column(children: rows),
    );
  }
}

class _PaymentChip extends StatelessWidget {
  final PaymentSplit split;
  final bool selected;
  final VoidCallback onTap;

  const _PaymentChip({
    required this.split,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = PaymentStyle.of(context, split.method);
    return Semantics(
      button: true,
      selected: selected,
      hint: trn(split.count, '{n} sale', '{n} sales'),
      child: Material(
        color: selected ? style.background : colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
          side: BorderSide(
            color: selected ? style.color : colors.border,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
            child: Row(
              children: [
                IconChip(
                  icon: style.icon,
                  color: style.color,
                  background: selected ? colors.card : style.background,
                  size: 32,
                  iconSize: 17,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          paymentLabel(split.method),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatTzs(split.amount),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Transactions ──

class _DayHeader extends StatelessWidget {
  final SalesDay day;
  final DateTime now;

  const _DayHeader({required this.day, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.page + 4, AppSpacing.md, AppSpacing.page + 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              day.label(now),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          const SizedBox(width: 8),
          Text(formatTzs(day.total), style: style),
        ],
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  final SaleTransaction sale;
  final VoidCallback onTap;

  const _SaleTile({required this.sale, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final refund = sale.isReturn;
    final paid = PaymentStyle.of(context, sale.paymentMethod);
    final style = refund
        ? PaymentStyle(
            sale.isPayLater ? tr('Off debt') : tr('Refund · {label}', {'label': paid.label}),
            Icons.assignment_return_outlined,
            colors.danger,
            colors.dangerSoft)
        : paid;
    final names = sale.items.map((i) => i.productName).join(', ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            IconChip(
                icon: style.icon,
                color: style.color,
                background: style.background),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    refund
                        ? tr('Return · {names}', {'names': names})
                        : names.isEmpty
                            ? tr('Sale')
                            : names,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      DateFormat('HH:mm').format(sale.dateTime),
                      if ((sale.customerName ?? '').isNotEmpty)
                        sale.customerName!
                      else
                        '#${sale.receiptNumber}',
                      if ((sale.servedByName ?? '').isNotEmpty)
                        sale.servedByName!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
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
                  const SizedBox(height: 3),
                  Text(
                    style.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: style.color,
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
}
