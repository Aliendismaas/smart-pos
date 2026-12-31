import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../accounts/account_store.dart';
import '../customers/presentation/customers_cubit.dart';
import '../end_of_day/data/day_book.dart';
import '../end_of_day/presentation/end_of_day_summary.dart';
import '../expenses/presentation/bloc/expense_bloc.dart';
import '../invoices/presentation/invoice_editor_page.dart';
import '../invoices/presentation/invoices_cubit.dart';
import '../sales/domain/entities/sale_transaction.dart';
import '../shop/presentation/bloc/shop_bloc.dart';
import '../staff/staff.dart';
import '../subscription/subscription_banner.dart';
import '../workers/pages/my_attendance_page.dart';
import '../sales/presentation/sales_of.dart';

/// Home on a computer: today at a glance, next to the left menu.
class DesktopDashboard extends StatelessWidget {
  /// Fixed "now" for tests; the real clock otherwise.
  final DateTime? now;

  const DesktopDashboard({super.key, this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final today = now ?? DateTime.now();
    // Enough for the chart (up to a month), this month and last month.
    final sales = context.watchSales().between(
        DateTime(today.year, today.month - 2),
        DateTime(today.year, today.month, today.day + 1));
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    final payments = context.select((CustomersCubit c) => c.state.payments);
    final moves = AccountStore.entries();
    EndOfDaySummary dayOf(DateTime d) => EndOfDaySummary.compute(sales, d,
        debtPayments: payments, expenses: expenses, moves: moves);
    final yesterday = today.subtract(const Duration(days: 1));
    final now0 = dayOf(today);
    final before = dayOf(yesterday);
    final record = DayBookStore().load(today);
    final reports = StaffSession.instance.can(Permission.viewReports);

    return Scaffold(
      backgroundColor: colors.panel,
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 1100;
          return ListView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
            children: [
              _Header(now: today),
              const SizedBox(height: 18),
              const SubscriptionBanner(),
              const ClockInCard(),
              _InvoicePrompt(),
              _StatGrid(children: [
                _StatCard(
                  key: const ValueKey('stat-net-sales'),
                  icon: AppIcons.cash,
                  title: tr('Net sales'),
                  value: formatTzs(now0.netSales),
                  note: _versus(now0.netSales, before.netSales, before.orders),
                ),
                _StatCard(
                  key: const ValueKey('stat-bills'),
                  icon: AppIcons.receipt,
                  title: tr('Bills'),
                  value: '${now0.orders}',
                  note: _versus(now0.orders.toDouble(),
                      before.orders.toDouble(), before.orders),
                ),
                _StatCard(
                  key: const ValueKey('stat-average'),
                  icon: AppIcons.calculator,
                  title: tr('Average bill'),
                  value: now0.orders == 0
                      ? formatTzs(0)
                      : formatTzs(now0.netSales / now0.orders),
                  note: _versus(
                      now0.orders == 0 ? 0 : now0.netSales / now0.orders,
                      before.orders == 0 ? 0 : before.netSales / before.orders,
                      before.orders),
                ),
                if (reports)
                  _StatCard(
                    key: const ValueKey('stat-profit'),
                    icon: AppIcons.trend,
                    title: tr('Gross profit'),
                    value: now0.profit == null ? '—' : formatTzs(now0.profit!),
                    note: _versus(now0.profit ?? 0, before.profit ?? 0,
                        before.orders),
                    good: true,
                  ),
              ]),
              const SizedBox(height: 16),
              if (wide)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 2, child: _SalesChart(sales, today)),
                      const SizedBox(width: 16),
                      Expanded(child: _DrawerCard(now0, record)),
                      const SizedBox(width: 16),
                      Expanded(child: _MonthCard(sales, today)),
                    ],
                  ),
                )
              else ...[
                _SalesChart(sales, today),
                const SizedBox(height: 16),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _DrawerCard(now0, record)),
                      const SizedBox(width: 16),
                      Expanded(child: _MonthCard(sales, today)),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  /// "No sales yesterday", or how today compares with yesterday.
  static String _versus(double today, double yesterday, int yesterdayBills) {
    if (yesterdayBills == 0) return tr('No sales yesterday');
    if (yesterday == 0) return tr('Yesterday: {v}', {'v': formatAmount(0)});
    final change = (today - yesterday) / yesterday.abs() * 100;
    final sign = change >= 0 ? '+' : '−';
    return tr('{change} vs yesterday',
        {'change': '$sign${change.abs().toStringAsFixed(0)}%'});
  }
}

/// A white (or dark) card with the dashboard's rounding.
class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const _Panel({required this.child, this.padding = const EdgeInsets.all(20)});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: child,
    );
  }
}

