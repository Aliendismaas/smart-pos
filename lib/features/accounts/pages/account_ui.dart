import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/money_input.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../customers/presentation/customers_cubit.dart';
import '../../end_of_day/data/day_book.dart';
import '../../expenses/presentation/bloc/expense_bloc.dart';
import '../../inventory/presentation/widgets/stock_ui.dart';
import '../../sales/presentation/bloc/sales_bloc.dart';
import '../../shop/presentation/widgets/shop_fields.dart';
import '../account_book.dart';
import '../account_store.dart';
import '../money_account.dart';

/// Rebuilds [builder] with the balances whenever something moves money.
class AccountBookBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, AccountBook book) builder;

  const AccountBookBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    final sales = context.select((SalesBloc b) => b.state.allSales);
    final payments = context.select((CustomersCubit c) => c.state.payments);
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    return ListenableBuilder(
      listenable: AccountStore.changes,
      builder: (context, _) => builder(
        context,
        AccountBook.compute(
          accounts: AccountStore.accounts(),
          sales: sales,
          debtPayments: payments,
          expenses: expenses,
          days: DayBookStore().all(),
          entries: AccountStore.entries(),
        ),
      ),
    );
  }
}

/// Icon and colours of an account.
(IconData, Color, Color) accountStyle(PosColors colors, AccountKind kind) =>
    switch (kind) {
      AccountKind.cash => (kind.icon, colors.success, colors.successSoft),
      AccountKind.mobile => (kind.icon, colors.accent, colors.accentSoft),
      AccountKind.bank => (kind.icon, colors.warning, colors.warningSoft),
    };

String entryLabel(EntryKind kind) => switch (kind) {
      EntryKind.moneyIn => tr('Money in'),
      EntryKind.moneyOut => tr('Money out'),
      EntryKind.transfer => tr('Moved'),
      EntryKind.balance => tr('Balance checked'),
    };

/// What a line in an account's history is called.
String lineTitle(AccountLine l, AccountBook book) {
  final other = book.account(l.otherId ?? '')?.name ?? tr('another account');
  return switch (l.kind) {
    LineKind.sales => tr('Sales'),
    LineKind.refunds => tr('Refunds'),
    LineKind.creditPaid => tr('Credit paid back'),
    LineKind.expense => trData(l.text),
    LineKind.drawerIn => l.text.isEmpty ? tr('Cash in') : l.text,
    LineKind.drawerOut => l.text.isEmpty ? tr('Cash out') : l.text,
    LineKind.moneyIn => l.text.isEmpty ? tr('Money in') : l.text,
    LineKind.moneyOut => l.text.isEmpty ? tr('Money out') : l.text,
    LineKind.transferIn => tr('From {account}', {'account': other}),
    LineKind.transferOut => tr('To {account}', {'account': other}),
    LineKind.balance => tr('Balance checked'),
    LineKind.counted => tr('Cash counted'),
    LineKind.openingFloat => tr('Opening float'),
  };
}

(IconData, Color, Color) lineStyle(PosColors colors, AccountLine l) {
  final icon = switch (l.kind) {
    LineKind.sales => Icons.shopping_bag_outlined,
    LineKind.refunds => Icons.keyboard_return_rounded,
    LineKind.creditPaid => Icons.person_outline_rounded,
    LineKind.expense => Icons.account_balance_wallet_outlined,
    LineKind.transferIn || LineKind.transferOut => Icons.swap_horiz_rounded,
    LineKind.balance ||
    LineKind.counted ||
    LineKind.openingFloat =>
      Icons.fact_check_outlined,
    LineKind.drawerIn || LineKind.moneyIn => Icons.south_west_rounded,
    LineKind.drawerOut || LineKind.moneyOut => Icons.north_east_rounded,
  };
  if (l.kind.isCheck) return (icon, colors.accent, colors.accentSoft);
  return l.change >= 0
      ? (icon, colors.success, colors.successSoft)
      : (icon, colors.coral, colors.coralSoft);
}

