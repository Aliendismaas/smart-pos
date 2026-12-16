import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../customers/presentation/customers_cubit.dart';
import '../../../expenses/presentation/bloc/expense_bloc.dart';
import '../../../sales/presentation/bloc/sales_bloc.dart';
import '../../../sales/presentation/dashboard_summary.dart';
import '../../../sales/presentation/widgets/payment_style.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../data/day_book.dart';
import '../end_of_day_summary.dart';

/// Closing the day: what was sold and how it was paid, what should be in
/// the cash drawer, counting it, and closing.
class EndOfDayPage extends StatefulWidget {
  /// Day to open; today when null.
  final DateTime? day;

  /// Fixed clock for tests.
  final DateTime? now;
  final DayBookStore? store;

  const EndOfDayPage({super.key, this.day, this.now, this.store});

  @override
  State<EndOfDayPage> createState() => _EndOfDayPageState();
}

class _EndOfDayPageState extends State<EndOfDayPage> {
  late final DayBookStore _store = widget.store ?? DayBookStore();
  late DayRecord _record;
  final _noteControllers = {
    for (final d in tzsDenominations) d: TextEditingController(),
  };
  final _totalController = TextEditingController();

  DateTime get _now => widget.now ?? DateTime.now();

  bool get _isToday {
    final n = _now;
    return _record.day == DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    _load(widget.day ?? _now);
    context.read<SalesBloc>().add(LoadDashboardEvent());
  }

  @override
  void dispose() {
    for (final c in _noteControllers.values) {
      c.dispose();
    }
    _totalController.dispose();
    super.dispose();
  }

  void _load(DateTime day) {
    _record = _store.load(day);
    for (final d in tzsDenominations) {
      final n = _record.noteCounts[d] ?? 0;
      _noteControllers[d]!.text = n > 0 ? '$n' : '';
    }
    final entered = _record.enteredTotal;
    _totalController.text = entered == null ? '' : formatAmount(entered);
  }

  void _update(DayRecord record) {
    setState(() => _record = record);
    _store.save(record);
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  // ── Actions ──

  Future<void> _pickDay() async {
    final now = _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _record.day,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: 'Show day',
    );
    if (picked != null && mounted) setState(() => _load(picked));
  }

  Future<void> _editFloat() async {
    final value = await showAppSheet<double>(
      context: context,
      title: 'Opening float',
      subtitle: 'Cash in the drawer when the day started',
      builder: (_) => _AmountBody(
        initial: _record.openingFloat,
        actionLabel: 'Save float',
        allowZero: true,
      ),
    );
    if (value != null) _update(_record.copyWith(openingFloat: value));
  }

  Future<void> _addMove(bool isIn) async {
    final move = await showAppSheet<CashMove>(
      context: context,
      title: isIn ? 'Cash in' : 'Cash out',
      subtitle: isIn
          ? 'Money put into the drawer (not a sale)'
          : 'Money taken from the drawer',
      builder: (_) => _CashMoveBody(isIn: isIn, now: widget.now),
    );
    if (move == null) return;
    _update(_record.copyWith(moves: [..._record.moves, move]));
    _snack(isIn
        ? 'Added ${formatTzs(move.amount)} to the drawer'
        : 'Took ${formatTzs(move.amount)} from the drawer');
  }

  void _removeMove(CashMove move) => _update(_record.copyWith(
      moves: _record.moves.where((m) => m.id != move.id).toList()));

  void _setNoteCount(int denomination, int count) {
    final counts = {..._record.noteCounts, denomination: count < 0 ? 0 : count};
    _update(_record.copyWith(noteCounts: counts));
  }

  Future<void> _closeDay(EndOfDaySummary summary) async {
    final expected = summary.expectedCash(_record);
    final note = await showAppSheet<String>(
      context: context,
      title: 'Close the day?',
      subtitle: DateFormat('EEEE, d MMM y').format(_record.day),
      builder: (_) => _CloseBody(
        netSales: summary.netSales,
        expected: expected,
        counted: _record.counted,
      ),
    );
    if (note == null) return;
    _update(_record.copyWith(
      close: DayClose(
        closedAt: _now,
        expected: expected,
        counted: _record.counted,
        note: note,
      ),
    ));
    _snack('Day closed');
  }

  void _reopen() {
    _update(_record.copyWith(reopen: true));
    _snack('Day reopened');
  }

