import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/day_box.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/whatsapp.dart';
import 'package:billing_app/features/accounts/account_book.dart';
import 'package:billing_app/features/accounts/account_store.dart';
import 'package:billing_app/features/accounts/money_account.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/end_of_day/presentation/end_of_day_summary.dart';
import 'package:billing_app/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/expenses/domain/usecases/expense_usecases.dart';
import 'package:billing_app/features/expenses/presentation/bloc/expense_bloc.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/profit_loss/profit_loss.dart';
import 'package:billing_app/features/safety/activity_log.dart';
import 'package:billing_app/features/safety/data_export.dart';
import 'package:billing_app/features/safety/recycle_bin.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/features/workers/pages/worker_page.dart';
import 'package:billing_app/features/workers/pay_statement.dart';
import 'package:billing_app/features/workers/work_store.dart';
import 'package:billing_app/features/workers/worker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_products.dart';
import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

final _now = DateTime(2026, 12, 18, 8, 5);
final _dec = DateTime(2026, 12);

Worker _worker(
        {PayKind kind = PayKind.monthly,
        double amount = 310000,
        int leave = 0,
        DateTime? joined,
        DateTime? now,
        String name = 'Neema'}) =>
    Worker.create(
        name: name,
        rate: PayRate(kind, amount),
        leaveDays: leave,
        joinedOn: joined ?? DateTime(2024, 3, 1),
        now: now ?? DateTime(2026, 11, 20));

Attendance _day(Worker w, int month, int day, DayStatus s) =>
    Attendance(workerId: w.id, day: DateTime(2026, month, day), status: s);

Expense _pay(Worker w, double amount,
        {String month = '2026-12',
        bool advance = false,
        String paidBy = 'Cash',
        DateTime? time}) =>
    Expense(
        id: 'pay-$amount-$month',
        title: w.name,
        description: '',
        amount: amount,
        dateTime: time ?? _now,
        category: 'Salary',
        type: 'unplanned',
        frequency: 'none',
        paidBy: paidBy,
        fromDrawer: paidBy == 'Cash',
        workerId: w.id,
        payMonth: month,
        isAdvance: advance);

SaleTransaction _sale(String id, double total, String method,
        {DateTime? time, String? returnOf}) =>
    SaleTransaction(
        id: id,
        dateTime: time ?? _now,
        items: const [],
        totalAmount: total,
        paymentMethod: method,
        returnOfId: returnOf);

class _Sales implements SalesRepository {
  final List<SaleTransaction> sales;

  _Sales([this.sales = const []]);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  setUp(() {
    DayBox.clearMemory();
    StaffStore.clearMemory();
    StaffSession.instance.reset();
    WorkStore.now = () => _now;
  });
  tearDownAll(() => WorkStore.now = DateTime.now);

