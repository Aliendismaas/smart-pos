import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/go_back.dart';
import '../../../../core/widgets/ui/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/ui/motion.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../expenses/presentation/bloc/expense_bloc.dart';
import '../../../inventory/presentation/inventory_cubit.dart';
import '../bloc/sales_bloc.dart';
import '../dashboard_summary.dart';
import '../widgets/daily_sales_chart.dart';
import '../widgets/top_products_list.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/widgets/ui/sheets.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/total_card.dart';

part 'dashboard_desktop.dart';

final NumberFormat _money = NumberFormat('#,##0');

/// "TZS 1,250" or "−TZS 1,250" for losses.
String _tzs(double v) =>
    v < 0 ? tr('−TZS {amount}', {'amount': _money.format(-v)}) : 'TZS ${_money.format(v)}';

const Color _profitGreen = Color(0xFF059669);
const Color _expenseRed = Color(0xFFE11D48);
const Color _salesBlue = Color(0xFF0284C7);
const Color _unitsAmber = Color(0xFFD97706);

/// How far back the month switcher goes.
const int _yearsOfHistory = 3;

class DashboardPage extends StatefulWidget implements DesktopLayout {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  @override
  void initState() {
    super.initState();
    context.read<SalesBloc>().add(LoadDashboardEvent());
    context.read<ExpenseBloc>().add(LoadExpensesEvent());
  }

  DateTime get _thisMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  DateTime get _firstMonth => DateTime(_thisMonth.year - _yearsOfHistory, 1);

  void _setMonth(DateTime month) {
    final m = DateTime(month.year, month.month);
    if (m.isBefore(_firstMonth) || m.isAfter(_thisMonth)) return;
    context.read<SalesBloc>().add(ChangeMonthEvent(m));
  }

  Future<void> _refresh() async {
    final sales = context.read<SalesBloc>();
    sales.add(LoadDashboardEvent());
    context.read<ExpenseBloc>().add(LoadExpensesEvent());
    await sales.stream.firstWhere((s) => !s.isLoading);
  }

