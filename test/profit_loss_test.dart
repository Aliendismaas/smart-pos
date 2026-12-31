import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/end_of_day/presentation/end_of_day_summary.dart';
import 'package:billing_app/features/end_of_day/presentation/pages/end_of_day_page.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/expenses/presentation/expense_types.dart';
import 'package:billing_app/features/expenses/presentation/pages/add_expense_page.dart';
import 'package:billing_app/features/expenses/presentation/pages/expense_list_page.dart';
import 'package:billing_app/features/profit_loss/pages/profit_loss_page.dart';
import 'package:billing_app/features/profit_loss/profit_loss.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_expenses.dart';
import 'support/memory_products.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

final _now = DateTime(2026, 12, 13, 18);

SaleTransaction _sale(
  String id,
  DateTime at, {
  required List<SaleItem> items,
  double discount = 0,
  String method = 'Cash',
}) {
  final lines = items.fold<double>(0, (s, i) => s + i.total);
  return SaleTransaction(
    id: '$id-0000-0000',
    dateTime: at,
    items: items,
    totalAmount: lines - discount,
    discountAmount: discount,
    paymentMethod: method,
  );
}

SaleItem _item(String name, double price, int qty, {double cost = 0}) =>
    SaleItem(
      productId: name,
      productName: name,
      price: price,
      quantity: qty.toDouble(),
      total: price * qty,
      costPrice: cost,
    );

Expense _expense(
  String id,
  String type,
  double amount,
  DateTime at, {
  String? title,
  bool drawer = false,
  bool monthly = false,
  String paidBy = 'Cash',
}) =>
    Expense(
      id: id,
      title: title ?? type,
      description: '',
      amount: amount,
      dateTime: at,
      category: type,
      type: monthly ? 'recurring' : 'unplanned',
      frequency: monthly ? 'monthly' : 'none',
      paidBy: paidBy,
      fromDrawer: drawer,
    );

// December: soap with a cost, a Pay later bag without one; November: rice
// without a cost.
final _sales = [
  _sale('dec1', DateTime(2026, 12, 13, 9),
      items: [_item('Soap', 5000, 2, cost: 3000)]),
  _sale('dec2', DateTime(2026, 12, 5, 12),
      items: [_item('Bag', 4000, 1)], method: SaleTransaction.payLater),
  _sale('nov1', DateTime(2026, 11, 20, 12), items: [_item('Rice', 50000, 1)]),
];

final _expenses = [
  _expense('rent-nov', 'Rent', 200000, DateTime(2026, 11, 1, 9),
      monthly: true, paidBy: 'Bank transfer'),
  _expense('transport', 'Transport', 5000, DateTime(2026, 12, 13, 10),
      drawer: true),
];

class _Repos implements SalesRepository, ShopRepository {
  @override
  Future<List<SaleTransaction>> getAllSales() async => _sales;
  @override
  SalesQueries get queries => ListSales(() => _sales);

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Duka'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// An expense as saved before paid-by, drawer and photo existed (9 fields).
class _LegacyExpense {}

class _LegacyExpenseAdapter extends TypeAdapter<_LegacyExpense> {
  @override
  final int typeId = 4;

  @override
  _LegacyExpense read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, _LegacyExpense obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write('old')
      ..writeByte(1)
      ..write('Shop rent')
      ..writeByte(2)
      ..write('October')
      ..writeByte(3)
      ..write(150000.0)
      ..writeByte(4)
      ..write(DateTime(2026, 10, 1))
      ..writeByte(5)
      ..write('Rent')
      ..writeByte(6)
      ..write('recurring')
      ..writeByte(7)
      ..write('monthly')
      ..writeByte(8)
      ..write(null);
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Scrolls the page down until [finder] is on screen.
Future<void> _see(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
    return;
  }
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find
          .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
          .first);
  await tester.pumpAndSettle();
}

Future<void> _top(WidgetTester tester) async {
  await tester.fling(find.byType(ListView).first, const Offset(0, 3000), 3000);
  await tester.pumpAndSettle();
}

void _clearSnacks(WidgetTester tester) => tester
    .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
    .clearSnackBars();

