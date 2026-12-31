import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/printer_helper.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/sales/presentation/dashboard_summary.dart';
import 'package:billing_app/features/sales/presentation/pages/receipt_page.dart';
import 'package:billing_app/features/sales/presentation/pages/sales_page.dart';
import 'package:billing_app/features/sales/presentation/sales_overview.dart';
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

import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Repos implements ProductRepository, SalesRepository, ShopRepository {
  final List<SaleTransaction> sales;

  _Repos(this.sales);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Corner Store', phoneNumber: '0700 000 000'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// A printer that is never there.
class _NoPrinter implements PrinterHelper {
  @override
  Future<bool> ensureConnected(String? savedMac) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

// Wednesday afternoon.
final _now = DateTime(2026, 12, 9, 15);

SaleItem _item(String name, double price, int qty) => SaleItem(
    productId: name,
    productName: name,
    price: price,
    quantity: qty.toDouble(),
    total: price * qty);

final _sales = [
  SaleTransaction(
    id: 'a1b2c3d4-0001',
    dateTime: DateTime(2026, 12, 9, 14, 32),
    items: [_item('Sprite', 1000, 2)],
    totalAmount: 2000,
  ),
  SaleTransaction(
    id: 'b2c3d4e5-0002',
    dateTime: DateTime(2026, 12, 9, 9, 5),
    items: [
      _item('Azam Premium Wheat Flour Extra Fine Baking Grade 2kg', 125000, 1),
      _item('Cocacola', 700, 3),
    ],
    totalAmount: 127000,
    discountAmount: 100,
    paymentMethod: 'Mobile Money',
  ),
  SaleTransaction(
    id: 'c3d4e5f6-0003',
    dateTime: DateTime(2026, 12, 8, 18),
    items: [_item('Cosmo', 5000000000, 1)],
    totalAmount: 5000000000,
    paymentMethod: 'Card',
  ),
  SaleTransaction(
    id: 'd4e5f6a7-0004',
    dateTime: DateTime(2026, 12, 7, 10),
    items: [_item('Mchele Kilo 1', 3000, 2)],
    totalAmount: 6000,
    paymentMethod: 'Bank transfer',
  ),
  SaleTransaction(
    id: 'e5f6a7b8-0005',
    dateTime: DateTime(2026, 11, 20, 12),
    items: [_item('Sprite', 1000, 1)],
    totalAmount: 1000,
  ),
  SaleTransaction(
    id: 'f6a7b8c9-0006',
    dateTime: DateTime(2025, 3, 2, 8),
    items: [_item('Soda', 800, 1)],
    totalAmount: 800,
  ),
];

Future<(SalesBloc, BillingBloc, ShopBloc, GoRouter)> _pump(
  WidgetTester tester,
  GlobalKey shot,
  List<SaleTransaction> sales,
  ({String name, Size size, bool dark, double scale}) c,
) async {
  setScreen(tester, c.size, c.scale);
  final repos = _Repos(sales);
  final salesBloc = SalesBloc(
    saveSaleUseCase: SaveSaleUseCase(repos),
    getAllSalesUseCase: GetAllSalesUseCase(repos),
  );
  final billing = BillingBloc(
    getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repos),
    saveSaleUseCase: SaveSaleUseCase(repos),
    adjustStockUseCase: AdjustStockUseCase(repos),
    printer: _NoPrinter(),
  );
  final shop = ShopBloc(
    getShopUseCase: GetShopUseCase(repos),
    updateShopUseCase: UpdateShopUseCase(repos),
  )..add(LoadShopEvent());

  final router = GoRouter(
    initialLocation: '/sales',
    routes: [
      GoRoute(path: '/sales', builder: (_, __) => SalesPage(now: _now)),
      GoRoute(
        path: '/sales/receipt/:id',
        builder: (_, state) => ReceiptPage(
          saleId: state.pathParameters['id']!,
          sale: state.extra as SaleTransaction?,
        ),
      ),
      GoRoute(
        path: '/scan',
        builder: (_, __) => const Scaffold(body: Text('Scan page')),
      ),
    ],
  );
  await tester.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: salesBloc),
      BlocProvider.value(value: billing),
      BlocProvider.value(value: shop),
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
  return (salesBloc, billing, shop, router);
}