  Future<void> _share(EndOfDaySummary summary) async {
    final shop = context.read<ShopBloc>().state;
    final text = endOfDayReport(
      record: _record,
      summary: summary,
      shopName: shop is ShopLoaded ? shop.shop.name : '',
    );
    await Share.share(text,
        subject: 'End of day ${DayBookStore.keyFor(_record.day)}');
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final debtPayments =
        context.select((CustomersCubit c) => c.state.payments);
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    return BlocBuilder<SalesBloc, SalesState>(
      builder: (context, state) {
        final summary = EndOfDaySummary.compute(state.allSales, _record.day,
            debtPayments: debtPayments, expenses: expenses);
        final expected = summary.expectedCash(_record);
        final closed = _record.isClosed;

        return Scaffold(
          backgroundColor: colors.panel,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _Header(day: _record.day, onPickDay: _pickDay),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                    children: [
                      _SummaryHero(
                        summary: summary,
                        isToday: _isToday,
                        closed: closed,
                      ),
                      if (closed) ...[
                        const SizedBox(height: AppSpacing.md),
                        _ClosedCard(close: _record.close!, onReopen: _reopen),
                      ],
                      const SectionTitle('Sales by payment'),
                      MenuGroup(children: [
                        for (final p in summary.payments) _PaymentRow(split: p),
                      ]),
                      if (summary.debtPaidTotal > 0) ...[
                        const SizedBox(height: AppSpacing.md),
                        MenuGroup(children: [
                          MenuTile(
                            icon: Icons.check_circle_outline_rounded,
                            title: 'Credit paid back',
                            subtitle: summary.debtPaidCash > 0
                                ? '${formatTzs(summary.debtPaidCash)} in cash'
                                : 'None in cash',
                            value: formatTzs(summary.debtPaidTotal),
                            iconColor: colors.success,
                            iconBackground: colors.successSoft,
                            showChevron: false,
                          ),
                        ]),
                      ],
                      const SectionTitle('Cash drawer'),
                      _DrawerCard(
                        record: _record,
                        cashSales: summary.cashSales,
                        debtPaidCash: summary.debtPaidCash,
                        drawerExpenses: summary.drawerExpenses,
                        onExpenses: () => context.push('/expenses'),
                        expected: expected,
                        onEditFloat: closed ? null : _editFloat,
                      ),
                      if (_record.moves.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        MenuGroup(children: [
                          for (final m in _record.moves)
                            _MoveRow(
                              move: m,
                              onRemove: closed ? null : () => _removeMove(m),
                            ),
                        ]),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              label: 'Cash in',
                              icon: Icons.south_west_rounded,
                              style: AppButtonStyle.secondary,
                              onPressed: closed ? null : () => _addMove(true),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: AppButton(
                              label: 'Cash out',
                              icon: Icons.north_east_rounded,
                              style: AppButtonStyle.secondary,
                              onPressed: closed ? null : () => _addMove(false),
                            ),
                          ),
                        ],
                      ),
                      const SectionTitle('Count the drawer'),
                      PillToggle<bool>(
                        options: const [
                          PillOption(true, 'Count notes'),
                          PillOption(false, 'Enter total'),
                        ],
                        value: _record.countByNotes,
                        onChanged: (v) {
                          if (!closed) {
                            _update(_record.copyWith(countByNotes: v));
                          }
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      SectionCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg, vertical: 6),
                        child: _record.countByNotes
                            ? Column(
                                children: [
                                  for (final (i, d)
                                      in tzsDenominations.indexed) ...[
                                    if (i > 0)
                                      Divider(height: 1, color: colors.divider),
                                    _NoteRow(
                                      denomination: d,
                                      controller: _noteControllers[d]!,
                                      count: _record.noteCounts[d] ?? 0,
                                      enabled: !closed,
                                      onChanged: (n) => _setNoteCount(d, n),
                                    ),
                                  ],
                                ],
                              )
                            : Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.md),
                                child: _MoneyField(
                                  controller: _totalController,
                                  label: 'Cash in the drawer',
                                  enabled: !closed,
                                  onChanged: (v) => _update(v == null
                                      ? _record.copyWith(
                                          clearEnteredTotal: true)
                                      : _record.copyWith(enteredTotal: v)),
                                ),
                              ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _CountResult(
                        counted: _record.counted,
                        expected: expected,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: _BottomBar(
            expected: expected,
            closed: closed,
            onClose: () => _closeDay(summary),
            onShare: () => _share(summary),
          ),
        );
      },
    );
  }
}

