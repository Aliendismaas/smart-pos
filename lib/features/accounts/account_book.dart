import '../customers/domain/customer.dart';
import '../end_of_day/data/day_book.dart';
import '../expenses/domain/entities/expense.dart';
import '../sales/domain/entities/sale_transaction.dart';
import '../sales/domain/sales_queries.dart';
import 'money_account.dart';

enum LineKind {
  sales,
  refunds,
  creditPaid,
  expense,

  /// Cash in and out written down at End of day.
  drawerIn,
  drawerOut,
  moneyIn,
  moneyOut,
  transferIn,
  transferOut,

  /// The balance was checked: typed in, counted when a day was closed, or
  /// the opening float. What came before no longer matters.
  balance,
  counted,
  openingFloat;

  bool get isCheck =>
      this == balance || this == counted || this == openingFloat;
}

/// Something that changed an account's balance.
class AccountLine {
  final DateTime time;
  final LineKind kind;

  /// Added to the balance (below zero: taken). For a check, the difference
  /// it showed.
  final double change;

  /// An expense's title or a typed reason.
  final String text;

  /// The account on the other side of a transfer.
  final String? otherId;

  /// How many sales or payments are in this line.
  final int count;

  /// Set when it was written down on the accounts page.
  final AccountEntry? entry;

  /// The balance after it.
  final double balance;

  const AccountLine({
    required this.time,
    required this.kind,
    required this.change,
    this.text = '',
    this.otherId,
    this.count = 1,
    this.entry,
    this.balance = 0,
  });
}

/// One day of an account, newest line first.
class AccountDay {
  final DateTime day;
  final List<AccountLine> lines;

  /// The balance when the day ended.
  final double balance;

  const AccountDay(this.day, this.lines, this.balance);
}

class _Event {
  final DateTime time;
  final LineKind kind;

  /// The change, or the balance itself for a check.
  final double value;
  final String text;
  final String? otherId;
  final AccountEntry? entry;
  final int order;

  _Event(this.time, this.kind, this.value, this.order,
      {this.text = '', this.otherId, this.entry});
}

/// How much is in each account, worked out from everything that moved money:
/// sales, refunds, credit payments, expenses (salaries too), the cash drawer
/// and transfers. No balance is stored, so phones can't overwrite each
/// other's.
class AccountBook {
  final List<MoneyAccount> accounts;
  final Map<String, List<AccountLine>> _lines;

  const AccountBook._(this.accounts, this._lines);

  factory AccountBook.compute({
    required List<MoneyAccount> accounts,
    Iterable<SaleTransaction> sales = const [],
    Iterable<SaleMoney> saleMoney = const [],
    Iterable<DebtPayment> debtPayments = const [],
    Iterable<Expense> expenses = const [],
    Iterable<DayRecord> days = const [],
    Iterable<AccountEntry> entries = const [],
  }) {
    final events = {for (final a in accounts) a.id: <_Event>[]};
    var order = 0;
    void add(String? account, DateTime time, LineKind kind, double value,
        {String text = '', String? otherId, AccountEntry? entry}) {
      events[account]?.add(_Event(time, kind, value, order++,
          text: text, otherId: otherId, entry: entry));
    }

    // First, so a day's float comes before anything else that midnight.
    for (final d in days) {
      if (d.openingFloat > 0) {
        add(MoneyAccount.cashId, d.day, LineKind.openingFloat, d.openingFloat);
      }
      for (final m in d.moves) {
        add(
            MoneyAccount.cashId,
            m.time,
            m.isIn ? LineKind.drawerIn : LineKind.drawerOut,
            m.isIn ? m.amount : -m.amount,
            text: m.reason,
            otherId: m.accountId);
        if (m.accountId != null) {
          add(
              m.accountId,
              m.time,
              m.isIn ? LineKind.transferOut : LineKind.transferIn,
              m.isIn ? -m.amount : m.amount,
              otherId: MoneyAccount.cashId);
        }
      }
    }
    for (final s in sales) {
      add(MoneyAccount.idForMethod(s.paymentMethod), s.dateTime,
          s.isReturn ? LineKind.refunds : LineKind.sales, s.totalAmount);
    }
    for (final s in saleMoney) {
      add(MoneyAccount.idForMethod(s.payment), s.at,
          s.isReturn ? LineKind.refunds : LineKind.sales, s.total);
    }
    for (final p in debtPayments) {
      add(MoneyAccount.idForMethod(p.method), p.time, LineKind.creditPaid,
          p.amount);
    }
    for (final e in expenses) {
      add(MoneyAccount.idForExpense(e), e.dateTime, LineKind.expense, -e.amount,
          text: e.title);
    }
    for (final e in entries) {
      switch (e.kind) {
        case EntryKind.moneyIn:
          add(e.accountId, e.time, LineKind.moneyIn, e.amount,
              text: e.note, entry: e);
        case EntryKind.moneyOut:
          add(e.accountId, e.time, LineKind.moneyOut, -e.amount,
              text: e.note, entry: e);
        case EntryKind.transfer:
          add(e.accountId, e.time, LineKind.transferOut, -e.amount,
              text: e.note, otherId: e.toId, entry: e);
          add(e.toId, e.time, LineKind.transferIn, e.amount,
              text: e.note, otherId: e.accountId, entry: e);
        case EntryKind.balance:
          add(e.accountId, e.time, LineKind.balance, e.amount,
              text: e.note, entry: e);
      }
    }
    for (final d in days) {
      final counted = d.close?.counted;
      if (counted != null) {
        add(MoneyAccount.cashId, d.close!.closedAt, LineKind.counted, counted);
      }
    }

    return AccountBook._(accounts, {
      for (final MapEntry(:key, :value) in events.entries) key: _replay(value),
    });
  }