/// "+TZS 5,000" or "−TZS 5,000".
String signedAmount(double v) =>
    v > 0 ? '+${formatTzs(v)}' : formatTzs(v.abs() < 0.5 ? 0 : v);

/// Puts money in, takes it out, or moves it. [from] is chosen already when
/// it is opened from an account.
Future<void> moveMoney(BuildContext context, EntryKind kind, AccountBook book,
    {MoneyAccount? from}) async {
  final expenses = context.read<ExpenseBloc>();
  final done = await showAppSheet<_Move>(
    context: context,
    title: switch (kind) {
      EntryKind.moneyIn => tr('Money in'),
      EntryKind.moneyOut => tr('Money out'),
      _ => tr('Move money'),
    },
    subtitle: switch (kind) {
      EntryKind.moneyIn => tr('Money that is not a sale'),
      EntryKind.moneyOut => tr('Money that is not a shop cost. For costs, '
          'add an expense.'),
      _ => tr('Between your own accounts'),
    },
    builder: (_) => _MoveBody(kind: kind, book: book, from: from),
  );
  if (done == null) return;
  switch (kind) {
    case EntryKind.moneyIn:
      await AccountStore.moneyIn(done.from, done.amount, note: done.note);
    case EntryKind.moneyOut:
      await AccountStore.moneyOut(done.from, done.amount, note: done.note);
    case EntryKind.transfer:
      final fee = await AccountStore.transfer(done.from, done.to!, done.amount,
          fee: done.fee, note: done.note);
      if (fee != null) expenses.add(AddExpenseEvent(fee));
    case EntryKind.balance:
      return;
  }
  if (!context.mounted) return;
  final args = {
    'amount': formatTzs(done.amount),
    'account': (done.to ?? done.from).name,
  };
  showStockMessage(
      context,
      switch (kind) {
        EntryKind.moneyIn => tr('{amount} added to {account}', args),
        EntryKind.moneyOut => tr('{amount} taken from {account}', args),
        _ => tr('{amount} moved to {account}', args),
      });
}

typedef _Move = ({
  MoneyAccount from,
  MoneyAccount? to,
  double amount,
  double fee,
  String note,
});

class _MoveBody extends StatefulWidget {
  final EntryKind kind;
  final AccountBook book;
  final MoneyAccount? from;

  const _MoveBody({required this.kind, required this.book, this.from});

  @override
  State<_MoveBody> createState() => _MoveBodyState();
}

class _MoveBodyState extends State<_MoveBody> {
  final _amount = TextEditingController();
  final _fee = TextEditingController();
  final _note = TextEditingController();
  late String _from = widget.from?.id ?? MoneyAccount.cashId;
  late String _to =
      _from == MoneyAccount.bankId ? MoneyAccount.cashId : MoneyAccount.bankId;

  bool get _moving => widget.kind == EntryKind.transfer;