/// Plain-text report for WhatsApp or SMS.
String endOfDayReport({
  required DayRecord record,
  required EndOfDaySummary summary,
  String shopName = '',
}) {
  final b = StringBuffer();
  b.writeln('End of day · ${DateFormat('EEE, d MMM y').format(record.day)}');
  if (shopName.trim().isNotEmpty) b.writeln(shopName.trim());
  b
    ..writeln()
    ..writeln('Net sales: ${formatTzs(summary.netSales)}')
    ..writeln('Orders: ${summary.orders} · Items: ${summary.itemsSold}');
  if (summary.profit != null) {
    b.writeln('Profit: ${formatTzs(summary.profit!)}');
  }
  b.writeln();
  for (final p in summary.payments) {
    if (p.count > 0) b.writeln('${p.method}: ${formatTzs(p.amount)}');
  }
  if (summary.debtPaidTotal > 0) {
    b.writeln('Credit paid back: ${formatTzs(summary.debtPaidTotal)}');
  }
  final expected = summary.expectedCash(record);
  b
    ..writeln()
    ..writeln('Opening float: ${formatTzs(record.openingFloat)}')
    ..writeln('Cash sales: ${formatTzs(summary.cashSales)}');
  if (summary.debtPaidCash > 0) {
    b.writeln('Credit paid back in cash: ${formatTzs(summary.debtPaidCash)}');
  }
  if (record.cashIn > 0) b.writeln('Cash in: ${formatTzs(record.cashIn)}');
  if (record.cashOut > 0) b.writeln('Cash out: ${formatTzs(record.cashOut)}');
  if (summary.drawerExpenses > 0) {
    b.writeln(
        'Expenses from drawer: ${formatTzs(summary.drawerExpenses)}');
  }
  b.writeln('Expected in drawer: ${formatTzs(expected)}');
  final counted = record.counted;
  if (counted != null) {
    b
      ..writeln('Counted: ${formatTzs(counted)}')
      ..writeln(differenceLabel(counted - expected));
  }
  final note = record.close?.note.trim() ?? '';
  if (note.isNotEmpty) b.writeln('Note: $note');
  return b.toString().trim();
}

/// "Balanced", "Short by TZS 500" or "Over by TZS 500".
String differenceLabel(double difference) {
  if (difference.abs() < 0.5) return 'Balanced';
  return difference < 0
      ? 'Short by ${formatTzs(-difference)}'
      : 'Over by ${formatTzs(difference)}';
}

// ── Header and summary ──

class _Header extends StatelessWidget {
  final DateTime day;
  final VoidCallback onPickDay;

  const _Header({required this.day, required this.onPickDay});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => context.pop(),
            icon: Icon(Icons.arrow_back_ios_new_rounded,
                size: 22, color: colors.textPrimary),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'End of Day',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                Tooltip(
                  message: 'Change day',
                  child: InkWell(
                    onTap: onPickDay,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              DateFormat('EEE, d MMM y').format(day),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.accent,
                              ),
                            ),
                          ),
                          Icon(Icons.keyboard_arrow_down_rounded,
                              size: 20, color: colors.accent),
                        ],
                      ),
                    ),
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

class _SummaryHero extends StatelessWidget {
  final EndOfDaySummary summary;
  final bool isToday;
  final bool closed;

  const _SummaryHero({
    required this.summary,
    required this.isToday,
    required this.closed,
  });

