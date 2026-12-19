// Attendance, salaries and accounts against a real server:
//   flutter test test/e2e --dart-define=SYNC_E2E_URL=http://127.0.0.1:8077
// Use a throwaway database: it makes an account.
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/features/accounts/account_book.dart';
import 'package:billing_app/features/accounts/account_store.dart';
import 'package:billing_app/features/accounts/money_account.dart';
import 'package:billing_app/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/workers/pay_statement.dart';
import 'package:billing_app/features/workers/work_store.dart';
import 'package:billing_app/features/workers/worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/sync_harness.dart';

const serverUrl = String.fromEnvironment('SYNC_E2E_URL');

void main() {
  test('salaries and accounts through the real server', () async {
    SyncService.client = http.Client();
    SyncService.autoSync = false;
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    final email = 'cash${now.millisecondsSinceEpoch}@example.com';
    final expenses = ExpenseRepositoryImpl();
    final a = await TestPhone.create('cash_a');
    final b = await TestPhone.create('cash_b');
    addTearDown(() async {
      await a.destroy();
      await b.destroy();
    });
    Future<void> sync() async {
      final r = await SyncService.performSync();
      expect(r.success, isTrue, reason: r.message);
      expect(SyncService.pendingCount, 0);
    }

    PayStatement pay(Worker w) => PayStatement.compute(
        worker: w,
        month: month,
        attendance: WorkStore.attendance(),
        adjustments: WorkStore.adjustments(),
        payments: HiveDatabase.expensesBox.values);

    await a.open();
    var r = await SyncService.register(
        serverUrl: serverUrl,
        businessName: 'Pay Duka',
        name: 'Asha',
        email: email,
        password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    final w = Worker.create(
        name: 'Neema',
        rate: PayRate(PayKind.monthly, daysInMonth(now) * 10000),
        joinedOn: DateTime(2020));
    await WorkStore.saveWorker(w);
    await WorkStore.mark(w, now, DayStatus.absent);
    final safe = MoneyAccount.create(name: 'Safe', kind: AccountKind.cash);
    await AccountStore.saveAccount(safe);
    final fee = await AccountStore.transfer(MoneyAccount.main.last, safe, 80000,
        fee: 2000);
    await expenses.saveExpense(fee!);
    await sync();

    await b.open();
    r = await SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    final onB = WorkStore.workers().single;
    expect(onB.toMap(), w.toMap());
    expect(pay(onB).absent, 1);
    await WorkStore.mark(onB, now, DayStatus.half);
    await WorkStore.adjust(onB, month, -1000, note: 'Glass');
    await expenses.saveExpense(Expense(
        id: 'adv-${now.millisecondsSinceEpoch}',
        title: onB.name,
        description: '',
        amount: 50000,
        dateTime: now,
        category: 'Salary',
        type: 'unplanned',
        frequency: 'none',
        paidBy: 'Cash',
        accountId: safe.id,
        workerId: onB.id,
        payMonth: monthKey(month),
        isAdvance: true));
    await sync();

    await a.open();
    await sync();
    final s = pay(WorkStore.workers().single);
    expect((s.absent, s.half, s.advances, s.takenOff), (0, 1, 50000, 1000));
    expect(s.left, daysInMonth(now) * 10000 - 5000 - 1000 - 50000);
    final book = AccountBook.compute(
        accounts: AccountStore.accounts(),
        expenses: HiveDatabase.expensesBox.values,
        entries: AccountStore.entries());
    expect(book.balance(safe.id), 30000);
    expect(book.balance(MoneyAccount.bankId), -82000);
  }, skip: serverUrl.isEmpty ? 'Set SYNC_E2E_URL to run' : false);
}