  group('pay', () {
    PayStatement statement(Worker w, DateTime month,
            {List<Attendance> days = const [],
            List<PayAdjustment> adjustments = const [],
            List<Expense> payments = const []}) =>
        PayStatement.compute(
            worker: w,
            month: month,
            attendance: days,
            adjustments: adjustments,
            payments: payments);

    test('a monthly salary loses the days not worked', () {
      final w = _worker(leave: 1);
      final s = statement(w, DateTime(2026, 11), days: [
        _day(w, 11, 2, DayStatus.present),
        _day(w, 11, 3, DayStatus.half),
        _day(w, 11, 4, DayStatus.absent),
        _day(w, 11, 5, DayStatus.leave),
        _day(w, 11, 6, DayStatus.leave),
        // Someone else's day.
        _day(_worker(), 11, 7, DayStatus.absent),
      ]);
      // Half a day, one absent and the second day of leave: 2.5 of 30.
      expect(s.base, 310000);
      expect(s.unpaidDays, 2.5);
      expect(s.daysOff, (310000 / 30 * 2.5).roundToDouble());
      expect(s.daysWorked, 1.5);
      expect(s.left, s.base - s.daysOff);
    });

    test('a daily wage is for the days worked', () {
      final w = _worker(kind: PayKind.daily, amount: 10000, leave: 1);
      final s = statement(w, _dec, days: [
        _day(w, 12, 1, DayStatus.present),
        _day(w, 12, 2, DayStatus.half),
        _day(w, 12, 3, DayStatus.leave),
        _day(w, 12, 4, DayStatus.leave),
        _day(w, 12, 5, DayStatus.absent),
      ]);
      expect(s.base, 25000);
      expect(s.daysOff, 0);
      expect(s.left, 25000);
    });

    test('what is left goes on to the next month, and too much comes off it',
        () {
      final w = _worker();
      final nov = DateTime(2026, 11);
      final payments = [
        _pay(w, 50000, month: '2026-11', advance: true),
        _pay(w, 200000, month: '2026-11'),
      ];
      expect(statement(w, nov, payments: payments).left, 60000);
      final dec = statement(w, _dec, payments: payments);
      expect(dec.carried, 60000);
      expect(dec.left, 370000);

      final over = statement(w, _dec, payments: [
        ...payments,
        _pay(w, 100000, month: '2026-11', advance: true),
      ]);
      expect(over.carried, -40000);
      expect(over.left, 270000);
    });

    test('a month paid off later is not owed twice', () {
      final w = _worker();
      final nov = DateTime(2026, 11);
      var s = statement(w, nov, payments: [_pay(w, 400000)]);
      expect(s.left, 310000);
      expect(s.owed, 0);
      expect(statementLines(s).last, ('Paid in a later month', -310000.0));
      // December itself is right too.
      s = statement(w, _dec, payments: [_pay(w, 400000)]);
      expect(s.owed, 220000);
      // Part of it.
      s = statement(w, nov, payments: [_pay(w, 100000)]);
      expect(s.owed, 210000);
    });

    test('joining or leaving part way pays for the days in between', () {
      final joined = _worker(joined: DateTime(2026, 12, 12));
      expect(joined.payFrom, _dec);
      expect(statement(joined, _dec).base, 200000);
      expect(statement(joined, DateTime(2026, 11)).left, 0);

      final left = _worker(now: _now).copyWith(leftOn: DateTime(2026, 12, 10));
      final s = statement(left, _dec, days: [
        _day(left, 12, 9, DayStatus.absent),
        // After the last day: doesn't count.
        _day(left, 12, 11, DayStatus.absent),
      ]);
      expect(s.base, 100000);
      expect(s.left, 90000);
      // Nothing more is earned after that.
      expect(statement(left, DateTime(2027, 2)).left, 100000);
    });

    test('years before the app was used are not owed', () {
      final w = _worker(now: _now);
      expect(w.payFrom, _dec);
      expect(statement(w, _dec).left, 310000);
    });

    test('a raise leaves earlier months alone', () {
      final w = _worker()
          .withRate(const PayRate(PayKind.monthly, 620000), DateTime(2026, 12));
      expect(statement(w, DateTime(2026, 11)).base, 310000);
      expect(statement(w, _dec).base, 620000);
      expect(statement(w, _dec).left, 930000);
      expect(Worker.fromMap(w.toMap()), w);
    });

    test('the slip adds up', () {
      final w = _worker(now: _now);
      final s = statement(w, _dec, days: [
        _day(w, 12, 1, DayStatus.absent)
      ], payments: [
        _pay(w, 50000, advance: true),
      ], adjustments: [
        PayAdjustment(
            id: '1',
            workerId: w.id,
            month: '2026-12',
            amount: 20000,
            time: _now),
        PayAdjustment(
            id: '2',
            workerId: w.id,
            month: '2026-12',
            amount: -5000,
            time: _now),
      ]);
      expect(s.left, 310000 - 10000 + 20000 - 5000 - 50000);
      expect(statementLines(s).fold(0.0, (sum, l) => sum + l.$2), s.owed);
      final slip = salarySlip(w, s, shopName: 'Duka Letu');
      expect(slip, startsWith('Duka Letu\nSalary slip · December 2026\nNeema'));
      expect(slip, contains('Advances: −TZS 50,000'));
      expect(slip, endsWith('Left to pay: TZS 265,000'));
    });
  });