  @override
  Widget build(BuildContext context) {
    final soft = Colors.white.withValues(alpha: 0.8);
    final profit = summary.profit;
    final missing = summary.unitsWithoutCost;

    Widget figure(String value, String label) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: soft),
              ),
            ],
          ),
        );

    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isToday ? 'Net sales today' : 'Net sales',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: soft),
                ),
              ),
              const SizedBox(width: 8),
              HeroPill(label: closed ? 'Closed' : 'Not closed'),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedAmount(
              value: summary.netSales,
              format: formatTzs,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.2)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              figure('${summary.orders}', 'Orders'),
              const SizedBox(width: 12),
              figure('${summary.itemsSold}', 'Items sold'),
              const SizedBox(width: 12),
              figure(
                  profit == null ? '—' : formatAmount(profit.roundToDouble()),
                  'Profit'),
            ],
          ),
          if (missing > 0 && summary.itemsSold > 0) ...[
            const SizedBox(height: 12),
            Text(
              profit == null
                  ? 'Add cost prices to your products to see profit.'
                  : 'Profit leaves out $missing item${missing == 1 ? '' : 's'} '
                      'without a cost price.',
              style: TextStyle(fontSize: 12.5, color: soft),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClosedCard extends StatelessWidget {
  final DayClose close;
  final VoidCallback onReopen;

  const _ClosedCard({required this.close, required this.onReopen});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final counted = close.counted;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconChip(
                icon: Icons.lock_rounded,
                color: colors.success,
                background: colors.successSoft,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Closed at ${DateFormat('HH:mm').format(close.closedAt)}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      counted == null
                          ? 'Drawer not counted'
                          : 'Counted ${formatTzs(counted)} · '
                              '${differenceLabel(close.difference!)}',
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (close.note.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              close.note.trim(),
              style: TextStyle(fontSize: 14, color: colors.textPrimary),
            ),
          ],
          const SizedBox(height: 12),
          AppButton(
            label: 'Reopen day',
            icon: Icons.lock_open_rounded,
            style: AppButtonStyle.tonal,
            height: 44,
            onPressed: onReopen,
          ),
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final PaymentSplit split;

  const _PaymentRow({required this.split});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = PaymentStyle.of(context, split.method);
    final used = split.count > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          IconChip(
            icon: style.icon,
            color: used ? style.color : colors.textMuted,
            background: used ? style.background : colors.stepperBg,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  split.method,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: used ? colors.textPrimary : colors.textMuted,
                  ),
                ),
                Text(
                  '${split.count} order${split.count == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontSize: 13,
                    color: used ? colors.textSecondary : colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                formatTzs(split.amount),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: used ? colors.textPrimary : colors.textMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Cash drawer ──

class _DrawerCard extends StatelessWidget {
  final DayRecord record;
  final double cashSales;
  final double debtPaidCash;
  final double drawerExpenses;
  final VoidCallback? onExpenses;
  final double expected;
  final VoidCallback? onEditFloat;

  const _DrawerCard({
    required this.record,
    required this.cashSales,
    required this.debtPaidCash,
    this.drawerExpenses = 0,
    this.onExpenses,
    required this.expected,
    required this.onEditFloat,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);

    Widget line(String label, String value,
        {bool strong = false,
        VoidCallback? onEdit,
        String tooltip = 'Change opening float',
        IconData editIcon = Icons.edit_rounded}) {
      final row = Padding(
        padding: EdgeInsets.symmetric(vertical: strong ? 4 : 7),
        child: Row(
          children: [
            Flexible(
              flex: 3,
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: strong ? 16 : 14.5,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                  color: strong ? colors.textPrimary : colors.textSecondary,
                ),
              ),
            ),
            if (onEdit != null) ...[
              const SizedBox(width: 6),
              Icon(editIcon, size: 16, color: colors.accent),
            ],
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: strong ? 19 : 15,
                    fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
      if (onEdit == null) return row;
      return Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(8),
          child: row,
        ),
      );
    }

    return SectionCard(
      child: Column(
        children: [
          line('Opening float', '+${formatTzs(record.openingFloat)}',
              onEdit: onEditFloat),
          line('Cash sales', '+${formatTzs(cashSales)}'),
          if (debtPaidCash > 0)
            line('Credit paid back in cash', '+${formatTzs(debtPaidCash)}'),
          if (record.cashIn > 0)
            line('Cash in', '+${formatTzs(record.cashIn)}'),
          line('Cash taken out', '−${formatTzs(record.cashOut)}'),
          if (drawerExpenses > 0)
            line('Expenses paid from drawer',
                '−${formatTzs(drawerExpenses)}',
                onEdit: onExpenses,
                tooltip: 'See expenses',
                editIcon: Icons.open_in_new_rounded),
          const SizedBox(height: 6),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: 6),
          line('Expected in drawer', formatTzs(expected), strong: true),
        ],
      ),
    );
  }
}

class _MoveRow extends StatelessWidget {
  final CashMove move;
  final VoidCallback? onRemove;

  const _MoveRow({required this.move, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final reason = move.reason.trim().isEmpty
        ? (move.isIn ? 'Cash in' : 'Cash out')
        : move.reason.trim();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, onRemove == null ? 16 : 4, 10),
      child: Row(
        children: [
          IconChip(
            icon:
                move.isIn ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: move.isIn ? colors.success : colors.coral,
            background: move.isIn ? colors.successSoft : colors.coralSoft,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  DateFormat('HH:mm').format(move.time),
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '${move.isIn ? '+' : '−'}${formatTzs(move.amount)}',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: move.isIn ? colors.success : colors.coral,
                ),
              ),
            ),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Remove $reason',
              onPressed: onRemove,
              icon: Icon(Icons.close_rounded,
                  size: 20, color: colors.textSecondary),
            ),
        ],
      ),
    );
  }
}

