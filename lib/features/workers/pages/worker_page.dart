import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/whatsapp.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/detail_parts.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/total_card.dart';
import '../../expenses/domain/entities/expense.dart';
import '../../expenses/presentation/bloc/expense_bloc.dart';
import '../../expenses/presentation/expense_types.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../inventory/presentation/widgets/stock_ui.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../../staff/staff.dart';
import '../pay_statement.dart';
import '../work_store.dart';
import '../worker.dart';
import 'pay_sheets.dart';
import 'work_ui.dart';

part 'worker_desktop.dart';

/// One person's month: days, what they earned and what they were paid.
/// Route: /workers/:id.
class WorkerPage extends StatefulWidget implements DesktopLayout {
  final String id;

  const WorkerPage({super.key, required this.id});

  @override
  State<WorkerPage> createState() => _WorkerPageState();
}

class _WorkerPageState extends State<WorkerPage> {
  late DateTime _month = monthOf(WorkStore.now());

  Future<void> _pickMonth() async {
    final picked =
        await showMonthPicker(context, selected: _month, now: WorkStore.now());
    if (picked != null && mounted) setState(() => _month = picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final mayPay = StaffSession.instance.can(Permission.managePay);
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    if (DesktopScope.of(context)) {
      return ListenableBuilder(
        listenable: WorkStore.changes,
        builder: (context, _) {
          final w = WorkStore.worker(widget.id);
          if (w == null) {
            return DetailScaffold(
              header: DetailHeader(title: tr('Worker'), backTo: '/workers'),
              children: [
                EmptyState(
                  icon: Icons.person_off_outlined,
                  title: tr('Worker not found'),
                  message: tr('They may have been removed on another device.'),
                ),
              ],
            );
          }
          return _DesktopWorker(
              page: this,
              worker: w,
              figures: _figures(w, expenses),
              mayPay: mayPay);
        },
      );
    }
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: WorkStore.changes,
          builder: (context, _) {
            final w = WorkStore.worker(widget.id);
            return Column(
              children: [
                InventoryHeader(
                  title: w?.name ?? tr('Worker'),
                  actions: [
                    if (w != null && mayPay)
                      HeaderAction(
                        icon: Icons.edit_outlined,
                        tooltip: tr('Edit'),
                        onPressed: () => context.push('/workers/edit/${w.id}'),
                      ),
                  ],
                ),
                Expanded(
                  child: w == null
                      ? Center(
                          child: EmptyState(
                            icon: Icons.person_off_outlined,
                            title: tr('Worker not found'),
                            message: tr('They may have been removed on '
                                'another phone.'),
                          ),
                        )
                      : _body(context, colors, w, expenses, mayPay),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// This month's sums for [w].
  _Figures _figures(Worker w, List<Expense> expenses) {
    final key = monthKey(_month);
    final days =
        WorkStore.attendance().where((a) => a.workerId == w.id).toList();
    final adjustments =
        WorkStore.adjustments().where((a) => a.workerId == w.id).toList();
    final statement = PayStatement.compute(
      worker: w,
      month: _month,
      attendance: days,
      adjustments: adjustments,
      payments: expenses,
    );
    final marks = {
      for (final a in days)
        if (monthKey(a.day) == key) a.day.day: a,
    };
    final payments = expenses
        .where((e) =>
            e.workerId == w.id && (e.payMonth ?? monthKey(e.dateTime)) == key)
        .toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final extras = adjustments.where((a) => a.month == key).toList();
    final hours = marks.values
        .map((a) => a.worked ?? Duration.zero)
        .fold(Duration.zero, (sum, d) => sum + d);
    return (
      statement: statement,
      marks: marks,
      payments: payments,
      extras: extras,
      hours: hours,
    );
  }

  Widget _body(BuildContext context, PosColors colors, Worker w,
      List<Expense> expenses, bool mayPay) {
    final f = _figures(w, expenses);
    final s = f.statement;
    final marks = f.marks;
    final payments = f.payments;
    final extras = f.extras;
    final hours = f.hours;
    final month = DateFormat('MMMM').format(_month);

    return ListView(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
          MediaQuery.paddingOf(context).bottom + 24),
      children: [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      mayPay
                          ? s.owed <= -0.5
                              ? tr('Paid too much')
                              : tr('Left to pay')
                          : tr('Days worked'),
                      style: TextStyle(
                          fontSize: 14,
                          color: Colors.white.withValues(alpha: 0.85)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: HeroPill(
                      label: DateFormat('MMM y').format(_month),
                      trailingIcon: Icons.keyboard_arrow_down_rounded,
                      onTap: _pickMonth,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  mayPay
                      ? formatTzs(s.owed.abs() < 0.5 ? 0 : s.owed.abs())
                      : daysLabel(s.daysWorked),
                  key: const ValueKey('left-to-pay'),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              if (mayPay)
                Text(
                  rateLabel(s.rate),
                  style: TextStyle(
                      fontSize: 14,
                      color: Colors.white.withValues(alpha: 0.85)),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: HeroStatTile(
                      icon: Icons.event_available_outlined,
                      value: plainDays(s.daysWorked),
                      label: tr('Worked'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: HeroStatTile(
                      icon: Icons.event_busy_outlined,
                      value: '${s.absent + s.leave}',
                      label: tr('Days off'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: HeroStatTile(
                      icon: Icons.schedule_rounded,
                      value: hours == Duration.zero ? '—' : hoursLabel(hours),
                      label: tr('Clocked'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (mayPay) ...[
          const SizedBox(height: AppSpacing.md),
          AppButton(
            key: const ValueKey('pay-salary'),
            label: tr('Pay salary'),
            icon: Icons.payments_outlined,
            onPressed: s.owed >= 0.5
                ? () => payWorker(context, w, _month, left: s.owed)
                : null,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  key: const ValueKey('advance'),
                  label: tr('Advance'),
                  icon: Icons.fast_forward_outlined,
                  style: AppButtonStyle.tonal,
                  onPressed: () => payWorker(context, w, _month,
                      left: s.owed, advance: true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  key: const ValueKey('adjust'),
                  label: tr('Bonus or cut'),
                  icon: Icons.exposure_rounded,
                  style: AppButtonStyle.secondary,
                  onPressed: () => adjustPay(context, w, _month),
                ),
              ),
            ],
          ),
        ],
        SectionTitle(tr('Days')),
        MonthGrid(
          month: _month,
          worker: w,
          marks: marks,
          today: WorkStore.now(),
          onDay: (d) => editDay(context, w, d),
        ),
        if (mayPay) ...[
          SectionTitle(tr('How it adds up')),
          _Sums(statement: s, worker: w, month: month),
          if (payments.isNotEmpty || extras.isNotEmpty) ...[
            SectionTitle(tr('Payments and changes')),
            MenuGroup(children: [
              for (final p in payments)
                MenuTile(
                  icon: ExpenseTypes.iconFor(p.category),
                  title: p.isAdvance ? tr('Advance') : tr('Salary'),
                  subtitle: [
                    DateFormat('d MMM').format(p.dateTime),
                    p.fromDrawer ? tr('From drawer') : paidByLabel(p.paidBy),
                    if (p.description.isNotEmpty) p.description,
                  ].join(' · '),
                  value: formatTzs(p.amount),
                  iconColor: colors.success,
                  iconBackground: colors.successSoft,
                  onTap: () => _deletePayment(context, p),
                ),
              for (final a in extras)
                MenuTile(
                  icon: a.isBonus
                      ? Icons.card_giftcard_rounded
                      : Icons.remove_circle_outline_rounded,
                  title: a.isBonus ? tr('Bonus') : tr('Taken off'),
                  subtitle: [
                    DateFormat('d MMM').format(a.time),
                    if (a.note.isNotEmpty) a.note,
                  ].join(' · '),
                  value: formatTzs(a.amount),
                  iconColor: a.isBonus ? colors.accent : colors.warning,
                  iconBackground:
                      a.isBonus ? colors.accentSoft : colors.warningSoft,
                  onTap: () => _deleteAdjustment(context, a),
                ),
            ]),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            key: const ValueKey('share-slip'),
            label: tr('Send salary slip'),
            icon: Icons.send_outlined,
            style: AppButtonStyle.secondary,
            onPressed: () => _sendSlip(context, w, s),
          ),
        ],
      ],
    );
  }

  Future<void> _deletePayment(BuildContext context, Expense p) async {
    final bloc = context.read<ExpenseBloc>();
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Delete this payment?'),
      message: tr(
          '{amount} goes back to what is left to pay, and out of '
          'your expenses. You can bring it back from the recycle bin.',
          {'amount': formatTzs(p.amount)}),
      actionLabel: tr('Delete'),
    );
    if (yes) bloc.add(DeleteExpenseEvent(p.id));
  }

  Future<void> _deleteAdjustment(BuildContext context, PayAdjustment a) async {
    final yes = await showConfirmSheet(
      context: context,
      title: a.isBonus ? tr('Delete this bonus?') : tr('Delete this cut?'),
      message: tr('What is left to pay changes by {amount}.',
          {'amount': formatTzs(a.amount.abs())}),
      actionLabel: tr('Delete'),
    );
    if (yes) await WorkStore.deleteAdjustment(a);
  }

  Future<void> _sendSlip(BuildContext context, Worker w, PayStatement s) async {
    final shop = context.read<ShopBloc>().state;
    final text = salarySlip(w, s,
        shopName: shop is ShopLoaded ? shop.shop.name.trim() : '');
    final number = WhatsApp.number(w.phone);
    if (number == null) {
      await Share.share(text);
    } else if (!await WhatsApp.send(phone: number, text: text) &&
        context.mounted) {
      showStockMessage(context, tr("WhatsApp couldn't be opened"), error: true);
    }
  }
}

typedef _Figures = ({
  PayStatement statement,
  Map<int, Attendance> marks,
  List<Expense> payments,
  List<PayAdjustment> extras,
  Duration hours,
});

/// "22" or "21.5".
String plainDays(double days) =>
    days == days.roundToDouble() ? '${days.toInt()}' : '$days';

/// Every step from the salary to what is left.
class _Sums extends StatelessWidget {
  final PayStatement statement;
  final Worker worker;
  final String month;

  /// Without its own card (it sits in a panel on a computer).
  final bool plain;

  const _Sums({
    required this.statement,
    required this.worker,
    required this.month,
    this.plain = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final s = statement;
    Widget line((String, double) l, {bool strong = false}) => Padding(
          padding: EdgeInsets.symmetric(vertical: strong ? 4 : 6),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  l.$1,
                  style: TextStyle(
                    fontSize: strong ? 16 : 14.5,
                    fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                    color: strong ? colors.textPrimary : colors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatTzs(l.$2),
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
    final ongoing = s.month == monthOf(WorkStore.now()) &&
        s.rate.kind == PayKind.monthly &&
        worker.leftOn == null;
    final sums = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in statementLines(s)) line(l),
          Divider(height: 14, color: colors.divider),
          line((tr('Left to pay'), s.owed), strong: true),
          if (ongoing)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr(
                    '{month} is not over: this is for the whole month. Days '
                    'nobody marked count as worked.',
                    {'month': month}),
                style: TextStyle(
                    fontSize: 13, height: 1.35, color: colors.textSecondary),
              ),
            ),
        ],
      );
    return plain ? sums : SectionCard(child: sums);
  }
}

/// The steps of [s] that aren't zero, signed.
List<(String, double)> statementLines(PayStatement s) {
  final month = DateFormat('MMMM').format(s.month);
  return [
    if (s.carried.abs() >= 0.5)
      (
        s.carried > 0 ? tr('Left from before') : tr('Paid too much before'),
        s.carried
      ),
    if (s.rate.kind == PayKind.monthly)
      (tr('Salary for {month}', {'month': month}), s.base)
    else
      (
        tr('{days} × {amount}', {
          'days': daysLabel(s.rate.amount == 0 ? 0 : s.base / s.rate.amount),
          'amount': formatTzs(s.rate.amount),
        }),
        s.base
      ),
    if (s.daysOff > 0)
      (
        tr('Days not worked ({days})', {'days': daysLabel(s.unpaidDays)}),
        -s.daysOff
      ),
    if (s.bonus > 0) (tr('Bonus'), s.bonus),
    if (s.takenOff > 0) (tr('Taken off'), -s.takenOff),
    if (s.advances > 0) (tr('Advances'), -s.advances),
    if (s.paid > 0) (tr('Salary paid'), -s.paid),
    if (s.paidLater > 0) (tr('Paid in a later month'), -s.paidLater),
  ];
}

/// [s] as a message for the worker.
String salarySlip(Worker w, PayStatement s, {String shopName = ''}) => [
      if (shopName.isNotEmpty) shopName,
      tr('Salary slip · {month}',
          {'month': DateFormat('MMMM y').format(s.month)}),
      w.name,
      '',
      tr('Days worked: {days}', {'days': plainDays(s.daysWorked)}),
      if (s.absent + s.leave > 0)
        tr('Days off: {days}', {'days': s.absent + s.leave}),
      '',
      for (final (label, amount) in statementLines(s))
        '$label: ${formatTzs(amount)}',
      '${tr('Left to pay')}: ${formatTzs(s.owed)}',
    ].join('\n');
