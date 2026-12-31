import 'dart:io';
import 'dart:ui' as ui;

import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/expenses/domain/repositories/expense_repository.dart';
import 'package:billing_app/features/expenses/domain/usecases/expense_usecases.dart';
import 'package:billing_app/features/expenses/presentation/bloc/expense_bloc.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/sales/presentation/dashboard_summary.dart';
import 'package:billing_app/features/sales/presentation/pages/dashboard_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_products.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

/// To also save screenshots (with real fonts) run:
///   flutter test test/dashboard_page_test.dart --dart-define=SCREENSHOT_DIR=<dir>
const _screenshotDir = String.fromEnvironment('SCREENSHOT_DIR');

class _Repos implements SalesRepository, ExpenseRepository {
  final List<SaleTransaction> sales;
  final List<Expense> expenses;
  _Repos(this.sales, this.expenses);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  Future<List<Expense>> getAllExpenses() async => expenses;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

SaleTransaction _sale(String id, DateTime at, List<(String, int, double)> lines,
    {double discount = 0, String method = 'Cash'}) {
  final items = [
    for (final (name, qty, price) in lines)
      SaleItem(
        productId: name,
        productName: name,
        price: price,
        quantity: qty.toDouble(),
        total: qty * price,
      ),
  ];
  final subtotal = items.fold<double>(0, (s, i) => s + i.total);
  return SaleTransaction(
    id: id,
    dateTime: at,
    items: items,
    totalAmount: subtotal - discount,
    discountAmount: discount,
    paymentMethod: method,
  );
}

Expense _expense(String id, DateTime at, double amount) => Expense(
      id: id,
      title: 'Rent',
      description: '',
      amount: amount,
      dateTime: at,
      category: 'Rent',
      type: 'recurring',
      frequency: 'monthly',
    );

Future<void> _loadRealFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String f) async =>
      ByteData.sublistView(await File('$dir/$f').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(read('roboto-regular.ttf'))
        ..addFont(read('roboto-medium.ttf'))
        ..addFont(read('roboto-bold.ttf'))
        ..addFont(read('roboto-black.ttf')))
      .load();
  await (FontLoader('MaterialIcons')
        ..addFont(read('materialicons-regular.otf')))
      .load();
}

