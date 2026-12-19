import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/money_input.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../accounts/account_store.dart';
import '../../accounts/money_account.dart';
import '../../expenses/domain/entities/expense.dart';
import '../../expenses/presentation/bloc/expense_bloc.dart';
import '../../inventory/presentation/widgets/stock_ui.dart';
import '../../shop/presentation/widgets/shop_fields.dart';
import '../work_store.dart';
import '../worker.dart';

/// Pays [worker] for [month], as an expense, so the cash drawer, accounts
/// and Profit & loss all see it. [left] is what they are still owed.
Future<void> payWorker(BuildContext context, Worker worker, DateTime month,
    {required double left, bool advance = false}) async {
  final bloc = context.read<ExpenseBloc>();
  final paid = await showAppSheet<Expense>(
    context: context,
    title: advance
        ? tr('Advance to {name}', {'name': worker.name})
        : tr('Pay {name}', {'name': worker.name}),
    subtitle: advance
        ? tr('Comes off the salary for {month}',
            {'month': DateFormat('MMMM').format(month)})
        : tr('Salary for {month}',
            {'month': DateFormat('MMMM y').format(month)}),
    builder: (_) =>
        _PayBody(worker: worker, month: month, left: left, advance: advance),
  );
  if (paid == null) return;
  bloc.add(AddExpenseEvent(paid));
  if (context.mounted) {
    showStockMessage(
        context,
        tr('Paid {amount} to {name}',
            {'amount': formatTzs(paid.amount), 'name': worker.name}));
  }
}

class _PayBody extends StatefulWidget {
  final Worker worker;
  final DateTime month;
  final double left;
  final bool advance;

  const _PayBody({
    required this.worker,
    required this.month,
    required this.left,
    required this.advance,
  });

  @override
  State<_PayBody> createState() => _PayBodyState();
}

class _PayBodyState extends State<_PayBody> {
  /// Cash the owner had on them, not the shop's.
  static const _ownCash = 'own';

  final _accounts = AccountStore.accounts();
  late final _amount = TextEditingController(
      text:
          widget.advance || widget.left <= 0 ? '' : formatAmount(widget.left));
  final _note = TextEditingController();
  String _from = MoneyAccount.cashId;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  MoneyAccount? get _account =>
      _accounts.where((a) => a.id == _from).firstOrNull;

  String get _fromLabel => _account?.name ?? tr('Own cash, not from the shop');

  Future<void> _pickAccount() async {
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('Paid from'),
      selected: _from,
      options: [
        for (final a in _accounts)
          PickerOption(a.id, a.name, icon: a.kind.icon),
        PickerOption(_ownCash, tr('Own cash, not from the shop'),
            icon: Icons.person_outline_rounded),
      ],
    );
    if (picked != null && mounted) setState(() => _from = picked);
  }

  void _save() {
    final amount = parseMoney(_amount.text) ?? 0;
    if (amount <= 0) return;
    final account = _account;
    Navigator.of(context).pop(Expense(
      id: const Uuid().v4(),
      title: widget.worker.name,
      description: _note.text.trim(),
      amount: amount,
      dateTime: WorkStore.now(),
      category: 'Salary',
      type: 'unplanned',
      frequency: 'none',
      paidBy: account?.kind.paidBy ?? 'Cash',
      fromDrawer: _from == MoneyAccount.cashId,
      workerId: widget.worker.id,
      payMonth: monthKey(widget.month),
      isAdvance: widget.advance,
      accountId: account == null || account.isMain ? null : account.id,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final amount = parseMoney(_amount.text) ?? 0;
    final over = amount - (widget.left > 0 ? widget.left : 0);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyInput(
            key: const ValueKey('pay-amount'),
            controller: _amount,
            label: tr('Amount'),
            autofocus: widget.advance,
            onChanged: () => setState(() {}),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
            child: Text(
              over >= 0.5 && amount > 0
                  ? tr(
                      '{amount} more than is left to pay. It comes off the '
                      'next month.',
                      {'amount': formatTzs(over)})
                  : tr('Left to pay: {amount}',
                      {'amount': formatTzs(widget.left)}),
              style: TextStyle(
                fontSize: 13.5,
                color: over >= 0.5 && amount > 0
                    ? colors.warning
                    : colors.textSecondary,
              ),
            ),
          ),
          PickInput(
            key: const ValueKey('pay-from'),
            icon: _account?.kind.icon ?? Icons.person_outline_rounded,
            label: tr('Paid from'),
            value: _fromLabel,
            onTap: _pickAccount,
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: shopField(context, tr('Note'), tr('Optional')),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: amount > 0
                ? tr('Pay {amount}', {'amount': formatTzs(amount)})
                : tr('Pay'),
            icon: Icons.check_rounded,
            onPressed: amount > 0 ? _save : null,
          ),
        ],
      ),
    );
  }
}

/// Adds a bonus to [month]'s pay, or takes something off it.
Future<void> adjustPay(BuildContext context, Worker worker, DateTime month) =>
    showAppSheet<void>(
      context: context,
      title: tr('Bonus or cut'),
      subtitle: tr('Changes the salary for {month}. No money moves now.',
          {'month': DateFormat('MMMM').format(month)}),
      builder: (_) => _AdjustBody(worker: worker, month: month),
    );

class _AdjustBody extends StatefulWidget {
  final Worker worker;
  final DateTime month;

  const _AdjustBody({required this.worker, required this.month});

  @override
  State<_AdjustBody> createState() => _AdjustBodyState();
}

class _AdjustBodyState extends State<_AdjustBody> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  bool _bonus = true;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseMoney(_amount.text) ?? 0;
    if (amount <= 0) return;
    final navigator = Navigator.of(context);
    await WorkStore.adjust(
        widget.worker, widget.month, _bonus ? amount : -amount,
        note: _note.text);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PillToggle<bool>(
            trackColor: colors.stepperBg,
            options: [
              PillOption(true, tr('Bonus')),
              PillOption(false, tr('Take off')),
            ],
            value: _bonus,
            onChanged: (v) => setState(() => _bonus = v),
          ),
          const SizedBox(height: AppSpacing.md),
          MoneyInput(
            key: const ValueKey('adjust-amount'),
            controller: _amount,
            label: tr('Amount'),
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('adjust-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: shopField(
                context,
                tr('Reason'),
                _bonus
                    ? tr('e.g. Overtime, holiday bonus')
                    : tr('e.g. Broken goods, cash short')),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: _bonus ? tr('Add bonus') : tr('Take off pay'),
            icon: Icons.check_rounded,
            onPressed: (parseMoney(_amount.text) ?? 0) > 0 ? _save : null,
          ),
        ],
      ),
    );
  }
}