// ── Counting ──

class _NoteRow extends StatelessWidget {
  final int denomination;
  final TextEditingController controller;
  final int count;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const _NoteRow({
    required this.denomination,
    required this.controller,
    required this.count,
    required this.enabled,
    required this.onChanged,
  });

  void _step(int delta) {
    final next = (count + delta).clamp(0, 99999);
    controller.text = next == 0 ? '' : '$next';
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final amount = formatAmount(denomination.toDouble());
    final kind = isCoin(denomination) ? 'coin' : 'note';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 76,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(AppRadius.chip - 2),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.accent,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${kind}s',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.stepperBg,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StepButton(
                  icon: Icons.remove_rounded,
                  tooltip: 'One less $amount $kind',
                  onPressed: enabled && count > 0 ? () => _step(-1) : null,
                ),
                SizedBox(
                  width: 44,
                  child: TextField(
                    controller: controller,
                    enabled: enabled,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(5),
                    ],
                    onChanged: (v) => onChanged(int.tryParse(v) ?? 0),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '0',
                      hintStyle: TextStyle(color: colors.textMuted),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                _StepButton(
                  icon: Icons.add_rounded,
                  tooltip: 'One more $amount $kind',
                  onPressed: enabled ? () => _step(1) : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      padding: EdgeInsets.zero,
      icon: Icon(icon, size: 20),
      color: colors.textPrimary,
      disabledColor: colors.textMuted,
    );
  }
}

class _CountResult extends StatelessWidget {
  final double? counted;
  final double expected;

  const _CountResult({required this.counted, required this.expected});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final value = counted;
    if (value == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Count the cash to check it against the expected amount.',
          style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
        ),
      );
    }
    final difference = value - expected;
    final (Color fg, Color bg, IconData icon) = difference.abs() < 0.5
        ? (colors.success, colors.successSoft, Icons.check_circle_rounded)
        : difference < 0
            ? (colors.danger, colors.dangerSoft, Icons.error_rounded)
            : (colors.warning, colors.warningSoft, Icons.info_rounded);
    return SectionCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Counted',
                  style: TextStyle(fontSize: 14, color: colors.textSecondary),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatTzs(value),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: StatusTag(
              label: differenceLabel(difference),
              color: fg,
              background: bg,
              icon: icon,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Bottom bar ──

class _BottomBar extends StatelessWidget {
  final double expected;
  final bool closed;
  final VoidCallback onClose;
  final VoidCallback onShare;

  const _BottomBar({
    required this.expected,
    required this.closed,
    required this.onClose,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.page, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatTzs(expected),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      'expected cash',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: closed
                    ? AppButton(
                        label: 'Share report',
                        icon: Icons.ios_share_rounded,
                        height: 56,
                        onPressed: onShare,
                      )
                    : AppButton(
                        label: 'Close day',
                        icon: Icons.lock_outline_rounded,
                        height: 56,
                        onPressed: onClose,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Sheets ──

/// A TZS amount field; reports null when empty or not a number.
class _MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final bool autofocus;
  final ValueChanged<double?> onChanged;

  const _MoneyField({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.enabled = true,
    this.autofocus = false,
  });

  static double? parse(String text) {
    final clean = text.replaceAll(',', '').trim();
    return clean.isEmpty ? null : double.tryParse(clean);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.field),
      borderSide: BorderSide(color: colors.border, width: 1.5),
    );
    return TextField(
      controller: controller,
      enabled: enabled,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      onChanged: (v) => onChanged(parse(v)),
      style: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: colors.textPrimary,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: '0',
        prefixText: 'TZS  ',
        prefixStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: colors.textSecondary,
        ),
        border: border,
        enabledBorder: border,
        disabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
      ),
    );
  }
}