  group('clock', () {
    test('in, out and back again', () async {
      final w = _worker();
      await WorkStore.saveWorker(w);
      expect(WorkStore.openDay(w.id), isNull);
      await WorkStore.clockIn(w);
      expect(WorkStore.openDay(w.id)!.inAt, _now);
      // Tapping twice doesn't move the time.
      WorkStore.now = () => _now.add(const Duration(minutes: 3));
      await WorkStore.clockIn(w);
      expect(WorkStore.openDay(w.id)!.inAt, _now);

      WorkStore.now = () => _now.add(const Duration(hours: 9, minutes: 30));
      final out = await WorkStore.clockOut(w);
      expect(out!.worked, const Duration(hours: 9, minutes: 30));
      expect(WorkStore.openDay(w.id), isNull);
      expect(await WorkStore.clockOut(w), isNull);

      await WorkStore.clockIn(w);
      expect(WorkStore.openDay(w.id)!.inAt, _now);
      expect(WorkStore.attendance(), hasLength(1));
    });

    test('a night shift ends on the day it began', () async {
      final w = _worker();
      WorkStore.now = () => DateTime(2026, 12, 18, 18);
      await WorkStore.clockIn(w);
      WorkStore.now = () => DateTime(2026, 12, 19, 2);
      final out = await WorkStore.clockOut(w);
      expect(out!.day, DateTime(2026, 12, 18));
      expect(out.worked, const Duration(hours: 8));
      expect(WorkStore.dayFor(w.id, DateTime(2026, 12, 19)), isNull);
    });

    test('forgetting to clock out does not swallow the next day', () async {
      final w = _worker();
      await WorkStore.clockIn(w);
      WorkStore.now = () => DateTime(2026, 12, 19, 8);
      expect(WorkStore.openDay(w.id), isNull);
      final next = await WorkStore.clockIn(w);
      expect(next.day, DateTime(2026, 12, 19));
      expect(WorkStore.dayFor(w.id, _now)!.worked, isNull);
    });

    test('an absent day has no times', () async {
      final w = _worker();
      await WorkStore.clockIn(w);
      await WorkStore.mark(w, _now, DayStatus.absent, inAt: _now);
      expect(WorkStore.dayFor(w.id, _now)!.inAt, isNull);
      await WorkStore.mark(w, _now, null);
      expect(WorkStore.attendance(), isEmpty);
    });

    test('only the person signed in, when linked', () async {
      final neema = StaffMember.create(
          name: 'Neema', role: StaffRole.cashier, pin: '1234');
      final boss =
          StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '4321');
      await StaffSession.instance.store.save(boss);
      await StaffSession.instance.store.save(neema);
      final w = _worker().copyWith(staffId: neema.id);
      await WorkStore.saveWorker(w);
      StaffSession.instance.signInAs(boss);
      expect(WorkStore.mine, isNull);
      StaffSession.instance.signInAs(neema);
      expect(WorkStore.mine, w);
      expect((await WorkStore.clockIn(w)).byName, 'Neema');
      await WorkStore.saveWorker(w.copyWith(leftOn: DateTime(2026, 12, 1)));
      expect(WorkStore.mine, isNull);
    });
  });

  test('who may open what', () {
    expect(permissionFor('/workers'), Permission.manageAttendance);
    expect(permissionFor('/workers/w1'), Permission.manageAttendance);
    expect(permissionFor('/workers/edit/w1'), Permission.managePay);
    expect(permissionFor('/accounts/bank'), Permission.manageAccounts);
    expect(permissionFor('/account'), Permission.manageAccount);
    expect(permissionFor('/my-attendance'), isNull);
    expect(StaffRole.manager.can(Permission.manageAttendance), isTrue);
    expect(StaffRole.manager.can(Permission.managePay), isFalse);
    expect(StaffRole.manager.can(Permission.manageAccounts), isFalse);
    expect(StaffRole.cashier.can(Permission.manageAttendance), isFalse);
  });

  group('accounts', () {
    const cash = MoneyAccount.cashId;
    const mobile = MoneyAccount.mobileId;
    const bank = MoneyAccount.bankId;
    DateTime at(int day, [int hour = 12]) => DateTime(2026, 12, day, hour);

    AccountEntry entry(EntryKind kind, String from, double amount,
            {String? to, DateTime? time}) =>
        AccountEntry(
            id: '$kind$from$amount',
            kind: kind,
            accountId: from,
            toId: to,
            amount: amount,
            time: time ?? _now);

    Expense expense(double amount, String paidBy,
            {bool drawer = false, String? account, DateTime? time}) =>
        Expense(
            id: 'e$amount$paidBy',
            title: 'Rent',
            description: '',
            amount: amount,
            dateTime: time ?? _now,
            category: 'Rent',
            type: 'unplanned',
            frequency: 'none',
            paidBy: paidBy,
            fromDrawer: drawer,
            accountId: account);

    test('money goes where it was paid', () {
      final book = AccountBook.compute(
        accounts: MoneyAccount.main,
        sales: [
          _sale('1', 10000, 'Cash'),
          _sale('2', 20000, 'Mobile Money'),
          _sale('3', 5000, 'M-Pesa'),
          _sale('4', 40000, 'Card'),
          _sale('5', 8000, 'Bank transfer'),
          _sale('6', 99000, SaleTransaction.payLater),
          _sale('7', -3000, 'Cash', returnOf: '1'),
        ],
        debtPayments: [
          DebtPayment.create(
              customerId: 'c', amount: 1500, method: 'Cash', time: _now),
        ],
        expenses: [
          expense(2000, 'Cash', drawer: true),
          // The owner's own cash.
          expense(7000, 'Cash'),
          expense(6000, 'Mobile Money'),
          expense(100000, 'Bank transfer'),
        ],
      );
      expect(book.balance(cash), 10000 - 3000 + 1500 - 2000);
      expect(book.balance(mobile), 19000);
      expect(book.balance(bank), -52000);
      expect(book.total, 6500 + 19000 - 52000);
      expect(book.isChecked(cash), isFalse);
      final lines = book.days(cash).single.lines;
      expect(lines.map((l) => (l.kind, l.change)), [
        (LineKind.expense, -2000.0),
        (LineKind.sales, 10000.0),
        (LineKind.refunds, -3000.0),
        (LineKind.creditPaid, 1500.0),
      ]);
    });

    test('a checked balance replaces what came before it', () {
      final book = AccountBook.compute(
        accounts: MoneyAccount.main,
        sales: [
          _sale('1', 10000, 'Card', time: at(1)),
          _sale('2', 5000, 'Card', time: at(3)),
        ],
        entries: [entry(EntryKind.balance, bank, 250000, time: at(2))],
      );
      expect(book.balance(bank), 255000);
      expect(book.isChecked(bank), isTrue);
      final check = book.days(bank)[1].lines.single;
      expect(check.kind, LineKind.balance);
      expect(check.change, 240000);
      // Checks aren't money coming in.
      expect(book.month(bank, _dec), (moneyIn: 15000.0, moneyOut: 0.0));
    });

    test('counting the drawer and the opening float correct the cash', () {
      final book = AccountBook.compute(
        accounts: MoneyAccount.main,
        sales: [
          _sale('1', 50000, 'Cash', time: at(1)),
          _sale('2', 8000, 'Cash', time: at(2)),
        ],
        days: [
          DayRecord(
              day: at(1),
              openingFloat: 20000,
              close: DayClose(
                  closedAt: at(1, 20), expected: 70000, counted: 69000)),
          DayRecord(day: at(2), openingFloat: 20000),
        ],
      );
      expect(book.balance(cash), 28000);
      final first = book.days(cash).last;
      expect(first.balance, 69000);
      expect(first.lines.first.kind, LineKind.counted);
      expect(first.lines.first.change, -1000);
    });

    test('a bank deposit from the drawer arrives at the bank', () {
      final day = DayRecord(day: _now, moves: [
        CashMove.create(
            isIn: false,
            amount: 30000,
            reason: 'Bank deposit',
            time: _now,
            accountId: bank),
        CashMove.create(isIn: false, amount: 1000, reason: 'Owner', time: _now),
      ]);
      final again = DayRecord.fromMap(_now, day.toMap());
      final book = AccountBook.compute(
          accounts: MoneyAccount.main,
          sales: [_sale('1', 50000, 'Cash')],
          days: [again]);
      expect(book.balance(cash), 19000);
      expect(book.balance(bank), 30000);
      expect(book.total, 49000);
    });

    test('End of day and the drawer agree', () {
      final safe = MoneyAccount.create(name: 'Safe', kind: AccountKind.cash);
      final w = _worker();
      final sales = [_sale('1', 100000, 'Cash')];
      final expenses = [
        _pay(w, 40000, advance: true),
        expense(500, 'Cash', drawer: true),
      ];
      final moves = [
        entry(EntryKind.transfer, cash, 25000, to: safe.id),
        entry(EntryKind.moneyIn, cash, 5000),
        // Yesterday's.
        entry(EntryKind.moneyOut, cash, 1, time: at(17)),
      ];
      final record = DayRecord(day: _now, openingFloat: 10000);
      final summary = EndOfDaySummary.compute(sales, _now,
          expenses: expenses, moves: moves);
      expect(summary.movedIn, 5000);
      expect(summary.movedOut, 25000);
      final book = AccountBook.compute(
          accounts: [...MoneyAccount.main, safe],
          sales: sales,
          expenses: expenses,
          days: [record],
          entries: moves);
      expect(summary.expectedCash(record), 49500);
      expect(book.balance(cash), 49500);
      expect(book.balance(safe.id), 25000);
    });

    test('a transfer fee is an expense from the same account', () async {
      final saved = MoneyAccount.create(name: 'NMB', kind: AccountKind.bank);
      await AccountStore.saveAccount(saved);
      await AccountStore.saveAccount(
          MoneyAccount.main[1].copyWith(name: 'M-Pesa till'));
      final accounts = AccountStore.accounts();
      expect(accounts.map((a) => a.name),
          ['Cash drawer', 'M-Pesa till', 'Bank', 'NMB']);

      final none = await AccountStore.transfer(accounts[0], saved, 1000);
      expect(none, isNull);
      final fee = await AccountStore.transfer(saved, accounts[1], 50000,
          fee: 1200, time: _now);
      expect(fee!.accountId, saved.id);
      expect(fee.paidBy, 'Bank transfer');
      final book = AccountBook.compute(
          accounts: accounts, expenses: [fee], entries: AccountStore.entries());
      expect(book.balance(saved.id), 1000 - 50000 - 1200);
      expect(book.balance(mobile), 50000);
      expect(book.balance(bank), 0);
      final pl =
          ProfitLoss.compute(sales: const [], expenses: [fee], month: _now);
      expect(pl.byType.single.type, AccountStore.feeType);
    });

    test('money to a deleted account stays gone from the first', () {
      final book = AccountBook.compute(
          accounts: MoneyAccount.main,
          entries: [entry(EntryKind.transfer, cash, 5000, to: 'gone')]);
      expect(book.balance(cash), -5000);
      expect(book.total, -5000);
    });
  });

  group('on a real phone', () {
    late FakeSyncServer server;
    late TestPhone a;
    late TestPhone b;

    setUp(() async {
      server = FakeSyncServer();
      SyncService.client = server.client;
      SyncService.autoSync = false;
      a = await TestPhone.create('cash_a');
      b = await TestPhone.create('cash_b');
      await a.open();
    });
    tearDown(() async {
      await a.destroy();
      await b.destroy();
    });

    Future<void> sync() async {
      final r = await SyncService.performSync();
      expect(r.success, isTrue, reason: r.message);
    }

    PayStatement pay(Worker w) => PayStatement.compute(
        worker: w,
        month: _dec,
        attendance: WorkStore.attendance(),
        adjustments: WorkStore.adjustments(),
        payments: HiveDatabase.expensesBox.values);

    test('two phones see the same days, pay and balances', () async {
      final repo = ExpenseRepositoryImpl();
      final w = _worker(now: _now);
      // Before there is an account, so it goes up with the first upload.
      await WorkStore.saveWorker(w);
      await WorkStore.mark(w, _now, DayStatus.present);
      await DayBookStore().save(DayRecord(day: _now, openingFloat: 5000));
      var r = await SyncService.register(
          serverUrl: 'http://x',
          businessName: 'Duka',
          name: 'Asha',
          email: 'a@b.c',
          password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      await sync();

      await b.open();
      r = await SyncService.connect(
          serverUrl: 'http://x', email: 'a@b.c', password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      expect(WorkStore.workers().single, w);
      expect(WorkStore.attendance().single.status, DayStatus.present);
      expect(DayBookStore().all().single.openingFloat, 5000);

      // Both pay something and B corrects the day.
      await WorkStore.mark(w, _now, DayStatus.absent);
      await repo.saveExpense(_pay(w, 30000, advance: true));
      await WorkStore.adjust(w, _dec, 10000, note: 'Christmas');
      await AccountStore.transfer(
          MoneyAccount.main[0], MoneyAccount.main[2], 70000,
          time: _now);
      await sync();
      await a.open();
      await repo.saveExpense(_pay(w, 100000, paidBy: 'Mobile Money'));
      await sync();

      void check() {
        expect(WorkStore.attendance(), hasLength(1));
        final s = pay(WorkStore.worker(w.id)!);
        expect(s.absent, 1);
        expect(s.advances, 30000);
        expect(s.paid, 100000);
        expect(s.left, 310000 - 10000 + 10000 - 130000);
        final book = AccountBook.compute(
            accounts: AccountStore.accounts(),
            expenses: HiveDatabase.expensesBox.values,
            days: DayBookStore().all(),
            entries: AccountStore.entries());
        expect(book.balance(MoneyAccount.cashId), 5000 - 30000 - 70000);
        expect(book.balance(MoneyAccount.mobileId), -100000);
        expect(book.balance(MoneyAccount.bankId), 70000);
      }

      check();
      await b.open();
      await sync();
      check();
    });

    test('days stay days, and records next to them are not', () async {
      await WorkStore.saveWorker(_worker());
      await AccountStore.setBalance(MoneyAccount.main.last, 1000);
      await DayBookStore().save(DayRecord(day: _now, openingFloat: 1));
      expect(DayBookStore().all(), hasLength(1));
      expect(SyncCollections.byName('day_book')!.snapshot().map((e) => e.key),
          ['2026-12-18']);
      expect(SyncCollections.byName('workers')!.snapshot(), hasLength(1));
      expect(
          SyncCollections.byName('account_entries')!.snapshot(), hasLength(1));
    });

    test('deleting goes through the recycle bin', () async {
      final w = _worker(now: _now);
      await WorkStore.saveWorker(w);
      await WorkStore.mark(w, _now, DayStatus.absent);
      final repo = ExpenseRepositoryImpl();
      await repo.saveExpense(_pay(w, 30000));
      await WorkStore.deleteWorker(w);
      expect(WorkStore.workers(), isEmpty);
      var item = RecycleBin.items().single;
      expect((item.typeLabel, item.name), ('Worker', 'Neema'));
      await RecycleBin.restore(item);
      expect(pay(WorkStore.workers().single).left, 270000);

      // A payment comes back with who it was for.
      await repo.deleteExpense(_pay(w, 30000).id);
      expect(pay(w).left, 300000);
      await RecycleBin.restore(RecycleBin.items().single);
      expect(pay(w).left, 270000);

      await WorkStore.adjust(w, _dec, -5000);
      await WorkStore.deleteAdjustment(WorkStore.adjustments().single);
      expect(pay(w).left, 270000);
      await RecycleBin.restore(RecycleBin.items().single);
      expect(pay(w).left, 265000);

      // A transfer takes its fee along, both ways.
      final fee = await AccountStore.transfer(
          MoneyAccount.main[0], MoneyAccount.main[2], 9000,
          fee: 300);
      await repo.saveExpense(fee!);
      expect(HiveDatabase.expensesBox, hasLength(2));
      await AccountStore.deleteEntry(AccountStore.entries().single);
      expect(HiveDatabase.expensesBox, hasLength(1));
      item = RecycleBin.items().single;
      expect(item.name, 'Cash drawer → Bank');
      await RecycleBin.restore(item);
      expect(AccountStore.entries(), hasLength(1));
      expect(HiveDatabase.expensesBox.get(fee.id)!.fromDrawer, isTrue);
    });

    test('managers do not see deleted salaries', () async {
      await WorkStore.saveWorker(_worker());
      await WorkStore.deleteWorker(WorkStore.workers().single);
      expect(RecycleBin.items(), hasLength(1));
      final boss =
          StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '4321');
      final manager = StaffMember.create(
          name: 'Juma', role: StaffRole.manager, pin: '1234');
      await StaffSession.instance.store.save(boss);
      await StaffSession.instance.store.save(manager);
      StaffSession.instance.signInAs(manager);
      expect(RecycleBin.items(), isEmpty);
      StaffSession.instance.signInAs(boss);
      expect(RecycleBin.items(), hasLength(1));
    });

    test('the activity log tells corrections from everyday marks', () async {
      final w = _worker();
      await WorkStore.saveWorker(w);
      await WorkStore.mark(w, _now, DayStatus.present);
      await WorkStore.clockIn(w);
      expect(ActivityLog.all().map((e) => e.kind), [ActivityKind.workerAdded]);
      await WorkStore.mark(w, _now, DayStatus.absent);
      await WorkStore.mark(w, DateTime(2026, 12, 1), DayStatus.leave);
      final log = ActivityLog.all()
          .where((e) => e.kind == ActivityKind.attendanceChanged)
          .toList();
      expect(log, hasLength(2));
      expect(log.map((e) => e.note).toSet(), {'2026-12-18', '2026-12-01'});

      await WorkStore.saveWorker(
          w.withRate(const PayRate(PayKind.monthly, 400000), _now));
      final raise = ActivityLog.all()
          .firstWhere((e) => e.kind == ActivityKind.workerChanged);
      expect(
          raise.changes.single, (field: 'Pay', from: 310000.0, to: 400000.0));
    });

    test('Excel has the days, the pay and what was moved', () async {
      final w = _worker(now: _now);
      await WorkStore.saveWorker(w);
      await WorkStore.mark(w, _now, DayStatus.present,
          inAt: _now, outAt: _now.add(const Duration(hours: 8, minutes: 30)));
      await AccountStore.transfer(
          MoneyAccount.main[0], MoneyAccount.main[2], 9000,
          time: _now);
      final sheets = {
        for (final s in DataExport.sheets(ExportPeriod.all, now: _now))
          s.name: s,
      };
      expect(sheets['Attendance']!.rows.single.last, 8.5);
      expect(sheets['Workers']!.rows.single.last, 310000);
      expect(sheets['Cash & bank']!.rows.single.take(5),
          [_now, 'Moved', 'Cash drawer', 'Bank', 9000]);
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    late GlobalKey shot;
    late TestPhone phone;

    Future<void> see(WidgetTester tester, Finder f) async {
      if (f.evaluate().isEmpty) {
        await tester.drag(
            find.byType(Scrollable).hitTestable().last, const Offset(0, 5000));
        await tester.pumpAndSettle();
      }
      if (f.evaluate().isEmpty) {
        await tester.scrollUntilVisible(f, 200,
            scrollable: find
                .byWidgetPredicate((w) =>
                    w is Scrollable && w.axisDirection == AxisDirection.down)
                .last);
      }
      await tester.ensureVisible(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await see(tester, f);
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    Finder key(String k) => find.byKey(ValueKey(k));
    Finder field(String k) =>
        find.descendant(of: key(k), matching: find.byType(TextField));

    Future<void> clearSnacks(WidgetTester tester) async {
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars();
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c, String path,
        {List<SaleTransaction> sales = const [],
        Future<void> Function()? before}) async {
      setScreen(tester, c.size, c.scale);
      await tester.runAsync(() async {
        SyncService.autoSync = false;
        phone = await TestPhone.create('cash');
        await phone.open(inMemory: true);
        await before?.call();
      });
      final products = MemoryProductRepository(const []);
      final shopRepo = ShopRepositoryImpl();
      final expenses = ExpenseRepositoryImpl();
      shot = GlobalKey();
      final router = buildAppRouter(
          initialLocation: path, navigatorKey: GlobalKey<NavigatorState>());
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider(
              create: (_) => ProductBloc(
                    getProductsUseCase: GetProductsUseCase(products),
                    addProductUseCase: AddProductUseCase(products),
                    updateProductUseCase: UpdateProductUseCase(products),
                    deleteProductUseCase: DeleteProductUseCase(products),
                  )..add(LoadProducts())),
          BlocProvider(
              create: (_) => SalesBloc(
                    saveSaleUseCase: SaveSaleUseCase(_Sales(sales)),
                    getAllSalesUseCase: GetAllSalesUseCase(_Sales(sales)),
                  )..add(LoadDashboardEvent())),
          BlocProvider(
              create: (_) => ShopBloc(
                    getShopUseCase: GetShopUseCase(shopRepo),
                    updateShopUseCase: UpdateShopUseCase(shopRepo),
                  )..add(LoadShopEvent())),
          BlocProvider(create: (_) => InventoryCubit(products: products)),
          BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
          BlocProvider(
              create: (_) => ExpenseBloc(
                    saveExpenseUseCase: SaveExpenseUseCase(expenses),
                    getAllExpensesUseCase: GetAllExpensesUseCase(expenses),
                    deleteExpenseUseCase: DeleteExpenseUseCase(expenses),
                  )..add(LoadExpensesEvent())),
        ],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(phone.destroy);
    }

    for (final c in layoutCases) {
      testWidgets('attendance and salary: ${c.name}', (tester) async {
        final links = <Uri>[];
        WhatsApp.openLink = (uri) async {
          links.add(uri);
          return true;
        };
        addTearDown(WhatsApp.resetOpenLink);
        await open(tester, c, '/workers');
        expect(find.text('Nobody works here yet'), findsOneWidget);
        expectNoOverflow(tester, 'empty');
        await tap(tester, find.text('Add worker'));
        await tester.enterText(key('worker-name'), 'Neema Mwakalinga');
        await tester.enterText(
            find.widgetWithText(TextField, 'WhatsApp number'), '0712345678');
        await tester.enterText(field('worker-pay'), '310,000');
        await tester.pumpAndSettle();
        expect(
            find.textContaining('takes off TZS 10,000 (1/31'), findsOneWidget);
        expectNoOverflow(tester, 'add worker');
        await screenshot(tester, shot, 'staff_add_${c.name}');
        await tap(tester, find.text('Add worker').last);
        await clearSnacks(tester);

        await tap(tester, find.byTooltip('Add worker'));
        await tester.enterText(key('worker-name'), 'Juma Hassan');
        await tap(tester, find.text('Daily wage'));
        await tester.enterText(field('worker-pay'), '12000');
        await tester.pumpAndSettle();
        await tap(tester, find.text('Add worker').last);
        await clearSnacks(tester);

        final neema =
            WorkStore.workers().firstWhere((w) => w.name.startsWith('Neema'));
        final juma =
            WorkStore.workers().firstWhere((w) => w.name.startsWith('Juma'));
        expect(find.text('0 of 2'), findsOneWidget);
        await tap(tester, key('clock-${neema.id}'));
        expect(find.text('In since 08:05'), findsOneWidget);
        await tap(tester, key('all-present'));
        await see(tester, find.text('2 of 2'));
        expectNoOverflow(tester, 'today');
        await screenshot(tester, shot, 'staff_today_${c.name}');

        // Both were here before they were added. Yesterday Juma stayed away.
        await tester.runAsync(() async {
          for (final w in [neema, juma]) {
            await WorkStore.saveWorker(
                w.copyWith(joinedOn: DateTime(2025, 2, 1)));
          }
        });
        await tester.pumpAndSettle();
        await tap(tester, find.byTooltip('Day before'));
        await tap(tester, key('${juma.id}-absent'));
        expect(WorkStore.dayFor(juma.id, DateTime(2026, 12, 17))!.status,
            DayStatus.absent);

        // Salary: correct a day, give an advance and a bonus, then pay.
        await tap(tester, find.text('Neema Mwakalinga'));
        expect(find.text('TZS 310,000'), findsWidgets);
        expectNoOverflow(tester, 'worker');
        await screenshot(tester, shot, 'staff_worker_${c.name}');
        await tap(tester, key('cal-3'));
        expectNoOverflow(tester, 'day');
        await tap(tester, key('edit-absent'));
        await screenshot(tester, shot, 'staff_day_${c.name}');
        await tap(tester, find.text('Save'));
        await see(tester, key('left-to-pay'));
        expect(tester.widget<Text>(key('left-to-pay')).data, 'TZS 300,000');

        await tap(tester, key('advance'));
        await tester.enterText(field('pay-amount'), '50000');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'advance');
        await screenshot(tester, shot, 'staff_advance_${c.name}');
        await tap(tester, find.text('Pay TZS 50,000'));
        await clearSnacks(tester);
        await tap(tester, key('adjust'));
        await tester.enterText(field('adjust-amount'), '20000');
        await tester.enterText(key('adjust-note'), 'Christmas');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'bonus');
        await screenshot(tester, shot, 'staff_bonus_${c.name}');
        await tap(tester, find.text('Add bonus'));
        await see(tester, key('left-to-pay'));
        expect(tester.widget<Text>(key('left-to-pay')).data, 'TZS 270,000');

        await tap(tester, key('pay-salary'));
        await tap(tester, key('pay-from'));
        expectNoOverflow(tester, 'paid from');
        await tap(tester, find.text('Mobile money'));
        await screenshot(tester, shot, 'staff_pay_${c.name}');
        await tap(tester, find.text('Pay TZS 270,000'));
        await clearSnacks(tester);
        await see(tester, key('left-to-pay'));
        expect(tester.widget<Text>(key('left-to-pay')).data, 'TZS 0');
        final paid = HiveDatabase.expensesBox.values.toList();
        expect(paid.map((e) => (e.amount, e.paidBy, e.isAdvance)).toSet(),
            {(50000.0, 'Cash', true), (270000.0, 'Mobile Money', false)});
        await see(tester, key('share-slip'));
        expectNoOverflow(tester, 'paid');
        await screenshot(tester, shot, 'staff_paid_${c.name}');
        await tap(tester, key('share-slip'));
        expect(links.single.path, '/255712345678');
        expect(links.single.queryParameters['text'],
            contains('Left to pay: TZS 0'));

        // Deleting a payment makes it owed again.
        await tap(tester, find.text('Advance').last);
        await tap(tester, find.text('Delete'));
        await see(tester, key('left-to-pay'));
        expect(tester.widget<Text>(key('left-to-pay')).data, 'TZS 50,000');

        // They leave.
        await tap(tester, find.byTooltip('Edit'));
        await see(tester, key('worker-delete'));
        expectNoOverflow(tester, 'edit worker');
        await screenshot(tester, shot, 'staff_edit_${c.name}');
        await tap(tester, key('worker-left'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tap(tester, find.text('Save changes'));
        expect(WorkStore.worker(neema.id)!.leftOn, DateTime(2026, 12, 18));
        await finish(tester);
      });

      testWidgets('clocking in yourself: ${c.name}', (tester) async {
        late Worker w;
        await open(tester, c, '/my-attendance', before: () async {
          final boss = StaffMember.create(
              name: 'Asha', role: StaffRole.owner, pin: '4321');
          final neema = StaffMember.create(
              name: 'Neema', role: StaffRole.cashier, pin: '1234');
          await StaffSession.instance.store.save(boss);
          await StaffSession.instance.store.save(neema);
          StaffSession.instance.signInAs(neema);
          w = _worker(now: _now).copyWith(staffId: neema.id);
          await WorkStore.saveWorker(w);
          await WorkStore.mark(w, DateTime(2026, 12, 17), DayStatus.present,
              inAt: DateTime(2026, 12, 17, 8),
              outAt: DateTime(2026, 12, 17, 17, 30));
        });
        expect(find.text('Not clocked in'), findsOneWidget);
        await tap(tester, key('clock-me'));
        await clearSnacks(tester);
        expect(find.text('In since 08:05'), findsWidgets);
        expectNoOverflow(tester, 'clocked in');
        await screenshot(tester, shot, 'staff_me_${c.name}');
        WorkStore.now = () => _now.add(const Duration(hours: 9));
        await tap(tester, key('clock-me'));
        expect(find.text('Clocked out. You worked 9 h.'), findsOneWidget);
        await clearSnacks(tester);
        expect(find.text('Done for today'), findsOneWidget);
        await see(tester, find.text('08:00 – 17:30 · 9 h 30 min'));
        expectNoOverflow(tester, 'times');
        // No pay here.
        expect(find.textContaining('TZS'), findsNothing);
        await finish(tester);
      });

      testWidgets('cash and bank: ${c.name}', (tester) async {
        final now = DateTime.now();
        await open(tester, c, '/accounts', sales: [
          _sale('1', 80000, 'Cash',
              time: now.subtract(const Duration(minutes: 5))),
          _sale('2', 45000, 'Mobile Money',
              time: now.subtract(const Duration(minutes: 4))),
        ]);
        expect(find.text('TZS 125,000'), findsOneWidget);
        expect(find.text('How much is in Cash drawer now?'), findsOneWidget);
        expectNoOverflow(tester, 'accounts');
        await screenshot(tester, shot, 'cash_accounts_${c.name}');
        await tap(tester, key('check-first'));
        await tester.enterText(field('balance-amount'), '100000');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'balance');
        await screenshot(tester, shot, 'cash_balance_${c.name}');
        await tap(tester, find.text('Save'));
        await clearSnacks(tester);
        await see(tester, key('accounts-total'));
        expect(tester.widget<Text>(key('accounts-total')).data, 'TZS 145,000');

        await tap(tester, key('move-money'));
        await tester.enterText(field('move-amount'), '60000');
        await tester.enterText(field('move-fee'), '1500');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'move');
        await screenshot(tester, shot, 'cash_move_${c.name}');
        await tap(tester, key('move-save'));
        await clearSnacks(tester);
        await see(tester, key('accounts-total'));
        expect(tester.widget<Text>(key('accounts-total')).data, 'TZS 143,500');
        expect(HiveDatabase.expensesBox.values.single.amount, 1500);

        await tap(tester, key('money-out'));
        await tap(tester, find.text('Owner took money'));
        await tester.enterText(field('move-amount'), '999999');
        await tester.pumpAndSettle();
        expect(find.textContaining('More than the TZS 38,500'), findsOneWidget);
        expectNoOverflow(tester, 'money out');
        await tester.enterText(field('move-amount'), '8500');
        await tester.pumpAndSettle();
        await tap(tester, key('move-save'));
        await clearSnacks(tester);

        // A safe of their own.
        await tap(tester, find.byTooltip('New account'));
        await tap(tester, find.text('Cash').last);
        await tester.enterText(key('account-name'), 'Safe');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'new account');
        await screenshot(tester, shot, 'cash_new_${c.name}');
        await tap(tester, find.text('Add account'));
        await see(tester, find.text('Safe'));
        await screenshot(tester, shot, 'cash_list_${c.name}');

        await tap(tester, key('account-cash'));
        expect(tester.widget<Text>(key('account-balance')).data, 'TZS 30,000');
        await see(tester, find.text('To Bank'));
        expect(find.text('−TZS 60,000'), findsOneWidget);
        expectNoOverflow(tester, 'account');
        await screenshot(tester, shot, 'cash_account_${c.name}');

        // Taking the transfer back takes the fee back.
        await tap(tester, find.text('To Bank'));
        await tap(tester, find.text('Delete'));
        await see(tester, key('account-balance'));
        expect(tester.widget<Text>(key('account-balance')).data, 'TZS 91,500');
        expect(HiveDatabase.expensesBox, isEmpty);
        await finish(tester);
      });
    }

    testWidgets('a salary payment stays one when edited', (tester) async {
      final w = _worker(now: _now);
      await open(tester, layoutCases[1], '/expenses', before: () async {
        await WorkStore.saveWorker(w);
        await ExpenseRepositoryImpl()
            .saveExpense(_pay(w, 30000, time: DateTime.now()));
      });
      await tap(tester, find.text('Neema'));
      expect(find.text('Salary for'), findsOneWidget);
      expect(find.text('December 2026'), findsWidgets);
      await tap(tester, find.text('Edit'));
      expect(find.textContaining('This is a salary payment'), findsOneWidget);
      expect(find.text('Repeats every month'), findsNothing);
      await screenshot(tester, shot, 'staff_expense_edit');
      await tester.enterText(find.byType(TextField).first, '45000');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Save changes'));
      final e = HiveDatabase.expensesBox.values.single;
      expect((e.amount, e.workerId, e.payMonth), (45000.0, w.id, '2026-12'));
      await finish(tester);
    });

    testWidgets('a deposit at End of day reaches the bank', (tester) async {
      await open(tester, layoutCases[1], '/end-of-day');
      await tap(tester, find.text('Cash out'));
      await tap(tester, find.text('Bank deposit'));
      expect(find.text('Added to Bank in Cash & bank'), findsOneWidget);
      await tester.enterText(
          find.byType(TextField).hitTestable().first, '5000');
      await tester.pumpAndSettle();
      await screenshot(tester, shot, 'cash_deposit');
      await tap(tester, find.text('Take cash out'));
      final move = DayBookStore().all().single.moves.single;
      expect((move.amount, move.accountId), (5000.0, MoneyAccount.bankId));
      await finish(tester);
    });

    test('labels in Swahili', () async {
      await L10n.use(AppLanguage.sw);
      addTearDown(() => L10n.use(AppLanguage.en));
      expect(DayStatus.absent.label, 'Hayupo');
      expect(MoneyAccount.main.first.name, 'Droo ya pesa');
      expect(ActivityKind.moneyMoved.label, 'Pesa zimehamishwa');
    });
  });
}