  Future<void> _pickMonth(DateTime selected) async {
    if (DesktopScope.of(context)) {
      final colors = PosColors.of(context);
      final picked = await showDialog<DateTime>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (_) => Dialog(
          backgroundColor: colors.panel,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: AppSheets.windowWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: _MonthPickerSheet(
                selected: selected,
                first: _firstMonth,
                last: _thisMonth,
              ),
            ),
          ),
        ),
      );
      if (picked != null && mounted) _setMonth(picked);
      return;
    }
    final picked = await showModalBottomSheet<DateTime>(
    sheetAnimationStyle: Motion.sheet,
      context: context,
      showDragHandle: true,
      backgroundColor: PosColors.of(context).panel,
      builder: (_) => _MonthPickerSheet(
        selected: selected,
        first: _firstMonth,
        last: _thisMonth,
      ),
    );
    if (picked != null && mounted) _setMonth(picked);
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopReports(this);
    final colors = PosColors.of(context);

    return Scaffold(
      backgroundColor: colors.panel,
      appBar: AppBar(
        title: Text(
          tr('Dashboard'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
        ),
        centerTitle: true,
        backgroundColor: colors.panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(AppIcons.back,
              size: 26, color: colors.textPrimary),
          tooltip: tr('Back'),
          onPressed: () => context.goBack('/home'),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.receipt_long_rounded, color: colors.textPrimary),
            tooltip: tr('Receipt history'),
            onPressed: () => context.push('/receipt-history'),
          ),
        ],
      ),
      body: BlocBuilder<SalesBloc, SalesState>(
        builder: (context, salesState) {
          // Only block the screen on the very first load; refreshes keep
          // the current numbers visible.
          if (salesState.isLoading && salesState.queries.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          return BlocBuilder<ExpenseBloc, ExpenseState>(
            builder: (context, expenseState) {
              final summary = DashboardSummary.compute(
                sales: salesState.dashboardSales(),
                expenses: expenseState.allExpenses,
                month: salesState.selectedMonth,
                // Write-offs count against profit, as on Profit & loss.
                stockMoves:
                    context.select((InventoryCubit c) => c.state.moves),
              );
              final monthName = DateFormat('MMMM').format(summary.month);

              return RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  children: [
                    _MonthSwitcher(
                      colors: colors,
                      month: summary.month,
                      canGoBack: summary.month.isAfter(_firstMonth),
                      canGoForward: summary.month.isBefore(_thisMonth),
                      onPrevious: () => _setMonth(DateTime(
                          summary.month.year, summary.month.month - 1)),
                      onNext: () => _setMonth(DateTime(
                          summary.month.year, summary.month.month + 1)),
                      onPick: () => _pickMonth(summary.month),
                    ),
                    const SizedBox(height: 12),
                    _SalesHeroCard(summary: summary),
                    if (summary.isCurrentMonth) ...[
                      const SizedBox(height: 12),
                      _TodayCard(colors: colors, summary: summary),
                    ],
                    const SizedBox(height: 24),
                    _SectionTitle(tr('How customers paid'), colors: colors),
                    const SizedBox(height: 10),
                    _PaymentBreakdownCard(colors: colors, summary: summary),
                    const SizedBox(height: 24),
                    _SectionTitle(tr('{monthName} at a glance', {'monthName': monthName}), colors: colors),
                    const SizedBox(height: 10),
                    _StatGrid(colors: colors, summary: summary),
                    const SizedBox(height: 24),
                    _SectionTitle(tr('Daily sales'), colors: colors),
                    const SizedBox(height: 10),
                    _ChartCard(colors: colors, summary: summary),
                    const SizedBox(height: 24),
                    _SectionTitle(tr('Top products · {monthName}', {'monthName': monthName}), colors: colors),
                    const SizedBox(height: 10),
                    _Card(
                      colors: colors,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: TopProductsList(
                        products: summary.topProducts,
                        colors: colors,
                        emptyMessage: tr('No products sold in '
                            '{date}', {'date': DateFormat('MMMM yyyy').format(summary.month)}),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ── Building blocks ─────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  final PosColors colors;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _Card({
    required this.colors,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
        boxShadow: colors.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                  blurRadius: 16,
                  spreadRadius: -6,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: child,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final PosColors colors;
  const _SectionTitle(this.text, {required this.colors});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: colors.textPrimary,
        ),
      ),
    );
  }
}

/// A money figure that shrinks to fit rather than wrapping or overflowing.
class _Amount extends StatelessWidget {
  final String text;
  final TextStyle style;

  const _Amount(this.text, {required this.style});

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(text, maxLines: 1, style: style),
    );
  }
}

// ── Month switcher ──────────────────────────────────────────────────────────

class _MonthSwitcher extends StatelessWidget {
  final PosColors colors;
  final DateTime month;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onPick;

  const _MonthSwitcher({
    required this.colors,
    required this.month,
    required this.canGoBack,
    required this.canGoForward,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isThisMonth = month.year == now.year && month.month == now.month;

    return _Card(
      colors: colors,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: [
          IconButton(
            onPressed: canGoBack ? onPrevious : null,
            icon: const Icon(Icons.chevron_left_rounded),
            color: colors.textPrimary,
            tooltip: tr('Previous month'),
          ),
          Expanded(
            child: InkWell(
              onTap: onPick,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            DateFormat('MMMM yyyy').format(month),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15.5,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.expand_more_rounded,
                            size: 20, color: colors.textSecondary),
                      ],
                    ),
                    Text(
                      isThisMonth ? tr('This month') : tr('Tap to choose a month'),
                      style: TextStyle(
                          fontSize: 11.5, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: canGoForward ? onNext : null,
            icon: const Icon(Icons.chevron_right_rounded),
            color: colors.textPrimary,
            tooltip: tr('Next month'),
          ),
        ],
      ),
    );
  }
}

class _MonthPickerSheet extends StatefulWidget {
  final DateTime selected;
  final DateTime first;
  final DateTime last;

  const _MonthPickerSheet({
    required this.selected,
    required this.first,
    required this.last,
  });

  @override
  State<_MonthPickerSheet> createState() => _MonthPickerSheetState();
}

class _MonthPickerSheetState extends State<_MonthPickerSheet> {
  late int _year = widget.selected.year;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final months = DateFormat.MMM();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: _year > widget.first.year
                      ? () => setState(() => _year--)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                  tooltip: tr('Previous year'),
                ),
                Expanded(
                  child: Text(
                    '$_year',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _year < widget.last.year
                      ? () => setState(() => _year++)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                  tooltip: tr('Next year'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.7,
              children: [
                for (var m = 1; m <= 12; m++)
                  Builder(builder: (context) {
                    final date = DateTime(_year, m);
                    final enabled = !date.isBefore(widget.first) &&
                        !date.isAfter(widget.last);
                    final selected = _year == widget.selected.year &&
                        m == widget.selected.month;
                    return Material(
                      color: selected ? colors.accent : colors.card,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                            color: selected ? colors.accent : colors.border),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap:
                            enabled ? () => Navigator.pop(context, date) : null,
                        child: Center(
                          child: Text(
                            months.format(date),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              color: selected
                                  ? Colors.white
                                  : colors.textPrimary
                                      .withValues(alpha: enabled ? 1 : 0.3),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Headline numbers ────────────────────────────────────────────────────────

class _SalesHeroCard extends StatelessWidget {
  final DashboardSummary summary;
  const _SalesHeroCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final change = summary.changeVsPreviousPercent;
    final previousName = DateFormat('MMM')
        .format(DateTime(summary.month.year, summary.month.month - 1));

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryColor.withValues(alpha: 0.22),
            blurRadius: 24,
            spreadRadius: -10,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.trending_up_rounded,
                    color: Colors.white, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  summary.isCurrentMonth
                      ? tr('Sales this month')
                      : tr('Sales in {date}', {'date': DateFormat('MMMM').format(summary.month)}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _Amount(
            _tzs(summary.sales),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HeroChip(
                icon: Icons.receipt_rounded,
                text: trn(summary.saleCount, '{amount} sale', '{amount} sales',
                    {'amount': _money.format(summary.saleCount)}),
              ),
              if (change != null)
                _HeroChip(
                  icon: change >= 0
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  text: tr('{change} vs {previousName}', {'change': _percent(change.abs()), 'previousName': previousName}),
                  emphasised: true,
                  positive: change >= 0,
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _percent(double v) =>
      v >= 1000 ? '>999%' : '${v.toStringAsFixed(v < 10 ? 1 : 0)}%';
}

class _HeroChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool emphasised;
  final bool positive;

  const _HeroChip({
    required this.icon,
    required this.text,
    this.emphasised = false,
    this.positive = true,
  });

  @override
  Widget build(BuildContext context) {
    final fg = !emphasised
        ? Colors.white
        : positive
            ? const Color(0xFF065F46)
            : const Color(0xFF9F1239);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: emphasised
            ? (positive ? const Color(0xFFD1FAE5) : const Color(0xFFFFE4E6))
            : Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  final PosColors colors;
  final DashboardSummary summary;
  const _TodayCard({required this.colors, required this.summary});

  @override
  Widget build(BuildContext context) {
    final net = summary.todayNet;
    return _Card(
      colors: colors,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.today_rounded, size: 18, color: colors.accent),
              const SizedBox(width: 8),
              Text(
                tr('Today'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  DateFormat('EEE, d MMM').format(DateTime.now()),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _TodayRow(
            colors: colors,
            label: tr('Sales'),
            note: trn(summary.todaySaleCount, '{n} '
                'receipt', '{n} '
                'receipts'),
            value: _tzs(summary.todaySales),
            color: colors.textPrimary,
          ),
          Divider(height: 1, color: colors.border),
          _TodayRow(
            colors: colors,
            label: tr('Expenses'),
            value: _tzs(summary.todayExpenses),
            color: colors.textPrimary,
          ),
          Divider(height: 1, color: colors.border),
          _TodayRow(
            colors: colors,
            label: tr('Net'),
            value: _tzs(net),
            color: net < 0 ? _expenseRed : _profitGreen,
            bold: true,
          ),
        ],
      ),
    );
  }
}

class _TodayRow extends StatelessWidget {
  final PosColors colors;
  final String label;
  final String? note;
  final String value;
  final Color color;
  final bool bold;

  const _TodayRow({
    required this.colors,
    required this.label,
    required this.value,
    required this.color,
    this.note,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: bold ? colors.textPrimary : colors.textSecondary,
            ),
          ),
          if (note != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: colors.stepperBg,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                note!,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
          const SizedBox(width: 16),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: bold ? 17 : 15,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Payment methods ─────────────────────────────────────────────────────────

const Color _cashGreen = Color(0xFF059669);
const Color _mobileBlue = Color(0xFF0284C7);
const Color _otherAmber = Color(0xFFD97706);

/// Cash vs mobile money for the month, or for today when looking at the
/// current month (handy for counting the drawer at closing time).
class _PaymentBreakdownCard extends StatefulWidget {
  final PosColors colors;
  final DashboardSummary summary;
  const _PaymentBreakdownCard({required this.colors, required this.summary});

  @override
  State<_PaymentBreakdownCard> createState() => _PaymentBreakdownCardState();
}

class _PaymentBreakdownCardState extends State<_PaymentBreakdownCard> {
  bool _today = false;

  static (IconData, Color) _style(String method) => switch (method) {
        PaymentSplit.cash => (Icons.payments_rounded, _cashGreen),
        PaymentSplit.mobileMoney => (Icons.phone_android_rounded, _mobileBlue),
        _ => (Icons.credit_card_rounded, _otherAmber),
      };

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final summary = widget.summary;
    final showToday = _today && summary.isCurrentMonth;
    final splits = showToday ? summary.todayPayments : summary.monthPayments;
    final total = splits.fold<double>(0, (sum, p) => sum + p.amount);

    return _Card(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (summary.isCurrentMonth) ...[
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.stepperBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  for (final today in [false, true])
                    Expanded(
                      child: _SegmentButton(
                        colors: colors,
                        label: today ? tr('Today') : tr('This month'),
                        selected: showToday == today,
                        onTap: () => setState(() => _today = today),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          // Share of the total per method.
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 12,
              child: total <= 0
                  ? ColoredBox(color: colors.stepperBg)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final p in splits)
                          if (p.amount > 0)
                            Expanded(
                              flex: (p.amount / total * 1000)
                                  .round()
                                  .clamp(1, 1000),
                              child: ColoredBox(color: _style(p.method).$2),
                            ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < splits.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.border),
            _PaymentRow(
              colors: colors,
              split: splits[i],
              share: total > 0 ? splits[i].amount / total * 100 : 0,
              icon: _style(splits[i].method).$1,
              color: _style(splits[i].method).$2,
            ),
          ],
          if (total <= 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                showToday ? tr('No sales yet today') : tr('No sales in this month'),
                style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final PosColors colors;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.colors,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.card : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? colors.border : Colors.transparent),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: selected ? colors.textPrimary : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

String _share(double percent) {
  if (percent <= 0) return '0%';
  if (percent < 0.1) return '<0.1%';
  if (percent > 99.9 && percent < 100) return '>99.9%';
  return '${percent.toStringAsFixed(percent < 10 ? 1 : 0)}%';
}

class _PaymentRow extends StatelessWidget {
  final PosColors colors;
  final PaymentSplit split;
  final double share;
  final IconData icon;
  final Color color;

  const _PaymentRow({
    required this.colors,
    required this.split,
    required this.share,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: colors.isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  paymentLabel(split.method),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  trn(split.count, '{n} sale', '{n} sales'),
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _tzs(split.amount),
                    maxLines: 1,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _share(share),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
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

// ── Month stats ─────────────────────────────────────────────────────────────

class _StatGrid extends StatelessWidget {
  final PosColors colors;
  final DashboardSummary summary;
  const _StatGrid({required this.colors, required this.summary});

  @override
  Widget build(BuildContext context) {
    final margin = summary.marginPercent;
    final net = summary.net;

    final tiles = [
      _StatTile(
        colors: colors,
        icon: Icons.account_balance_wallet_rounded,
        color: _expenseRed,
        label: tr('Expenses'),
        value: _tzs(summary.expenses),
        note: trn(summary.expenseCount, '{n} '
            'record', '{n} '
            'records'),
      ),
      _StatTile(
        colors: colors,
        icon: Icons.savings_rounded,
        color: _profitGreen,
        label: tr('Net profit'),
        value: _tzs(net),
        valueColor: net < 0 ? _expenseRed : null,
        note: margin == null
            ? tr('No sales yet')
            : tr('Margin {margin}%', {'margin': margin.toStringAsFixed(0)}),
      ),
      _StatTile(
        colors: colors,
        icon: Icons.shopping_bag_rounded,
        color: _salesBlue,
        label: tr('Average sale'),
        value: _tzs(summary.averageSale),
        note: tr('per receipt'),
      ),
      _StatTile(
        colors: colors,
        icon: Icons.inventory_2_rounded,
        color: _unitsAmber,
        label: tr('Items sold'),
        value: _money.format(summary.unitsSold),
        note: tr('units this month'),
      ),
    ];

    // Rows of two equal-height tiles. Heights follow the content, so larger
    // phone text sizes grow the tiles instead of overflowing them.
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: 12),
                Expanded(child: tiles[i + 1]),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final PosColors colors;
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final Color? valueColor;
  final String note;

  const _StatTile({
    required this.colors,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.note,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return _Card(
      colors: colors,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: colors.isDark ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 17, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          const SizedBox(height: 12),
          _Amount(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: valueColor ?? colors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

// ── Chart ───────────────────────────────────────────────────────────────────

class _ChartCard extends StatelessWidget {
  final PosColors colors;
  final DashboardSummary summary;
  const _ChartCard({required this.colors, required this.summary});

  @override
  Widget build(BuildContext context) {
    final best = summary.bestDay;
    final activeDays = summary.dailySales.length;

    return _Card(
      colors: colors,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _ChartFact(
                    colors: colors,
                    label: tr('Best day'),
                    value: best == null ? '—' : _tzs(best.value),
                    note: best == null
                        ? tr('No sales yet')
                        : DateFormat('EEE d MMM').format(DateTime(
                            summary.month.year, summary.month.month, best.key)),
                  ),
                ),
                VerticalDivider(width: 24, color: colors.border),
                Expanded(
                  child: _ChartFact(
                    colors: colors,
                    label: tr('Daily average'),
                    value: activeDays == 0
                        ? '—'
                        : _tzs(summary.sales / activeDays),
                    note:
                        trn(activeDays, '{n} trading day', '{n} trading days'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (summary.dailySales.isEmpty)
            SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  tr('No sales in '
                  '{date}', {'date': DateFormat('MMMM yyyy').format(summary.month)}),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            DailySalesChart(
              dailySales: summary.dailySales,
              month: summary.month,
              colors: colors,
            ),
        ],
      ),
    );
  }
}

class _ChartFact extends StatelessWidget {
  final PosColors colors;
  final String label;
  final String value;
  final String note;

  const _ChartFact({
    required this.colors,
    required this.label,
    required this.value,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(fontSize: 12, color: colors.textSecondary)),
        const SizedBox(height: 4),
        _Amount(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
        ),
      ],
    );
  }
}