class _AmountBody extends StatefulWidget {
  final double initial;
  final String actionLabel;
  final bool allowZero;

  const _AmountBody({
    required this.initial,
    required this.actionLabel,
    this.allowZero = false,
  });

  @override
  State<_AmountBody> createState() => _AmountBodyState();
}

class _AmountBodyState extends State<_AmountBody> {
  late final _controller = TextEditingController(
      text: widget.initial > 0 ? formatAmount(widget.initial) : '');
  double? _value;

  @override
  void initState() {
    super.initState();
    _value = widget.initial;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _valid =>
      _value != null && (widget.allowZero ? _value! >= 0 : _value! > 0);

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MoneyField(
            controller: _controller,
            label: 'Amount',
            autofocus: true,
            onChanged: (v) =>
                setState(() => _value = v ?? (widget.allowZero ? 0 : null)),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: widget.actionLabel,
            icon: Icons.check_rounded,
            onPressed: _valid ? () => Navigator.of(context).pop(_value) : null,
          ),
        ],
      ),
    );
  }
}

class _CashMoveBody extends StatefulWidget {
  final bool isIn;

  /// Fixed clock for tests; the real time otherwise.
  final DateTime? now;

  const _CashMoveBody({required this.isIn, this.now});

  @override
  State<_CashMoveBody> createState() => _CashMoveBodyState();
}

class _CashMoveBodyState extends State<_CashMoveBody> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  double? _value;

  List<String> get _suggestions => widget.isIn
      ? const ['Change for the till', 'Owner added cash']
      : const ['Paid a supplier', 'Bank deposit', 'Owner took cash'];

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _value;
    if (value == null || value <= 0) return;
    Navigator.of(context).pop(CashMove.create(
      isIn: widget.isIn,
      amount: value,
      reason: _reason.text.trim(),
      time: widget.now,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.field),
      borderSide: BorderSide(color: colors.border, width: 1.5),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MoneyField(
            controller: _amount,
            label: 'Amount',
            autofocus: true,
            onChanged: (v) => setState(() => _value = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            style: TextStyle(fontSize: 16, color: colors.textPrimary),
            decoration: InputDecoration(
              labelText: 'Reason (optional)',
              hintText: widget.isIn
                  ? 'e.g. Change for the till'
                  : 'e.g. Paid a supplier',
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: colors.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in _suggestions)
                ActionChip(
                  label: Text(s),
                  onPressed: () => setState(() => _reason.text = s),
                ),
            ],
          ),
          const SizedBox(height: 16),
          AppButton(
            label: widget.isIn ? 'Add cash in' : 'Take cash out',
            icon: Icons.check_rounded,
            onPressed: (_value ?? 0) > 0 ? _submit : null,
          ),
        ],
      ),
    );
  }
}

class _CloseBody extends StatefulWidget {
  final double netSales;
  final double expected;
  final double? counted;

  const _CloseBody({
    required this.netSales,
    required this.expected,
    required this.counted,
  });

  @override
  State<_CloseBody> createState() => _CloseBodyState();
}

class _CloseBodyState extends State<_CloseBody> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final counted = widget.counted;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.field),
      borderSide: BorderSide(color: colors.border, width: 1.5),
    );

    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Text(label,
                  style:
                      TextStyle(fontSize: 14.5, color: colors.textSecondary)),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: color ?? colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    final difference = counted == null ? null : counted - widget.expected;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row('Net sales', formatTzs(widget.netSales)),
          row('Expected cash', formatTzs(widget.expected)),
          row('Counted cash',
              counted == null ? 'Not counted' : formatTzs(counted)),
          if (difference != null)
            row(
              'Difference',
              differenceLabel(difference),
              color: difference.abs() < 0.5
                  ? colors.success
                  : difference < 0
                      ? colors.danger
                      : colors.warning,
            ),
          if (counted == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'The drawer hasn\'t been counted. You can still close the day.',
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
            ),
          const SizedBox(height: 14),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            maxLines: 2,
            minLines: 1,
            style: TextStyle(fontSize: 15, color: colors.textPrimary),
            decoration: InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'e.g. 500 short, gave change twice',
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: colors.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: 'Close day',
            icon: Icons.lock_rounded,
            onPressed: () => Navigator.of(context).pop(_note.text.trim()),
          ),
        ],
      ),
    );
  }
}
