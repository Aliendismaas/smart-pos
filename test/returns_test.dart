import 'dart:io';

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/printer_helper.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/end_of_day/presentation/end_of_day_summary.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/profit_loss/profit_loss.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/sales/data/sale_return_service.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/sale_returns.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/sales/presentation/dashboard_summary.dart';
import 'package:billing_app/features/sales/presentation/pages/receipt_page.dart';
import 'package:billing_app/features/sales/presentation/pages/return_page.dart';
import 'package:billing_app/features/sales/presentation/sales_overview.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';

import 'support/memory_products.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

/// Sales kept in a list, in place of the Hive box.
class _MemorySales implements SalesRepository, ShopRepository {
  final List<SaleTransaction> sales;

  _MemorySales(this.sales);

  @override
  Future<void> saveSale(SaleTransaction transaction) async =>
      sales.add(transaction);

  @override
  Future<List<SaleTransaction>> getAllSales() async => List.of(sales);

  @override

  SalesQueries get queries => ListSales(() => List.of(sales));

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Corner Store'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _NoPrinter implements PrinterHelper {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

SaleItem _item(String id, double price, int qty, {double cost = 0}) => SaleItem(
      productId: id,
      productName: id,
      price: price,
      quantity: qty.toDouble(),
      total: price * qty,
      costPrice: cost,
    );

final _day = DateTime(2026, 12, 17);

/// 2 sugar at 3,500 and 3 soda at 1,000 = 10,000, with 1,000 off.
final _sale = SaleTransaction(
  id: 'aaaa1111-sale',
  dateTime: DateTime(2026, 12, 17, 9),
  items: [
    _item('Sugar', 3500, 2, cost: 3000),
    _item('Soda', 1000, 3, cost: 600),
  ],
  totalAmount: 9000,
  discountAmount: 1000,
);

final _creditSale = SaleTransaction(
  id: 'bbbb2222-credit',
  dateTime: DateTime(2026, 12, 17, 10),
  items: [_item('Sugar', 3500, 2, cost: 3000)],
  totalAmount: 7000,
  paymentMethod: SaleTransaction.payLater,
  customerId: 'c1',
  customerName: 'Mama Asha',
);

/// Scrolls the page until [finder] is on screen.
Future<void> _show(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 150,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

void main() {
  group('working out a return', () {
    test('shares the discount out and caps at what is left', () {
      final r = SaleReturns.build(
        sale: _sale,
        quantities: {0: 1},
        refundMethod: 'Cash',
        all: [_sale],
        note: 'Damaged or faulty',
        now: _day,
        id: 'r1',
      )!;
      // 3,500 of 10,000 was 35% of the lines; 35% of 9,000 paid.
      expect(r.totalAmount, -3150);
      expect(r.discountAmount, -350);
      expect(r.subtotal, -3500);
      expect(r.items.single.quantity, -1);
      expect(r.items.single.costPrice, 3000);
      expect(r.isReturn, isTrue);
      expect(r.returnOfId, _sale.id);
      expect(r.returnOfReceipt, _sale.receiptNumber);
      expect(r.returnNote, 'Damaged or faulty');

      final all = [_sale, r];
      expect(SaleReturns.returnedPerLine(_sale, all), [1, 0]);
      expect(SaleReturns.leftPerLine(_sale, all), [1, 3]);
      expect(SaleReturns.status(_sale, all), ReturnStatus.partly);
      expect(SaleReturns.refunded(_sale, all), 3150);

      // Asking for more than is left returns only what is left, and the
      // last return gives back exactly what is left of what was paid.
      final rest = SaleReturns.build(
        sale: _sale,
        quantities: {0: 5, 1: 9},
        refundMethod: 'Cash',
        all: all,
        id: 'r2',
      )!;
      expect(rest.items.map((i) => i.quantity), [-1, -3]);
      expect(rest.totalAmount, -(9000 - 3150));
      expect(SaleReturns.status(_sale, [...all, rest]), ReturnStatus.fully);
      expect(SaleReturns.refunded(_sale, [...all, rest]), 9000);
      expect(
        SaleReturns.build(
            sale: _sale,
            quantities: {0: 1},
            refundMethod: 'Cash',
            all: [...all, rest]),
        isNull,
      );
    });

    test('returns themselves can\'t be returned', () {
      final r = SaleReturns.build(
          sale: _sale, quantities: {1: 1}, refundMethod: 'Cash', all: [])!;
      expect(
        SaleReturns.build(
            sale: r, quantities: {0: 1}, refundMethod: 'Cash', all: [r]),
        isNull,
      );
      expect(SaleReturns.refundFor(_sale, {1: 2}, [_sale]), 1800);
      expect(SaleReturns.refundFor(_sale, {}, [_sale]), 0);
    });
  });

  group('recording a return', () {
    late _MemorySales sales;
    late MemoryProductRepository products;
    late InventoryStore inventory;
    late SaleReturnService service;

    setUp(() {
      sales = _MemorySales([_sale, _creditSale]);
      products = MemoryProductRepository([
        const Product(
            id: 'Sugar',
            name: 'Sugar',
            barcode: '1',
            price: 3500,
            stock: 5,
            trackStock: true),
        const Product(
            id: 'Soda',
            name: 'Soda',
            barcode: '2',
            price: 1000,
            stock: 10,
            trackStock: true),
      ]);
      inventory = InventoryStore();
      service = SaleReturnService(
          sales: sales, products: products, inventory: inventory);
    });

    test('puts items back in stock', () async {
      final r = await service.record(
        sale: _sale,
        quantities: {0: 1, 1: 2},
        refundMethod: 'Cash',
        backInStock: true,
        servedByName: 'Neema',
      );
      expect(sales.sales.last, r);
      expect(r.servedByName, 'Neema');
      expect(products.items['Sugar']!.stock, 6);
      expect(products.items['Soda']!.stock, 12);
      expect(inventory.moves(), isEmpty);
    });

    test('writes off items that can\'t be sold again', () async {
      await service.record(
        sale: _sale,
        quantities: {0: 1},
        refundMethod: 'Cash',
        backInStock: false,
      );
      expect(products.items['Sugar']!.stock, 5, reason: 'unchanged');
      final move = inventory.moves().single;
      expect(move.kind, StockMoveKind.damaged);
      expect(move.quantity, -1);
      expect(move.value, 3000);
      expect(move.note, contains(_sale.receiptNumber));
    });

    test('refuses what can\'t be done', () async {
      await expectLater(
        service.record(
            sale: _sale,
            quantities: {0: 1},
            refundMethod: SaleTransaction.payLater,
            backInStock: true),
        throwsA(isA<ReturnException>()),
        reason: 'no customer to owe less',
      );
      await service.record(
          sale: _sale,
          quantities: {0: 2, 1: 3},
          refundMethod: 'Cash',
          backInStock: true);
      await expectLater(
        service.record(
            sale: _sale,
            quantities: {0: 1},
            refundMethod: 'Cash',
            backInStock: true),
        throwsA(isA<ReturnException>()),
        reason: 'everything is back already',
      );
    });
  });

  group('reports', () {
    final cashReturn = SaleReturns.build(
      sale: _sale,
      quantities: {0: 1},
      refundMethod: 'Cash',
      all: [_sale],
      now: DateTime(2026, 12, 17, 11),
      id: 'r-cash',
    )!;
    final debtReturn = SaleReturns.build(
      sale: _creditSale,
      quantities: {0: 1},
      refundMethod: SaleTransaction.payLater,
      all: [_creditSale],
      now: DateTime(2026, 12, 17, 12),
      id: 'r-debt',
    )!;
    final all = [_sale, _creditSale, cashReturn, debtReturn];

    test('end of day: refunds come out of sales and the drawer', () {
      final s = EndOfDaySummary.compute(all, _day);
      expect(s.orders, 2);
      expect(s.netSales, 9000 + 7000 - 3150 - 3500);
      expect(s.refunds, 3150 + 3500);
      expect(s.refundCount, 2);
      expect(s.cashRefunds, 3150);
      expect(s.cashSales, 9000 - 3150);
      expect(s.onCredit, 3500);
      expect(s.itemsSold, 7 - 2);
      // 2 sugar + 3 soda + 2 sugar sold, 2 sugar back: 2 sugar, 3 soda.
      const cost = 3000 * 2 + 600 * 3;
      expect(s.profit, closeTo(s.netSales - cost, 0.01));
      expect(s.expectedCash(DayRecord(day: _day, openingFloat: 10000)),
          10000 + 9000 - 3150);
    });

    test('profit and loss, dashboard and sales tab', () {
      final pl =
          ProfitLoss.compute(sales: all, expenses: const [], month: _day);
      expect(pl.bills, 2);
      expect(pl.returns, 3150 + 3500);
      expect(pl.sales, 9000 + 7000 - 3150 - 3500);
      expect(pl.costOfItems, 3000 * 2 + 600 * 3);

      final d = DashboardSummary.compute(
          sales: all, expenses: const [], month: _day, now: _day);
      expect(d.saleCount, 2);
      expect(d.todaySaleCount, 2);
      expect(d.unitsSold, 5);
      expect(d.topProducts.first.productId, 'Sugar');
      expect(d.topProducts.first.totalUnits, 2);
      // Reports shows the same net profit as Profit & loss.
      expect(d.net, pl.netProfit);
      expect(d.marginPercent, closeTo(pl.margin! * 100, 0.0001));

      final o = SalesOverview.compute(
          sales: all, period: SalesPeriod.today, now: _day);
      expect(o.orders, 2);
      expect(o.refunds, 3150 + 3500);
      expect(o.returnCount, 2);
      expect(o.collected, 9000 - 3150);
      expect(o.onCredit, 3500);
      expect(o.shownCount, 4);
    });

    test('a return off debt lowers what the customer owes', () {
      final account = CustomerAccount.build(
        [Customer(id: 'c1', name: 'Mama Asha', createdAt: _day)],
        const [],
        all,
      )['c1']!;
      expect(account.balance, 3500);
    });
  });

  group('saving and syncing', () {
    late Directory dir;

    setUpAll(() {
      Hive.registerAdapter(SaleItemModelAdapter());
      Hive.registerAdapter(SaleTransactionModelAdapter());
    });

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('returns_test');
      Hive.init(dir.path);
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('the return link survives the phone and the server', () async {
      final r = SaleReturns.build(
        sale: _sale,
        quantities: {0: 1},
        refundMethod: 'Cash',
        all: [_sale],
        note: 'Wrong item',
        now: _day,
        id: 'r1',
      )!;
      final box = await Hive.openBox<SaleTransactionModel>('sales');
      await box.put(r.id, SaleTransactionModel.fromEntity(r));
      await box.close();
      final reopened = await Hive.openBox<SaleTransactionModel>('sales');
      final back = reopened.get('r1')!;
      expect(back.returnOfId, _sale.id);
      expect(back.returnNote, 'Wrong item');
      expect(back.items.single.quantity, -1);

      final data = saleToSync(r);
      expect(data['return_of_id'], _sale.id);
      expect(data['return_note'], 'Wrong item');
      await SyncCollections.byName('sales')!.apply('r2', {
        ...data,
        'id': 'r2',
      });
      final synced = reopened.get('r2')!;
      expect(synced.isReturn, isTrue);
      expect(synced.returnOfId, _sale.id);
      expect(synced.totalAmount, -3150);
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    setUp(() => StaffSession.instance.reset());

    for (final c in layoutCases) {
      testWidgets('return a sale and see it on the receipt: ${c.name}',
          (tester) async {
        setScreen(tester, c.size, c.scale);
        final shot = GlobalKey();
        final sales = _MemorySales([_sale]);
        final products = MemoryProductRepository([
          const Product(
              id: 'Sugar',
              name: 'Sugar',
              barcode: '1',
              price: 3500,
              stock: 5,
              trackStock: true),
        ]);
        final service = SaleReturnService(
            sales: sales, products: products, inventory: InventoryStore());
        final salesBloc = SalesBloc(
          saveSaleUseCase: SaveSaleUseCase(sales),
          getAllSalesUseCase: GetAllSalesUseCase(sales),
        )..add(LoadDashboardEvent());
        final shop = ShopBloc(
          getShopUseCase: GetShopUseCase(sales),
          updateShopUseCase: UpdateShopUseCase(sales),
        )..add(LoadShopEvent());
        final billing = BillingBloc(
          getProductByBarcodeUseCase: GetProductByBarcodeUseCase(products),
          saveSaleUseCase: SaveSaleUseCase(sales),
          adjustStockUseCase: AdjustStockUseCase(products),
          printer: _NoPrinter(),
        );
        final router = GoRouter(
          initialLocation: '/sales/receipt/${_sale.id}',
          routes: [
            GoRoute(
              path: '/sales/receipt/:id',
              builder: (_, state) => ReceiptPage(
                saleId: state.pathParameters['id']!,
                sale: state.extra as SaleTransaction?,
              ),
            ),
            GoRoute(
              path: '/sales/return/:id',
              builder: (_, state) => ReturnPage(
                saleId: state.pathParameters['id']!,
                sale: state.extra as SaleTransaction?,
                service: service,
              ),
            ),
          ],
        );
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: salesBloc),
            BlocProvider.value(value: shop),
            BlocProvider.value(value: billing),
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

        final returnButton = find.byKey(const ValueKey('return-items'));
        await tester.scrollUntilVisible(returnButton, 200,
            scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(returnButton);
        await tester.pumpAndSettle();
        await tester.tap(returnButton);
        await tester.pumpAndSettle();
        expect(find.text('Return items'), findsOneWidget);
        expectNoOverflow(tester, 'return page');
        await screenshot(tester, shot, 'return_${c.name}');

        // Nothing chosen yet: the refund button waits.
        final refund = find.byKey(const ValueKey('refund-button'));
        expect(tester.widget<AppButton>(refund).onPressed, isNull);

        await tester.tap(find.byTooltip('One more').first);
        await tester.pumpAndSettle();
        expect(find.text('1/2'), findsOneWidget);
        await _show(tester, find.text('Damaged or faulty'));
        await tester.tap(find.text('Damaged or faulty'));
        await tester.pumpAndSettle();
        await _show(tester, find.byKey(const ValueKey('back-in-stock')));
        expect(
            tester
                .widget<Switch>(find.byKey(const ValueKey('back-in-stock')))
                .value,
            isFalse,
            reason: 'damaged goods are written off by default');
        expect(find.text('TZS 3,150'), findsWidgets);

        await tester.tap(refund);
        await tester.pumpAndSettle();
        expect(find.text('Refund TZS 3,150?'), findsOneWidget);
        await tester.tap(find.widgetWithText(AppButton, 'Refund').last);
        await tester.runAsync(() => Future.delayed(Duration.zero));
        await tester.pumpAndSettle();

        // Now on the refund's own receipt.
        expect(sales.sales, hasLength(2));
        final r = sales.sales.last;
        expect(r.returnNote, 'Damaged or faulty');
        expect(products.items['Sugar']!.stock, 5);
        expect(find.text('Refund'), findsWidgets);
        expect(find.text('#${_sale.receiptNumber}  ›'), findsOneWidget);
        expectNoOverflow(tester, 'refund receipt');
        await screenshot(tester, shot, 'refund_receipt_${c.name}');

        // Back on the sale: partly returned, with the return listed.
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Partly returned'), findsOneWidget);
        expect(find.text('1 returned'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Returns'), 200,
            scrollable: find.byType(Scrollable).first);
        expect(find.text('Returns'), findsOneWidget);
        expectNoOverflow(tester, 'returned sale');
        await screenshot(tester, shot, 'returned_sale_${c.name}');

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await salesBloc.close();
          await shop.close();
          await billing.close();
        });
      });
    }

    testWidgets('cashiers can\'t give refunds', (tester) async {
      expect(StaffRole.cashier.can(Permission.giveRefunds), isFalse);
      expect(StaffRole.manager.can(Permission.giveRefunds), isTrue);
      expect(permissionFor('/sales/return/abc'), Permission.giveRefunds);
      expect(permissionFor('/sales/receipt/abc'), isNull);
    });
  });
}
