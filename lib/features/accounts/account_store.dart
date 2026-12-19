import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/day_box.dart';
import '../../core/data/hive_database.dart';
import '../../core/services/sync_service.dart';
import '../../core/sync/sync_collections.dart';
import '../expenses/domain/entities/expense.dart';
import '../safety/activity_log.dart';
import '../safety/recycle_bin.dart';
import '../staff/staff.dart';
import 'money_account.dart';

/// Money accounts (`b:`) and what was moved by hand (`x:`), as maps in the
/// `day_book` box and synced.
abstract final class AccountStore {
  static const feeType = 'Bank & mobile fees';

  /// Anything here changed, on this phone or another.
  static Listenable get changes => DayBox.changes;

  /// The three main accounts, then the shop's own by name.
  static List<MoneyAccount> accounts() {
    final saved = {
      for (final m in DayBox.all('b:')) '${m['id']}': MoneyAccount.fromMap(m),
    };
    final own = saved.values.where((a) => !a.isMain).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return [
      for (final a in MoneyAccount.main)
        a.copyWith(name: saved[a.id]?.customName, number: saved[a.id]?.number),
      ...own,
    ];
  }

  static Future<void> saveAccount(MoneyAccount a) async {
    await DayBox.put('b:${a.id}', a.toMap());
  }

  /// Only the shop's own accounts. What was moved to and from it stays, so
  /// the other accounts don't change.
  static Future<void> deleteAccount(MoneyAccount a) async {
    if (a.isMain) return;
    if (DayBox.saves) {
      await RecycleBin.put(
          collection: 'accounts', itemId: a.id, data: a.toMap(), name: a.name);
    }
    await DayBox.remove('b:${a.id}');
  }

  /// Newest first.
  static List<AccountEntry> entries() =>
      DayBox.all('x:').map(AccountEntry.fromMap).nonNulls.toList()
        ..sort((a, b) => b.time.compareTo(a.time));

  static Future<AccountEntry> moneyIn(MoneyAccount account, double amount,
          {String note = '', DateTime? time}) =>
      _add(_entry(EntryKind.moneyIn, account.id, amount, note, time: time),
          ActivityKind.moneyIn, account.name);

  static Future<AccountEntry> moneyOut(MoneyAccount account, double amount,
          {String note = '', DateTime? time}) =>
      _add(_entry(EntryKind.moneyOut, account.id, amount, note, time: time),
          ActivityKind.moneyOut, account.name);

  /// Moves money between accounts. What the bank or network charged for it
  /// comes back as an expense to save.
  static Future<Expense?> transfer(
    MoneyAccount from,
    MoneyAccount to,
    double amount, {
    double fee = 0,
    String note = '',
    DateTime? time,
  }) async {
    final e = await _add(
        _entry(EntryKind.transfer, from.id, amount, note,
            to: to.id, time: time),
        ActivityKind.moneyMoved,
        '${from.name} → ${to.name}');
    if (fee <= 0) return null;
    return Expense(
      id: e.feeId,
      title: feeType,
      description: '',
      amount: fee,
      dateTime: e.time,
      category: feeType,
      type: 'unplanned',
      frequency: 'none',
      paidBy: from.kind.paidBy,
      fromDrawer: from.id == MoneyAccount.cashId,
      accountId: from.isMain ? null : from.id,
    );
  }

  /// [account] holds [amount] now; [before] is what the app thought.
  static Future<void> setBalance(MoneyAccount account, double amount,
      {double? before, String note = '', DateTime? time}) async {
    final e = _entry(EntryKind.balance, account.id, amount, note, time: time);
    await DayBox.put('x:${e.id}', e.toMap());
    await ActivityLog.add(ActivityKind.balanceSet,
        subject: account.name,
        changes: [(field: 'Balance', from: before, to: amount)],
        note: e.note);
  }

  static AccountEntry _entry(
          EntryKind kind, String account, double amount, String note,
          {String? to, DateTime? time}) =>
      AccountEntry(
        id: const Uuid().v4(),
        kind: kind,
        accountId: account,
        toId: to,
        amount: amount,
        time: time ?? DateTime.now(),
        note: note.trim(),
        byName: StaffSession.instance.current?.name ?? '',
      );

  static Future<AccountEntry> _add(
      AccountEntry e, ActivityKind kind, String subject) async {
    await DayBox.put('x:${e.id}', e.toMap());
    await ActivityLog.add(kind,
        subject: subject, amount: e.amount, note: e.note);
    return e;
  }

  /// Takes back [e], with the fee that was paid for it. Expenses have to be
  /// loaded again after.
  static Future<void> deleteEntry(AccountEntry e) async {
    if (DayBox.saves) {
      final names = {for (final a in accounts()) a.id: a.name};
      final parent = await RecycleBin.put(
        collection: 'account_entries',
        itemId: e.id,
        data: e.toMap(),
        name: [
          names[e.accountId] ?? '',
          if (e.toId != null) names[e.toId] ?? '',
        ].join(' → '),
        amount: e.amount,
      );
      if (Hive.isBoxOpen(HiveDatabase.expensesBoxName)) {
        final fee = HiveDatabase.expensesBox.get(e.feeId);
        if (fee != null) {
          await RecycleBin.put(
              collection: 'expenses',
              itemId: fee.id,
              data: expenseToSync(fee),
              name: fee.title,
              amount: fee.amount,
              parentId: parent);
          await HiveDatabase.expensesBox.delete(fee.id);
          await SyncService.remove('expenses', fee.id);
        }
      }
    }
    await DayBox.remove('x:${e.id}');
  }
}