  @override
  void dispose() {
    for (final c in [_amount, _fee, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  MoneyAccount _account(String id) => widget.book.account(id)!;

  Future<void> _pick({required bool from}) async {
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: from && !_moving
          ? tr('Account')
          : from
              ? tr('From')
              : tr('To'),
      selected: from ? _from : _to,
      options: [
        for (final a in widget.book.accounts)
          PickerOption(a.id, a.name,
              icon: a.kind.icon, tag: formatTzs(widget.book.balance(a.id))),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() {
      // Choosing the account on the other side swaps them.
      if (from) {
        if (picked == _to) _to = _from;
        _from = picked;
      } else {
        if (picked == _from) _from = _to;
        _to = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final amount = parseMoney(_amount.text) ?? 0;
    final fee = _moving ? parseMoney(_fee.text) ?? 0 : 0.0;
    final from = _account(_from);
    final there = widget.book.balance(_from);
    final short = widget.kind != EntryKind.moneyIn && amount + fee > there;
    final reasons = switch (widget.kind) {
      EntryKind.moneyIn => [tr('Owner added money'), tr('Loan')],
      EntryKind.moneyOut => [tr('Owner took money'), tr('Loan paid back')],
      _ => const <String>[],
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PickInput(
            key: const ValueKey('move-from'),
            icon: from.kind.icon,
            label: _moving ? tr('From') : tr('Account'),
            value: from.name,
            onTap: () => _pick(from: true),
          ),
          if (_moving) ...[
            const SizedBox(height: AppSpacing.md),
            PickInput(
              key: const ValueKey('move-to'),
              icon: _account(_to).kind.icon,
              label: tr('To'),
              value: _account(_to).name,
              onTap: () => _pick(from: false),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          MoneyInput(
            key: const ValueKey('move-amount'),
            controller: _amount,
            label: tr('Amount'),
            onChanged: () => setState(() {}),
          ),
          if (amount > 0 && short)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                tr(
                    'More than the {amount} the app counts there. You can '
                    'still save it.',
                    {'amount': formatTzs(there)}),
                style: TextStyle(fontSize: 13.5, color: colors.warning),
              ),
            ),
          if (_moving) ...[
            const SizedBox(height: AppSpacing.md),
            MoneyInput(
              key: const ValueKey('move-fee'),
              controller: _fee,
              label: tr('Fee'),
              onChanged: () => setState(() {}),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                tr('What the bank or network charged on top, if anything. '
                    'It is saved as an expense.'),
                style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('move-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: shopField(
                context, _moving ? tr('Note') : tr('Reason'), tr('Optional')),
          ),
          if (reasons.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in reasons)
                  ActionChip(
                    label: Text(r),
                    onPressed: () => setState(() => _note.text = r),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            key: const ValueKey('move-save'),
            label: switch (widget.kind) {
              EntryKind.moneyIn => tr('Add money'),
              EntryKind.moneyOut => tr('Take money out'),
              _ => tr('Move money'),
            },
            icon: Icons.check_rounded,
            onPressed: amount <= 0
                ? null
                : () => Navigator.of(context).pop((
                      from: from,
                      to: _moving ? _account(_to) : null,
                      amount: amount,
                      fee: fee,
                      note: _note.text.trim(),
                    )),
          ),
        ],
      ),
    );
  }
}

/// Types in what [account] really holds now.
Future<void> checkBalance(
    BuildContext context, MoneyAccount account, AccountBook book) async {
  final before = book.balance(account.id);
  final amount = await showAppSheet<double>(
    context: context,
    title: account.name,
    subtitle: tr('How much is in it now?'),
    builder: (_) =>
        _BalanceBody(before: before, checked: book.isChecked(account.id)),
  );
  if (amount == null) return;
  await AccountStore.setBalance(account, amount, before: before);
  if (context.mounted) {
    showStockMessage(
        context,
        tr('{account} now has {amount}',
            {'account': account.name, 'amount': formatTzs(amount)}));
  }
}

class _BalanceBody extends StatefulWidget {
  final double before;
  final bool checked;

  const _BalanceBody({required this.before, required this.checked});

  @override
  State<_BalanceBody> createState() => _BalanceBodyState();
}

class _BalanceBodyState extends State<_BalanceBody> {
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final amount = parseMoney(_amount.text);
    final difference = (amount ?? 0) - widget.before;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyInput(
            key: const ValueKey('balance-amount'),
            controller: _amount,
            label: tr('Balance now'),
            autofocus: true,
            onChanged: () => setState(() {}),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              [
                tr('The app counts {amount}.',
                    {'amount': formatTzs(widget.before)}),
                if (amount != null && widget.checked)
                  difference.abs() < 0.5
                      ? tr('That matches.')
                      : tr('Difference: {amount}',
                          {'amount': signedAmount(difference)}),
                tr('From now on it counts from what you type here.'),
              ].join(' '),
              style: TextStyle(
                  fontSize: 13.5, height: 1.35, color: colors.textSecondary),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: tr('Save'),
            icon: Icons.check_rounded,
            onPressed:
                amount == null ? null : () => Navigator.of(context).pop(amount),
          ),
        ],
      ),
    );
  }
}

/// Adds an account, or changes [account]'s name and number.
Future<MoneyAccount?> editAccount(BuildContext context,
        {MoneyAccount? account}) =>
    showAppSheet<MoneyAccount>(
      context: context,
      title: account == null ? tr('New account') : account.name,
      subtitle: account == null
          ? tr('A safe, a second bank, another till number')
          : null,
      builder: (_) => _AccountBody(account: account),
    );

class _AccountBody extends StatefulWidget {
  final MoneyAccount? account;