class _Header extends StatelessWidget {
  final DateTime now;

  const _Header({required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final hour = now.hour;
    final hello = hour < 12
        ? tr('Good morning')
        : hour < 17
            ? tr('Good afternoon')
            : tr('Good evening');
    final can = StaffSession.instance.can;
    final shop = context.select((ShopBloc b) =>
        b.state is ShopLoaded ? (b.state as ShopLoaded).shop.name.trim() : '');
    final date = DateFormat('EEEE, MMMM d').format(now);
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              hello,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              shop.isEmpty ? date : '$date · $shop',
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ActionButton(
                icon: AppIcons.invoice,
                label: tr('New invoice'),
                onTap: () => openNewInvoice(context)),
            if (can(Permission.manageProducts))
              _ActionButton(
                  icon: AppIcons.addProduct,
                  label: tr('Add product'),
                  onTap: () => context.push('/products/add')),
            if (can(Permission.manageStock))
              _ActionButton(
                  icon: AppIcons.receive,
                  label: tr('Receive stock'),
                  onTap: () => context.push('/inventory/receive')),
            if (can(Permission.manageExpenses))
              _ActionButton(
                  icon: AppIcons.wallet,
                  label: tr('Add expense'),
                  onTap: () => context.push('/expenses/add')),
            _ActionButton(
                icon: AppIcons.add,
                label: tr('New sale'),
                primary: true,
                onTap: () => context.push('/scan')),
          ],
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final fg = primary ? Colors.white : colors.textPrimary;
    return Material(
      color: primary ? colors.accent : colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: primary ? BorderSide.none : BorderSide(color: colors.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: primary ? Colors.white : colors.accent),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Points the way to invoices until the first one is made.
class _InvoicePrompt extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final none =
        context.select((InvoicesCubit c) => c.state.invoices.isEmpty);
    if (!none) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _Panel(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
        child: Row(
          children: [
            _Chip(icon: AppIcons.invoice, color: colors.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Invoices'),
                      style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary)),
                  Text(tr('Make your first invoice'),
                      style: TextStyle(
                          fontSize: 13.5, color: colors.textSecondary)),
                ],
              ),
            ),
            IconButton.filled(
              tooltip: tr('New invoice'),
              style: IconButton.styleFrom(backgroundColor: colors.accent),
              onPressed: () => openNewInvoice(context),
              icon: const Icon(AppIcons.add, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _Chip({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, size: 19, color: color),
      );
}

/// Four cards side by side, two by two when the window is narrow.
class _StatGrid extends StatelessWidget {
  final List<Widget> children;

  const _StatGrid({required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          const gap = 16.0;
          final perRow = box.maxWidth >= 860 ? children.length : 2;
          final width = (box.maxWidth - gap * (perRow - 1)) / perRow;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final c in children) SizedBox(width: width, child: c),
            ],
          );
        },
      );
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String note;
  final bool good;

  const _StatCard({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.note,
    this.good = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: 14, color: colors.textSecondary)),
              ),
              _Chip(icon: icon, color: good ? colors.success : colors.accent),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted)),
        ],
      ),
    );
  }
}

/// Sales per day for the last 7 or 30 days, today last.
class _SalesChart extends StatefulWidget {
  final List<SaleTransaction> sales;
  final DateTime now;

  const _SalesChart(this.sales, this.now);

  @override
  State<_SalesChart> createState() => _SalesChartState();
}

