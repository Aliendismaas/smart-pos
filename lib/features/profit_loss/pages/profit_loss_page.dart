import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../expenses/presentation/bloc/expense_bloc.dart';
import '../../expenses/presentation/expense_types.dart';
import '../../inventory/presentation/inventory_cubit.dart';
import '../profit_loss.dart';
import '../../../core/l10n/l10n.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/total_card.dart';
import '../../sales/presentation/sales_of.dart';

part 'profit_loss_desktop.dart';

/// Sales, cost of items, expenses and what's left for one month.
/// Route: /profit-loss (optionally ?month=yyyy-MM).
class ProfitLossPage extends StatefulWidget implements DesktopLayout {
  final DateTime? month;

  /// Fixed clock for tests.
  final DateTime? now;

  const ProfitLossPage({super.key, this.month, this.now});

  @override
  State<ProfitLossPage> createState() => _ProfitLossPageState();
}

/// "TZS 1,500", or "−TZS 1,500" for a loss.
String signedTzs(double value) =>
    value < -0.5 ? '−${formatTzs(-value)}' : formatTzs(value);

class _ProfitLossPageState extends State<ProfitLossPage> {
  late DateTime _month = monthOf(widget.month ?? widget.now ?? DateTime.now());

  Future<void> _pickMonth() async {
    final picked = await showMonthPicker(context,
        selected: _month, now: widget.now, title: tr('Profit & loss for'));
    if (picked != null && mounted) setState(() => _month = picked);
  }

  void _set(VoidCallback change) => setState(change);


  /// The statement: sales down to what is left.
  List<Widget> _lines(BuildContext context, PosColors colors, ProfitLoss pl,
      String monthKey) {
    final loss = pl.netProfit < -0.5;
    return [
                        _Line(
                          icon: Icons.shopping_bag_outlined,
                          label: tr('Sales'),
                          // Before returns, which get their own line.
                          value: formatTzs(pl.sales + pl.returns),
                        ),
                        if (pl.returns > 0)
                          _Line(
                            icon: Icons.assignment_return_outlined,
                            iconColor: colors.danger,
                            iconBackground: colors.dangerSoft,
                            label: tr('Returns'),
                            value: '−${formatTzs(pl.returns)}',
                          ),
                        _Line(
                          icon: Icons.inventory_2_outlined,
                          iconColor: colors.warning,
                          iconBackground: colors.warningSoft,
                          label: tr('Cost of items sold'),
                          value: '−${formatTzs(pl.costOfItems)}',
                        ),
                        _Total(
                          label: tr('Gross profit'),
                          value: signedTzs(pl.grossProfit),
                          color: colors.textPrimary,
                          background: colors.stepperBg,
                        ),
                        _Line(
                          icon: Icons.account_balance_wallet_outlined,
                          iconColor: colors.coral,
                          iconBackground: colors.coralSoft,
                          label: tr('Expenses'),
                          value: '−${formatTzs(pl.expenses)}',
                          tooltip: tr('See expenses'),
                          onTap: () =>
                              context.push('/expenses?month=$monthKey'),
                        ),
                        if (pl.writeOffs > 0)
                          _Line(
                            icon: Icons.report_gmailerrorred_rounded,
                            iconColor: colors.danger,
                            iconBackground: colors.dangerSoft,
                            label: tr('Stock written off'),
                            value: '−${formatTzs(pl.writeOffs)}',
                            tooltip: tr('See stock history'),
                            onTap: () => context.push('/inventory/history'),
                          ),
                        _Total(
                          label: loss ? tr('Net loss') : tr('Net profit'),
                          value: signedTzs(pl.netProfit),
                          color: loss ? colors.danger : colors.success,
                          background:
                              loss ? colors.dangerSoft : colors.successSoft,
                          large: true,
                        ),
    ];
  }