Future<void> _screenshot(
    WidgetTester tester, GlobalKey key, String name) async {
  if (_screenshotDir.isEmpty) return;
  await tester.runAsync(() async {
    final render =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_screenshotDir/$name.png')
        .writeAsBytes(png!.buffer.asUint8List());
  });
}

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 10);
  final earlierThisMonth = DateTime(now.year, now.month, 1, 9);
  final lastMonth = DateTime(now.year, now.month - 1, 15);

  final sales = [
    // The huge amount from the earlier checkout screenshot.
    _sale('a', today, [('Cosmo', 1, 5000000000)]),
    _sale('b', today, [('Nivea Men', 19, 5000), ('Bread', 2, 1500)],
        discount: 9800, method: 'Mobile Money'),
    _sale('c', earlierThisMonth,
        [('Azam Premium Wheat Flour Extra Fine Baking Grade 2kg', 40, 3500)]),
    _sale('d', lastMonth, [('Cosmo', 1, 2000000000)]),
  ];
  final expenses = [
    _expense('e1', today, 25000),
    _expense('e2', earlierThisMonth, 7000000000), // a loss month
  ];

  group('DashboardSummary', () {
    test('adds up the selected month in one pass', () {
      final s = DashboardSummary.compute(
        sales: sales,
        expenses: expenses,
        month: DateTime(now.year, now.month),
        now: today,
      );
      // 5,000,000,000 + (95,000 + 3,000 − 9,800) + 140,000
      expect(s.sales, 5000228200);
      expect(s.saleCount, 3);
      expect(s.unitsSold, 1 + 19 + 2 + 40);
      expect(s.expenses, 7000025000);
      expect(s.net, lessThan(0));
      expect(s.todaySales, 5000088200);
      expect(s.todaySaleCount, 2);
      expect(s.todayExpenses, 25000);
      expect(s.previousMonthSales, 2000000000);
      expect(s.changeVsPreviousPercent, closeTo(150.01, 0.01));
      expect(s.topProducts.first.productName, 'Cosmo');
      // Discount is spread over that sale's lines.
      final nivea =
          s.topProducts.firstWhere((p) => p.productName == 'Nivea Men');
      expect(nivea.totalRevenue, closeTo(95000 * 88200 / 98000, 0.01));
    });

    test('splits sales by payment method', () {
      final s = DashboardSummary.compute(
        sales: sales,
        expenses: expenses,
        month: DateTime(now.year, now.month),
        now: today,
      );
      PaymentSplit find(List<PaymentSplit> l, String m) =>
          l.firstWhere((p) => p.method == m);
      final cash = find(s.monthPayments, PaymentSplit.cash);
      final mobile = find(s.monthPayments, PaymentSplit.mobileMoney);
      expect(cash.amount, 5000140000);
      expect(cash.count, 2);
      expect(mobile.amount, 88200);
      expect(mobile.count, 1);
      expect(cash.amount + mobile.amount, s.sales);
      expect(find(s.todayPayments, PaymentSplit.cash).amount, 5000000000);
      expect(find(s.todayPayments, PaymentSplit.mobileMoney).count, 1);
    });

    test('groups stored payment labels', () {
      expect(PaymentSplit.normalize('Mobile Money'), PaymentSplit.mobileMoney);
      expect(PaymentSplit.normalize('M-Pesa'), PaymentSplit.mobileMoney);
      expect(PaymentSplit.normalize(' cash '), PaymentSplit.cash);
      expect(PaymentSplit.normalize(''), PaymentSplit.cash);
      expect(PaymentSplit.normalize('Card'), 'Card');
    });

    test('previous month only counts its own sales', () {
      final s = DashboardSummary.compute(
        sales: sales,
        expenses: expenses,
        month: DateTime(lastMonth.year, lastMonth.month),
        now: today,
      );
      expect(s.sales, 2000000000);
      expect(s.isCurrentMonth, isFalse);
      expect(s.expenses, 0);
      expect(s.changeVsPreviousPercent, isNull);
    });
  });

  setUpAll(() async {
    if (_screenshotDir.isNotEmpty) await _loadRealFonts();
  });

  final cases = [
    (name: 'small', size: const Size(320, 640), dark: false, scale: 1.0),
    (name: 'phone_light', size: const Size(360, 800), dark: false, scale: 1.0),
    (name: 'phone_dark', size: const Size(360, 800), dark: true, scale: 1.0),
    (name: 'large_text', size: const Size(360, 800), dark: true, scale: 1.3),
  ];

  for (final c in cases) {
    testWidgets('dashboard fits: ${c.name}', (tester) async {
      tester.view
        ..physicalSize = c.size * 3
        ..devicePixelRatio = 3
        ..padding = const FakeViewPadding(top: 24 * 3, bottom: 16 * 3);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = c.scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final repos = _Repos(sales, expenses);
      final salesBloc = SalesBloc(
        saveSaleUseCase: SaveSaleUseCase(repos),
        getAllSalesUseCase: GetAllSalesUseCase(repos),
      );
      final expenseBloc = ExpenseBloc(
        saveExpenseUseCase: SaveExpenseUseCase(repos),
        getAllExpensesUseCase: GetAllExpensesUseCase(repos),
        deleteExpenseUseCase: DeleteExpenseUseCase(repos),
      );

      final shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: salesBloc),
          BlocProvider.value(value: expenseBloc),
          BlocProvider(
              create: (_) =>
                  InventoryCubit(products: MemoryProductRepository([]))),
        ],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: c.dark ? Brightness.dark : Brightness.light,
              fontFamily: _screenshotDir.isEmpty ? null : 'Roboto',
            ),
            home: const DashboardPage(),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      void expectNoOverflow(String where) {
        final error = tester.takeException();
        if (error != null) debugPrint(error.toString());
        expect(error, isNull, reason: 'overflow at $where');
      }

      expectNoOverflow('top');
      expect(find.text('TZS 5,000,228,200'), findsOneWidget);
      await _screenshot(tester, shot, 'dashboard_${c.name}_top');

      // Cash vs mobile money, for the month and for today.
      await tester.scrollUntilVisible(find.text('How customers paid'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text('How customers paid'));
      await tester.pumpAndSettle();
      expect(find.text('Mobile money'), findsOneWidget);
      expect(find.text('TZS 5,000,140,000'), findsOneWidget);
      expect(find.text('2 sales'), findsOneWidget);
      expectNoOverflow('payments');
      await _screenshot(tester, shot, 'dashboard_${c.name}_payments');
      final todaySegment = find.text('Today').last;
      await tester.ensureVisible(todaySegment);
      await tester.pumpAndSettle();
      await tester.tap(todaySegment);
      await tester.pumpAndSettle();
      expect(find.text('TZS 5,000,000,000'), findsWidgets);
      expectNoOverflow('payments today');

      await tester.scrollUntilVisible(find.text('Net profit'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('−TZS 1,999,796,800'), findsOneWidget);
      expectNoOverflow('stats');

      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Daily average'), 200,
          scrollable: list);
      await tester.pumpAndSettle();
      expectNoOverflow('chart');
      await _screenshot(tester, shot, 'dashboard_${c.name}_middle');

      await tester.drag(list, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expectNoOverflow('bottom');
      expect(find.text('Cosmo'), findsOneWidget);
      await _screenshot(tester, shot, 'dashboard_${c.name}_bottom');

      // Going back a month changes every figure, not just the chart.
      await tester.drag(list, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.text('TZS 2,000,000,000'), findsWidgets);
      expect(find.text('Today'), findsNothing);
      expectNoOverflow('previous month');
      await _screenshot(tester, shot, 'dashboard_${c.name}_previous');

      // Month picker.
      await tester.tap(find.text('${const [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December'
      ][lastMonth.month - 1]} ${lastMonth.year}'));
      await tester.pumpAndSettle();
      expectNoOverflow('month picker');
      await _screenshot(tester, shot, 'dashboard_${c.name}_picker');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await salesBloc.close();
        await expenseBloc.close();
      });
    });
  }
}