class _SalesChartState extends State<_SalesChart> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final today = DateUtils.dateOnly(widget.now);
    final first = today.subtract(Duration(days: _days - 1));
    final totals = List<double>.filled(_days, 0);
    for (final s in widget.sales) {
      final d = DateUtils.dateOnly(s.dateTime);
      final i = d.difference(first).inDays;
      if (i >= 0 && i < _days) totals[i] += s.totalAmount;
    }
    final sum = totals.fold<double>(0, (a, b) => a + b);
    final top = totals.fold<double>(0, math.max);

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('Sales'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
              Text(tr('{total} total', {'total': formatTzs(sum)}),
                  style:
                      TextStyle(fontSize: 13, color: colors.textSecondary)),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: colors.stepperBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (days, label) in [
                      (7, tr('7 days')),
                      (30, tr('30 days')),
                    ])
                      Material(
                        key: ValueKey('chart-$days'),
                        color: days == _days ? colors.card : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          onTap: () => setState(() => _days = days),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            child: Text(label,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: days == _days
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: days == _days
                                      ? colors.textPrimary
                                      : colors.textMuted,
                                )),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 210,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < _days; i++)
                  Expanded(
                    child: _Bar(
                      value: totals[i],
                      share: top == 0 ? 0 : totals[i] / top,
                      day: first.add(Duration(days: i)),
                      today: i == _days - 1,
                      labels: _days <= 7,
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

class _Bar extends StatelessWidget {
  final double value;
  final double share;
  final DateTime day;
  final bool today;

  /// Amount above and day name under each bar (7 days only).
  final bool labels;

  const _Bar({
    required this.value,
    required this.share,
    required this.day,
    required this.today,
    required this.labels,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final small = TextStyle(fontSize: 11.5, color: colors.textMuted);
    return Tooltip(
      message: '${DateFormat('EEE, d MMM').format(day)}\n${formatTzs(value)}',
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: labels ? 10 : 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (labels)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(formatAmount(value),
                    style: small.copyWith(
                        color: today ? colors.textPrimary : null,
                        fontWeight: today ? FontWeight.w600 : null)),
              ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, box) => Container(
                height: math.max(4, 150 * share),
                decoration: BoxDecoration(
                  color: today
                      ? colors.accent
                      : colors.accent.withValues(alpha: 0.35),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ),
            ),
            if (labels) ...[
              const SizedBox(height: 6),
              Text(today ? tr('Today') : DateFormat('EEE').format(day),
                  style: small.copyWith(
                      color: today ? colors.textPrimary : null,
                      fontWeight: today ? FontWeight.w600 : null)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Cash that should be in the drawer now, and the button to close the day.
class _DrawerCard extends StatelessWidget {
  final EndOfDaySummary day;
  final DayRecord record;

  const _DrawerCard(this.day, this.record);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final out = record.cashOut + day.movedOut + day.drawerExpenses;
    Widget line(String label, double v) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 13.5, color: colors.textSecondary))),
              Text(formatTzs(v),
                  style: TextStyle(fontSize: 13.5, color: colors.textPrimary)),
            ],
          ),
        );
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('Cash in drawer'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
              Icon(AppIcons.cash, size: 18, color: colors.success),
            ],
          ),
          const SizedBox(height: 12),
          Text(formatTzs(day.expectedCash(record)),
              style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary)),
          Text(tr('Should be there now'),
              style: TextStyle(fontSize: 12.5, color: colors.textMuted)),
          const SizedBox(height: 10),
          line(tr('Opening'), record.openingFloat),
          line(tr('Cash sales'), day.cashSales),
          line(tr('Cash out'), out),
          const Spacer(),
          const SizedBox(height: 14),
          if (StaffSession.instance.can(Permission.viewReports))
            OutlinedButton.icon(
              onPressed: () => context.push('/end-of-day'),
              icon: const Icon(AppIcons.dayDone, size: 17),
              label: Text(record.isClosed
                  ? tr('Day closed · open')
                  : tr('Close the day')),
            ),
        ],
      ),
    );
  }
}

/// This month so far against the same days of last month.
class _MonthCard extends StatelessWidget {
  final List<SaleTransaction> sales;
  final DateTime now;

  const _MonthCard(this.sales, this.now);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final start = DateTime(now.year, now.month);
    final lastStart = DateTime(now.year, now.month - 1);
    final lastEnd = DateTime(now.year, now.month - 1, now.day + 1);
    double total(DateTime from, DateTime to) => sales
        .where((s) => !s.dateTime.isBefore(from) && s.dateTime.isBefore(to))
        .fold(0, (sum, s) => sum + s.totalAmount);
    final thisMonth = total(start, now.add(const Duration(days: 1)));
    final lastMonth = total(lastStart, lastEnd.isAfter(start) ? start : lastEnd);
    final days = DateUtils.getDaysInMonth(now.year, now.month);
    final String compare;
    if (lastMonth == 0) {
      compare = tr('Nothing sold by this day last month');
    } else {
      final change = (thisMonth - lastMonth) / lastMonth * 100;
      compare = tr('{change} vs last month', {
        'change':
            '${change >= 0 ? '+' : '−'}${change.abs().toStringAsFixed(0)}%'
      });
    }
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('This month so far'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
              Icon(AppIcons.calendar, size: 18, color: colors.accent),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(formatTzs(thisMonth),
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          Text(compare,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted)),
          const Spacer(),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: now.day / days,
              minHeight: 6,
              color: colors.accent,
              backgroundColor: colors.stepperBg,
            ),
          ),
          const SizedBox(height: 6),
          Text(tr('Day {day} of {days}', {'day': now.day, 'days': days}),
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted)),
        ],
      ),
    );
  }
}