Future<void> _dispose(WidgetTester tester, List<BlocBase> blocs) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async {
    for (final b in blocs) {
      await b.close();
    }
  });
}

/// Scrolls until [finder] is built, then checks there is exactly one.
Future<void> _see(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first);
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Scrolls the page back to the top (the list builds lazily).
Future<void> _toTop(WidgetTester tester) async {
  await tester.fling(find.byType(ListView).first, const Offset(0, 3000), 3000);
  await tester.pumpAndSettle();
}

void main() {
  group('sales periods', () {
    test('ranges follow the calendar', () {
      expect(
          SalesPeriod.thisWeek.contains(DateTime(2026, 12, 7), _now), isTrue);
      expect(SalesPeriod.thisWeek.contains(DateTime(2026, 12, 6, 23), _now),
          isFalse);
      expect(SalesPeriod.yesterday.contains(DateTime(2026, 12, 8, 18), _now),
          isTrue);
      expect(
          SalesPeriod.yesterday.contains(DateTime(2026, 12, 9), _now), isFalse);
      expect(
          SalesPeriod.lastMonth.contains(DateTime(2026, 11, 30), _now), isTrue);
      // January's "last month" is December of the year before.
      expect(
          SalesPeriod.lastMonth
              .contains(DateTime(2025, 12, 31), DateTime(2026, 1, 5)),
          isTrue);
      expect(SalesPeriod.allTime.contains(DateTime(2001), _now), isTrue);
    });

    test('collected, orders, items and payment split', () {
      final o = SalesOverview.compute(
          sales: _sales, period: SalesPeriod.today, now: _now);
      expect(o.collected, 129000);
      expect(o.orders, 2);
      expect(o.items, 6);
      expect(o.averageBill, 64500);
      expect(o.payments.map((p) => (p.method, p.amount, p.count)), [
        (PaymentSplit.cash, 2000, 1),
        (PaymentSplit.mobileMoney, 127000, 1),
      ]);
      expect(o.days.single.sales.map((s) => s.id),
          ['a1b2c3d4-0001', 'b2c3d4e5-0002']);
    });

    test('filters narrow the list but not what was collected', () {
      final o = SalesOverview.compute(
          sales: _sales,
          period: SalesPeriod.today,
          method: PaymentSplit.mobileMoney,
          now: _now);
      expect(o.collected, 129000);
      expect(o.shownCount, 1);

      final byNumber = SalesOverview.compute(
          sales: _sales, period: SalesPeriod.today, query: '#a1b2', now: _now);
      expect(byNumber.days.single.sales.single.id, 'a1b2c3d4-0001');

      final elsewhere = SalesOverview.compute(
          sales: _sales, period: SalesPeriod.today, query: 'sprite', now: _now);
      expect(elsewhere.shownCount, 1);
      expect(elsewhere.matchesOutsidePeriod, 1);
    });

    test('days are grouped and labelled', () {
      final o = SalesOverview.compute(
          sales: _sales, period: SalesPeriod.allTime, now: _now);
      expect(o.days.map((d) => d.label(_now)), [
        'Today',
        'Yesterday',
        'Mon, 7 Dec',
        'Fri, 20 Nov',
        'Sun, 2 Mar 2025',
      ]);
      expect(o.days.first.total, 129000);
    });
  });

  group('screens', () {
    setUpAll(() async {
      await loadAppFonts();
      await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    });

    for (final c in layoutCases) {
      testWidgets('sales tab and receipt work and fit: ${c.name}',
          (tester) async {
        final shot = GlobalKey();
        final (sales, billing, shop, _) = await _pump(tester, shot, _sales, c);
        expectNoOverflow(tester, 'sales');

        // Today.
        expect(find.text('Collected'), findsOneWidget);
        expect(find.text('TZS 129,000'), findsWidgets);
        expect(find.text('Sprite'), findsOneWidget);
        expect(find.text('Cosmo'), findsNothing);
        await screenshot(tester, shot, 'sales_today_${c.name}');

        // Payment filter.
        await tester.tap(find.text('Mobile money').first);
        await tester.pumpAndSettle();
        expect(find.text('Sprite'), findsNothing);
        expect(find.textContaining('Cocacola'), findsOneWidget);
        await tester.tap(find.text('Mobile money').first);
        await tester.pumpAndSettle();
        expect(find.text('Sprite'), findsOneWidget);

        // Search finds older sales and offers to look there.
        await tester.enterText(find.byType(TextField), 'cosmo');
        await tester.pumpAndSettle();
        expect(find.text('Nothing matches'), findsOneWidget);
        expect(find.text('1 matching sale in other periods.'), findsOneWidget);
        expectNoOverflow(tester, 'nothing matches');
        await _tap(tester, find.text('Search all time'));
        expect(find.text('Cosmo'), findsOneWidget);
        await _toTop(tester);
        expect(find.text('All time'), findsOneWidget);
        await tester.tap(find.byTooltip('Clear search'));
        await tester.pumpAndSettle();

        // All time, grouped by day.
        await _see(tester, find.text('Yesterday'));
        await screenshot(tester, shot, 'sales_all_${c.name}');
        await _tap(tester, find.text('Sun, 2 Mar 2025'));

        // Period picker.
        await _toTop(tester);
        await tester.tap(find.text('All time'));
        await tester.pumpAndSettle();
        expect(find.text('Show sales for'), findsOneWidget);
        expectNoOverflow(tester, 'period sheet');
        await screenshot(tester, shot, 'sales_periods_${c.name}');
        await tester.tap(find.text('This week'));
        await tester.pumpAndSettle();
        await _see(tester, find.text('Mchele Kilo 1'));
        expect(find.text('Fri, 20 Nov'), findsNothing);

        // Receipt.
        await _tap(tester, find.textContaining('Azam Premium'));
        expect(find.text('Receipt'), findsOneWidget);
        expect(find.text('#B2C3D4E5'), findsOneWidget);
        expect(find.text('Paid · Mobile money'), findsOneWidget);
        expect(find.text('- TZS 100'), findsOneWidget);
        expect(find.text('3×'), findsOneWidget);
        expectNoOverflow(tester, 'receipt');
        await screenshot(tester, shot, 'receipt_${c.name}');

        await tester.tap(find.text('Reprint'));
        await tester.pumpAndSettle();
        expect(find.text('No printer set up. Connect one in Settings.'),
            findsOneWidget);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Transactions'), findsOneWidget);

        await _dispose(tester, [sales, billing, shop]);
      });
    }

    testWidgets('empty states', (tester) async {
      final shot = GlobalKey();
      var (sales, billing, shop, router) =
          await _pump(tester, shot, const [], layoutCases.first);
      expect(find.text('No sales yet'), findsOneWidget);
      await _tap(tester, find.text('New sale'));
      expect(find.text('Scan page'), findsOneWidget);
      await _dispose(tester, [sales, billing, shop]);

      // Only older sales: today is empty but they're one tap away.
      (sales, billing, shop, router) =
          await _pump(tester, shot, [_sales[4]], layoutCases.first);
      expect(find.text('No sales today'), findsOneWidget);
      expectNoOverflow(tester, 'no sales today');
      await _tap(tester, find.text('Show all sales'));
      expect(find.text('Fri, 20 Nov'), findsOneWidget);

      // A receipt link for a sale that isn't on the phone.
      router.push('/sales/receipt/missing');
      await tester.pumpAndSettle();
      expect(find.text('Receipt not found'), findsOneWidget);
      await _dispose(tester, [sales, billing, shop]);
    });
  });
}