  static List<AccountLine> _replay(List<_Event> events) {
    events.sort((a, b) {
      final byTime = a.time.compareTo(b.time);
      return byTime != 0 ? byTime : a.order - b.order;
    });
    var balance = 0.0;
    final lines = <AccountLine>[];
    for (final e in events) {
      final change = e.kind.isCheck ? e.value - balance : e.value;
      balance += change;
      lines.add(AccountLine(
        time: e.time,
        kind: e.kind,
        change: change,
        text: e.text,
        otherId: e.otherId,
        entry: e.entry,
        balance: balance,
      ));
    }
    return lines;
  }

  List<AccountLine> _of(String id) => _lines[id] ?? const [];

  MoneyAccount? account(String id) =>
      accounts.where((a) => a.id == id).firstOrNull;

  double balance(String id) => _of(id).lastOrNull?.balance ?? 0;

  double get total => accounts.fold(0, (sum, a) => sum + balance(a.id));

  /// Someone has said how much is in it at least once; before that the
  /// balance only counts what the app has seen.
  bool isChecked(String id) => _of(id).any((l) => l.kind.isCheck);

  bool get isEmpty => _lines.values.every((l) => l.isEmpty);

  /// [id]'s days, newest first. A day's sales, refunds and credit payments
  /// are one line each.
  List<AccountDay> days(String id) {
    final byDay = <DateTime, List<AccountLine>>{};
    for (final l in _of(id)) {
      final t = l.time;
      (byDay[DateTime(t.year, t.month, t.day)] ??= []).add(l);
    }
    const merged = {LineKind.sales, LineKind.refunds, LineKind.creditPaid};
    return [
      for (final MapEntry(:key, value: lines)
          in byDay.entries.toList().reversed)
        AccountDay(
          key,
          [
            for (final l in lines.reversed)
              if (!merged.contains(l.kind)) l,
            for (final kind in merged)
              if (lines.any((l) => l.kind == kind))
                _merge(kind, lines.where((l) => l.kind == kind).toList()),
          ],
          lines.last.balance,
        ),
    ];
  }

  static AccountLine _merge(LineKind kind, List<AccountLine> lines) =>
      AccountLine(
        time: lines.last.time,
        kind: kind,
        change: lines.fold(0, (sum, l) => sum + l.change),
        count: lines.length,
        balance: lines.last.balance,
      );

  /// What came into and went out of [id] in [month], without checks.
  ({double moneyIn, double moneyOut}) month(String id, DateTime month) {
    var moneyIn = 0.0, moneyOut = 0.0;
    for (final l in _of(id)) {
      if (l.kind.isCheck ||
          l.time.year != month.year ||
          l.time.month != month.month) {
        continue;
      }
      l.change > 0 ? moneyIn += l.change : moneyOut -= l.change;
    }
    return (moneyIn: moneyIn, moneyOut: moneyOut);
  }
}