void main() {
  group('profit and loss', () {
    test('a month: sales, cost, expenses and what is left', () {
      final dec = ProfitLoss.compute(
          sales: _sales, expenses: _expenses, month: DateTime(2026, 12));
      expect(dec.sales, 14000);
      expect(dec.bills, 2);
      expect(dec.costOfItems, 6000);
      expect(dec.grossProfit, 8000);
      expect(dec.expenses, 5000);
      expect(dec.netProfit, 3000);
      expect(dec.margin, closeTo(3000 / 14000, 1e-9));
      expect(dec.onCredit, 4000);
      expect(dec.unitsWithoutCost, 1);
      expect(dec.salesWithoutCost, 4000);
      expect(dec.byType.single.type, 'Transport');

      final nov = ProfitLoss.compute(
          sales: _sales, expenses: _expenses, month: DateTime(2026, 11));
      expect(nov.netProfit, -150000);
      expect(signedTzs(nov.netProfit), '−TZS 150,000');

      final empty = ProfitLoss.compute(
          sales: _sales, expenses: _expenses, month: DateTime(2026, 6));
      expect(empty.margin, isNull);
      expect(empty.netProfit, 0);
    });

    test('a discount lowers what items without a cost sold for', () {
      final pl = ProfitLoss.compute(
        sales: [
          _sale('d', DateTime(2026, 12, 1),
              items: [
                _item('Soap', 1000, 1, cost: 600),
                _item('Bag', 1000, 1),
              ],
              discount: 200),
        ],
        expenses: const [],
        month: DateTime(2026, 12),
      );
      expect(pl.sales, 1800);
      expect(pl.costOfItems, 600);
      expect(pl.salesWithoutCost, 900);
    });

    test('monthly expenses from last month are due until added', () {
      expect(dueThisMonth(_expenses, DateTime(2026, 12, 13)).single.id,
          'rent-nov');
      final paid = [
        ..._expenses,
        _expense('rent-dec', 'Rent', 200000, DateTime(2026, 12, 2)),
      ];
      expect(dueThisMonth(paid, DateTime(2026, 12, 13)), isEmpty);
      // Only last month counts.
      expect(dueThisMonth(_expenses, DateTime(2027, 1, 5)), isEmpty);
    });

    test('end of day: cash expenses from the drawer lower expected cash', () {
      final summary = EndOfDaySummary.compute(_sales, _now, expenses: [
        ..._expenses,
        _expense('chai', 'Tea & snacks', 1500, DateTime(2026, 12, 13, 11),
            drawer: true),
        // Not from the drawer, or another day: left out.
        _expense('net', 'Phone & internet', 9000, DateTime(2026, 12, 13, 12),
            paidBy: 'Mobile Money'),
        _expense('old', 'Transport', 700, DateTime(2026, 12, 12, 12),
            drawer: true),
      ]);
      expect(summary.drawerExpenses, 6500);
      expect(summary.drawerExpenseCount, 2);
      final record = DayRecord(day: _now, openingFloat: 20000);
      expect(summary.expectedCash(record), 20000 + 10000 - 6500);
      expect(endOfDayReport(record: record, summary: summary),
          contains('Expenses from drawer: TZS 6,500'));
    });

    test('expense types: built in, the shop\'s own, and old ones', () async {
      await ExpenseTypes.add('Security guard');
      await ExpenseTypes.add('security GUARD');
      final names = ExpenseTypes.all([
        _expense('x', 'Marketing', 1, _now),
        _expense('y', 'Rent', 1, _now),
      ]).map((t) => t.name).toList();
      expect(names.first, 'Rent');
      expect(names.where((n) => n.toLowerCase() == 'security guard'),
          hasLength(1));
      expect(names.last, 'Marketing');
      expect(ExpenseTypes.iconFor('Marketing'), Icons.campaign_outlined);
      expect(
          ExpenseTypes.iconFor('Something new'), Icons.receipt_long_outlined);
      expect(paidByLabel('Mobile Money'), 'Mobile money');
    });

    test('expenses saved by the old app version still load', () async {
      final dir = await Directory.systemTemp.createTemp('expense_hive');
      Hive.init(dir.path);
      Hive.registerAdapter(_LegacyExpenseAdapter(), override: true);
      final old = await Hive.openBox('expenses');
      await old.put('old', _LegacyExpense());
      await Hive.close();

      Hive.registerAdapter(ExpenseModelAdapter(), override: true);
      var box = await Hive.openBox<ExpenseModel>('expenses');
      final e = box.get('old')!;
      expect(e.title, 'Shop rent');
      expect(e.amount, 150000);
      expect(e.isRecurring, isTrue);
      expect(e.paidBy, 'Cash');
      expect(e.fromDrawer, isFalse);
      expect(e.photoPath, isNull);

      // New fields are stored.
      await box.put(
          'new',
          ExpenseModel.fromEntity(_expense('new', 'Water', 3000, _now,
              drawer: true, paidBy: 'Cash')));
      await Hive.close();
      box = await Hive.openBox<ExpenseModel>('expenses');
      expect(box.get('new')!.fromDrawer, isTrue);
      expect(box.get('new')!.category, 'Water');
      await Hive.close();
      await dir.delete(recursive: true);
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);

    for (final c in layoutCases) {
      testWidgets('profit, loss and expenses work and fit: ${c.name}',
          (tester) async {
        setScreen(tester, c.size, c.scale);
        final repos = _Repos();
        final sales = SalesBloc(
          saveSaleUseCase: SaveSaleUseCase(repos),
          getAllSalesUseCase: GetAllSalesUseCase(repos),
        )..add(LoadDashboardEvent());
        final shop = ShopBloc(
          getShopUseCase: GetShopUseCase(repos),
          updateShopUseCase: UpdateShopUseCase(repos),
        )..add(LoadShopEvent());
        final expenseRepo = MemoryExpenseRepository(_expenses);
        final expenses = memoryExpenseBloc(expenseRepo);
        final customers = CustomersCubit(CustomerStore());
        final dayBox = await tester.runAsync(
            () => Hive.openBox('pl_day_${c.name}', bytes: Uint8List(0)));

        final router = GoRouter(
          initialLocation: '/profit-loss',
          routes: [
            GoRoute(
              path: '/profit-loss',
              builder: (_, __) => ProfitLossPage(now: _now),
            ),
            GoRoute(
              path: '/expenses',
              builder: (_, s) => ExpenseListPage(
                now: _now,
                month: s.uri.queryParameters['month'] == '2026-12'
                    ? DateTime(2026, 12)
                    : null,
              ),
            ),
            GoRoute(
              path: '/expenses/add',
              builder: (_, s) =>
                  AddExpensePage(template: s.extra as Expense?, now: _now),
            ),
            GoRoute(
              path: '/expenses/edit',
              builder: (_, s) =>
                  AddExpensePage(expense: s.extra as Expense?, now: _now),
            ),
            GoRoute(
              path: '/end-of-day',
              builder: (_, __) =>
                  EndOfDayPage(now: _now, store: DayBookStore(dayBox)),
            ),
          ],
        );
        final shot = GlobalKey();
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: sales),
            BlocProvider.value(value: shop),
            BlocProvider.value(value: expenses),
            BlocProvider.value(value: customers),
            BlocProvider(
                create: (_) => InventoryCubit(
                    products: MemoryProductRepository(),
                    store: InventoryStore())),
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

        // December: 14,000 sales − 6,000 cost − 5,000 expenses.
        expect(find.text('Net profit'), findsNWidgets(2));
        expect(find.text('TZS 3,000'), findsNWidgets(2));
        expect(find.text('21%'), findsOneWidget);
        expect(find.text('−TZS 6,000'), findsOneWidget);
        expect(find.text('TZS 8,000'), findsOneWidget);
        expectNoOverflow(tester, 'p&l');
        await screenshot(tester, shot, 'pl_dec_${c.name}');
        await _see(tester, find.text('Sold items without a cost price: 1'));
        await _see(tester, find.text('TZS 4,000 sold on credit'));
        expectNoOverflow(tester, 'p&l notes');
        await screenshot(tester, shot, 'pl_notes_${c.name}');
        await _top(tester);

        // November was a loss.
        await _tap(tester, find.text('December 2026'));
        expect(find.text('Profit & loss for'), findsOneWidget);
        // Future months can't be picked.
        await _tap(tester, find.text('Nov'));
        expect(find.text('Net loss'), findsNWidgets(2));
        expect(find.text('−TZS 150,000'), findsNWidgets(2));
        expectNoOverflow(tester, 'p&l loss');
        await screenshot(tester, shot, 'pl_nov_${c.name}');
        await _tap(tester, find.text('November 2026'));
        await _tap(tester, find.text('Dec'));

        // Expenses for December.
        await _tap(tester, find.byTooltip('See expenses'));
        expect(find.text('Spent'), findsOneWidget);
        expect(find.text('TZS 5,000'), findsWidgets);
        expect(find.text('Due this month'), findsOneWidget);
        expect(find.text('Last month TZS 200,000'), findsOneWidget);
        expectNoOverflow(tester, 'expenses');
        await screenshot(tester, shot, 'pl_expenses_${c.name}');

        // Add this month's rent from last month's.
        await _tap(tester, find.widgetWithText(AppButton, 'Add'));
        expect(find.text('Add expense'), findsOneWidget);
        expect(find.text('200,000'), findsOneWidget);
        expect(find.text('Rent'), findsOneWidget);
        expect(find.text('Bank'), findsOneWidget);
        // Paid by bank: no drawer switch.
        expect(find.text('Taken from the cash drawer'), findsNothing);
        await _tap(tester, find.text('Save expense'));
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(find.text('Due this month'), findsNothing);
        expect(find.text('TZS 205,000'), findsWidgets);

        // A new expense of the shop's own type, paid in cash, not from the
        // drawer.
        await _tap(tester, find.byTooltip('Add expense'));
        await tester.enterText(find.byType(TextField).first, '3500');
        await tester.pumpAndSettle();
        final save = find.widgetWithText(AppButton, 'Save expense');
        expect(tester.widget<AppButton>(save).onPressed, isNull);
        await _tap(tester, find.text('Choose a type'));
        expect(find.text('Spent on'), findsWidgets);
        expectNoOverflow(tester, 'types');
        await screenshot(tester, shot, 'pl_types_${c.name}');
        await _tap(tester, find.text('New type'));
        await tester.enterText(find.byType(TextField).last, 'Guard');
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Add type'));
        expect(find.text('Guard'), findsOneWidget);
        expect(find.text('Taken from the cash drawer'), findsOneWidget);
        await _tap(tester, find.text('Taken from the cash drawer'));
        await tester.enterText(
            find.widgetWithText(TextField, 'Note (e.g. October rent)'),
            'Night guard');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'add expense');
        await screenshot(tester, shot, 'pl_add_${c.name}');
        await _tap(tester, save);
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        final guard =
            expenseRepo.items.values.firstWhere((e) => e.category == 'Guard');
        expect(guard.title, 'Night guard');
        expect(guard.amount, 3500);
        expect(guard.fromDrawer, isFalse);
        expect(guard.dateTime, _now);
        expect(find.text('TZS 208,500'), findsWidgets);

        // Filter by type.
        await _see(tester, find.text('By type'));
        await _see(tester, find.text('Transport').first);
        await _tap(tester, find.text('Transport').first);
        expect(find.text('Transport expenses'), findsOneWidget);
        expect(find.text('Night guard'), findsNothing);
        await _tap(tester, find.text('Show all'));
        expectNoOverflow(tester, 'expenses list');
        await screenshot(tester, shot, 'pl_list_${c.name}');

        // End of day takes the drawer expense off the expected cash:
        // 10,000 cash sales − 5,000 transport.
        router.push('/end-of-day');
        await tester.pumpAndSettle();
        await _see(tester, find.text('Expenses paid from drawer'));
        expect(find.text('−TZS 5,000'), findsOneWidget);
        expectNoOverflow(tester, 'end of day');
        await screenshot(tester, shot, 'pl_eod_${c.name}');
        router.pop();
        await tester.pumpAndSettle();

        // Edit the transport, then delete it.
        await _see(tester, find.textContaining('From drawer'));
        await _tap(tester, find.textContaining('From drawer').first);
        expect(find.text('Cash from the drawer'), findsOneWidget);
        await _tap(tester, find.widgetWithText(AppButton, 'Edit'));
        expect(find.text('Edit expense'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '6000');
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Save changes'));
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(expenseRepo.items['transport']!.amount, 6000);
        expect(expenseRepo.items['transport']!.dateTime,
            DateTime(2026, 12, 13, 10));

        await _see(tester, find.textContaining('From drawer'));
        await _tap(tester, find.textContaining('From drawer').first);
        await _tap(tester, find.widgetWithText(AppButton, 'Delete'));
        expect(find.text('Delete this expense?'), findsOneWidget);
        await _tap(tester, find.widgetWithText(AppButton, 'Delete').last);
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(expenseRepo.items.containsKey('transport'), isFalse);

        // Back on profit & loss: 8,000 gross − 203,500 expenses.
        router.pop();
        await tester.pumpAndSettle();
        await _top(tester);
        expect(find.text('Net loss'), findsNWidgets(2));
        expect(find.text('−TZS 195,500'), findsNWidgets(2));

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await sales.close();
          await shop.close();
          await expenses.close();
          await customers.close();
          await dayBox!.close();
        });
      });
    }
  });
}