  const _AccountBody({this.account});

  @override
  State<_AccountBody> createState() => _AccountBodyState();
}

class _AccountBodyState extends State<_AccountBody> {
  late final _name = TextEditingController(text: widget.account?.customName);
  late final _number = TextEditingController(text: widget.account?.number);
  late AccountKind _kind = widget.account?.kind ?? AccountKind.bank;

  bool get _main => widget.account?.isMain ?? false;

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    final old = widget.account;
    final saved = old == null
        ? MoneyAccount.create(
            name: _name.text, kind: _kind, number: _number.text)
        : old.copyWith(name: _name.text, number: _number.text, kind: _kind);
    await AccountStore.saveAccount(saved);
    navigator.pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_main) ...[
            PillToggle<AccountKind>(
              trackColor: colors.stepperBg,
              options: [
                for (final k in AccountKind.values) PillOption(k, k.label),
              ],
              value: _kind,
              onChanged: (k) => setState(() => _kind = k),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          TextField(
            key: const ValueKey('account-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: shopField(context, tr('Name'),
                widget.account?.defaultName ?? tr('e.g. CRDB, Safe')),
          ),
          if (_kind != AccountKind.cash) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _number,
              keyboardType: TextInputType.phone,
              decoration: shopField(
                  context, tr('Account or phone number'), tr('Optional')),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: widget.account == null ? tr('Add account') : tr('Save'),
            icon: Icons.check_rounded,
            onPressed: _main || _name.text.trim().isNotEmpty ? _save : null,
          ),
        ],
      ),
    );
  }
}

/// A line of an account's history, with its time.
class AccountLineTile extends StatelessWidget {
  final AccountLine line;
  final AccountBook book;
  final VoidCallback? onTap;

  const AccountLineTile({
    super.key,
    required this.line,
    required this.book,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final (icon, color, soft) = lineStyle(colors, line);
    final time = DateFormat('HH:mm').format(line.time);
    final sub = switch (line.kind) {
      LineKind.sales => trn(line.count, '{n} sale', '{n} sales'),
      LineKind.refunds => trn(line.count, '{n} refund', '{n} refunds'),
      LineKind.creditPaid => trn(line.count, '{n} payment', '{n} payments'),
      LineKind.openingFloat => tr('Difference with the day before'),
      LineKind.balance || LineKind.counted => '$time · ${tr('Difference')}',
      LineKind.transferIn ||
      LineKind.transferOut when line.text.isNotEmpty =>
        '$time · ${line.text}',
      _ => time,
    };
    return MenuTile(
      icon: icon,
      title: lineTitle(line, book),
      subtitle: sub,
      value: signedAmount(line.change),
      iconColor: color,
      iconBackground: soft,
      showChevron: false,
      onTap: onTap,
    );
  }
}

/// Offers to take back something written down on the accounts page.
Future<void> deleteAccountEntry(
    BuildContext context, AccountEntry entry) async {
  final expenses = context.read<ExpenseBloc>();
  final yes = await showConfirmSheet(
    context: context,
    title: tr('Delete this entry?'),
    message: entry.kind == EntryKind.balance
        ? tr('The balance is counted again as if you never checked it.')
        : tr(
            '{amount} goes back to where it was. You can bring the entry '
            'back from the recycle bin.',
            {'amount': formatTzs(entry.amount)}),
    actionLabel: tr('Delete'),
  );
  if (!yes) return;
  await AccountStore.deleteEntry(entry);
  // Its fee may have gone with it.
  expenses.add(LoadExpensesEvent());
}