  /// Why the numbers may not be the whole story.
  List<Widget> _notes(PosColors colors, ProfitLoss pl) => [
      if (pl.unitsWithoutCost > 0) ...[
                    const SizedBox(height: AppSpacing.md),
                    _Note(
                      icon: Icons.warning_amber_rounded,
                      color: colors.warning,
                      background: colors.warningSoft,
                      title: tr('Sold items without a cost price: '
                          '{unitsWithoutCost}', {'unitsWithoutCost': pl.unitsWithoutCost}),
                      message:
                          tr('They sold for {amount}, '
                          "but their cost isn't counted, so profit looks "
                          'higher than it is. Add cost prices in Products.', {'amount': formatTzs(pl.salesWithoutCost)}),
                    ),
                  ],
      if (pl.onCredit > 0.5) ...[
                    const SizedBox(height: AppSpacing.md),
                    _Note(
                      icon: Icons.schedule_rounded,
                      color: colors.accent,
                      background: colors.accentSoft,
                      title: tr('{amount} sold on credit', {'amount': formatTzs(pl.onCredit)}),
                      message: tr('Pay later sales are counted when made, even '
                          'if the customer has not paid yet.'),
                    ),
                  ],
      ];

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopProfitLoss(this);
    final colors = PosColors.of(context);
    final sales = context.watchSales();
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    final moves = context.select((InventoryCubit c) => c.state.moves);
    final pl = ProfitLoss.compute(
        sales: sales.month(_month),
        expenses: expenses,
        month: _month,
        stockMoves: moves);
    final monthLabel = DateFormat('MMMM y').format(_month);
    final monthKey = DateFormat('yyyy-MM').format(_month);
    final loss = pl.netProfit < -0.5;
    final margin = pl.margin;

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 12),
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
                      tr('Profit & Loss'),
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
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  HeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                loss ? tr('Net loss') : tr('Net profit'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Semantics(
                                button: true,
                                label: tr('Month: {monthLabel}', {'monthLabel': monthLabel}),
                                excludeSemantics: true,
                                child: HeroPill(
                                  label: monthLabel,
                                  trailingIcon:
                                      Icons.keyboard_arrow_down_rounded,
                                  onTap: _pickMonth,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: AnimatedAmount(
                            value: pl.netProfit,
                            format: signedTzs,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 2,
                                child: HeroStatTile(
                                  icon: Icons.shopping_bag_outlined,
                                  value: formatTzs(pl.sales),
                                  label: tr('sales'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: HeroStatTile(
                                  icon: Icons.receipt_long_outlined,
                                  value: '${pl.bills}',
                                  label: pl.bills == 1 ? tr('bill') : tr('bills'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: HeroStatTile(
                                  icon: Icons.percent_rounded,
                                  value: margin == null
                                      ? '—'
                                      : '${(margin * 100).round()}%',
                                  label: tr('margin'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SectionCard(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                    child: Column(
                      children: [
                        ..._lines(context, colors, pl, monthKey),
                      ],
                    ),
                  ),
                  ..._notes(colors, pl),
                  if (pl.byType.isNotEmpty) ...[
                    SectionTitle(tr('Where the money went')),
                    MenuGroup(children: [
                      for (final t in pl.byType.take(6))
                        MenuTile(
                          icon: ExpenseTypes.iconFor(t.type),
                          title: trData(t.type),
                          subtitle: pl.expenses > 0
                              ? tr('{expenses}% '
                                  'of expenses', {'expenses': (t.amount / pl.expenses * 100).round()})
                              : null,
                          value: formatTzs(t.amount),
                          iconColor: colors.coral,
                          iconBackground: colors.coralSoft,
                          showChevron: false,
                        ),
                    ]),
                  ],
                  if (pl.bills == 0 && pl.expenseCount == 0) ...[
                    const SizedBox(height: AppSpacing.md),
                    SectionCard(
                      child: EmptyState(
                        icon: Icons.insights_rounded,
                        title: tr('Nothing in {monthLabel}', {'monthLabel': monthLabel}),
                        message: tr('Sales and expenses for this month will '
                            'show here.'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final Color? iconBackground;
  final String label;
  final String value;
  final String? tooltip;
  final VoidCallback? onTap;

  const _Line({
    required this.icon,
    required this.label,
    required this.value,
    this.iconColor,
    this.iconBackground,
    this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Row(
        children: [
          IconChip(
            icon: icon,
            color: iconColor,
            background: iconBackground,
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15.5, color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: colors.textMuted),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return Tooltip(
      message: tooltip ?? label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        child: row,
      ),
    );
  }
}

class _Total extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final Color background;
  final bool large;

  const _Total({
    required this.label,
    required this.value,
    required this.color,
    required this.background,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: large ? 16 : 13),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: large ? 17 : 15.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: large ? 21 : 16,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color background;
  final String title;
  final String message;

  const _Note({
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: colors.textSecondary,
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
