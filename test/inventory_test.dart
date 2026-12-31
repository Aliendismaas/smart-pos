import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/inventory/presentation/pages/inventory_page.dart';
import 'package:billing_app/features/inventory/presentation/pages/receive_stock_page.dart';
import 'package:billing_app/features/inventory/presentation/pages/stock_alerts_page.dart';
import 'package:billing_app/features/inventory/presentation/pages/stock_count_page.dart';
import 'package:billing_app/features/inventory/presentation/pages/stock_history_page.dart';
import 'package:billing_app/features/inventory/presentation/stock_summary.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/profit_loss/profit_loss.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_products.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

final _now = DateTime(2026, 12, 13, 18);

const _sugar = Product(
    id: 'sugar',
    name: 'Sugar',
    barcode: '1',
    price: 1500,
    costPrice: 1000,
    stock: 3);
const _rice = Product(
    id: 'rice',
    name: 'Rice',
    barcode: '2',
    price: 3000,
    stock: 0,
    trackStock: true);
const _soap = Product(
    id: 'soap',
    name: 'Soap',
    barcode: '3',
    price: 800,
    costPrice: 500,
    stock: 20);
const _airtime = Product(
    id: 'airtime',
    name: 'Airtime',
    barcode: '4',
    price: 1000,
    trackStock: false);
const _products = [_sugar, _rice, _soap, _airtime];

final _sales = [
  SaleTransaction(
    id: 'sale-0001-aaaa',
    dateTime: DateTime(2026, 12, 10, 9),
    items: const [
      SaleItem(
          productId: 'sugar',
          productName: 'Sugar',
          price: 1500,
          quantity: 4,
          total: 6000,
          costPrice: 1000),
    ],
    totalAmount: 6000,
  ),
  // Older than 30 days: not "lately".
  SaleTransaction(
    id: 'sale-0002-bbbb',
    dateTime: DateTime(2026, 10, 1, 9),
    items: const [
      SaleItem(
          productId: 'sugar',
          productName: 'Sugar',
          price: 1500,
          quantity: 9,
          total: 13500),
    ],
    totalAmount: 13500,
  ),
];

class _LegacyProduct {}

/// Writes a product the way the app did before alert levels (10 fields).
class _LegacyProductAdapter extends TypeAdapter<_LegacyProduct> {
  @override
  final int typeId = 0;

  @override
  _LegacyProduct read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, _LegacyProduct obj) {
    writer
      ..writeByte(10)
      ..writeByte(0)
      ..write('old')
      ..writeByte(1)
      ..write('Sugar 1kg')
      ..writeByte(2)
      ..write('123')
      ..writeByte(3)
      ..write(1500.0)
      ..writeByte(4)
      ..write(2)
      ..writeByte(5)
      ..write(true)
      ..writeByte(6)
      ..write('pcs')
      ..writeByte(7)
      ..write(1000.0)
      ..writeByte(8)
      ..write('Food')
      ..writeByte(9)
      ..write(null);
  }
}

class _Sales implements SalesRepository {
  @override
  Future<List<SaleTransaction>> getAllSales() async => _sales;
  @override
  SalesQueries get queries => ListSales(() => _sales);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _see(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _see(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
    return;
  }
  // From the top: the search goes downwards only.
  await tester.drag(
      find.byType(Scrollable).hitTestable().last, const Offset(0, 5000));
  await tester.pumpAndSettle();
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

void _clearSnacks(WidgetTester tester) => tester
    .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
    .clearSnackBars();

void main() {
  group('stock maths', () {
    test('value, products to restock and alert levels', () {
      final s = StockSummary.of(_products);
      expect(s.tracked, 3);
      expect(s.units, 23);
      expect(s.valueAtCost, 13000);
      expect(s.valueAtPrice, 20500);
      expect(s.withoutCost, 0);
      expect(s.out.map((p) => p.id), ['rice']);
      expect(s.low.map((p) => p.id), ['sugar']);

      // A lower alert level takes sugar off the list; a higher one adds
      // soap.
      final custom = StockSummary.of([
        _sugar.copyWith(reorderLevel: 2),
        _soap.copyWith(reorderLevel: 25),
        _rice.copyWith(stock: 4, costPrice: 0),
      ]);
      expect(custom.low.map((p) => p.id), ['rice', 'soap']);
      expect(custom.withoutCost, 1);
      expect(_soap.copyWith(reorderLevel: 25).alertLevel, 25);
      expect(
          _soap
              .copyWith(reorderLevel: 25)
              .copyWith(clearReorderLevel: true)
              .alertLevel,
          Product.lowStockThreshold);
    });

    test('units sold lately', () {
      expect(unitsSold(_sales, now: _now), {'sugar': 4});
      expect(unitsSold(_sales, now: _now, days: 90), {'sugar': 13});
    });

    test('history merges moves and sales, newest first', () {
      final move = StockMove.create(
        productId: 'rice',
        productName: 'Rice',
        kind: StockMoveKind.received,
        quantity: 10,
        supplierName: 'Azam',
        note: 'Inv 12',
        time: DateTime(2026, 12, 11),
      );
      final events = StockEvent.merge([move], _sales);
      expect(events.map((e) => e.productName), ['Rice', 'Sugar', 'Sugar']);
      expect(events.first.detail, 'Azam · Inv 12');
      expect(events[1].isSale, isTrue);
      expect(events[1].quantity, -4);
      expect(events[1].detail, '#SALE0001');
    });

    test('moves and suppliers survive a restart', () async {
      final box = await Hive.openBox('inv_store', bytes: Uint8List(0));
      final store = InventoryStore(box);
      final move = StockMove.create(
          productId: 'soap',
          productName: 'Soap',
          kind: StockMoveKind.expired,
          quantity: -2,
          unitCost: 500,
          time: DateTime(2026, 12, 1, 8, 30, 0, 0, 7));
      await store.saveMove(move);
      await store.saveSupplier(const Supplier(id: 's', name: 'Azam'));
      final again = InventoryStore(box);
      expect(again.moves(), [move]);
      expect(again.moves().single.value, 1000);
      expect(again.suppliers().single.name, 'Azam');
      await box.close();
    });

    test('profit and loss counts written-off stock', () {
      final pl = ProfitLoss.compute(
        sales: _sales,
        expenses: const [],
        month: DateTime(2026, 12),
        stockMoves: [
          StockMove.create(
              productId: 'soap',
              productName: 'Soap',
              kind: StockMoveKind.damaged,
              quantity: -2,
              unitCost: 500,
              time: DateTime(2026, 12, 3)),
          // Not a write-off.
          StockMove.create(
              productId: 'soap',
              productName: 'Soap',
              kind: StockMoveKind.counted,
              quantity: -5,
              unitCost: 500,
              time: DateTime(2026, 12, 3)),
        ],
      );
      expect(pl.writeOffs, 1000);
      expect(pl.netProfit, 6000 - 4000 - 1000);
    });
  });

  test('products saved before alert levels still load', () async {
    final dir = await Directory.systemTemp.createTemp('product_hive');
    Hive.init(dir.path);
    Hive.registerAdapter(_LegacyProductAdapter(), override: true);
    final old = await Hive.openBox('products');
    await old.put('old', _LegacyProduct());
    await Hive.close();

    Hive.registerAdapter(ProductModelAdapter(), override: true);
    var box = await Hive.openBox<ProductModel>('products');
    final p = box.get('old')!.toEntity();
    expect(p.name, 'Sugar 1kg');
    expect(p.stock, 2);
    expect(p.reorderLevel, isNull);
    expect(p.alertLevel, Product.lowStockThreshold);
    expect(p.isLowStock, isTrue);

    await box.put('old', ProductModel.fromEntity(p.copyWith(reorderLevel: 1)));
    await Hive.close();
    box = await Hive.openBox<ProductModel>('products');
    expect(box.get('old')!.reorderLevel, 1);
    expect(box.get('old')!.toEntity().isLowStock, isFalse);
    await Hive.close();
    await dir.delete(recursive: true);
  });

  group('inventory cubit', () {
    late MemoryProductRepository repo;
    late Box dayBox;
    late InventoryCubit cubit;

    setUp(() async {
      repo = MemoryProductRepository(_products);
      dayBox = await Hive.openBox('inv_day', bytes: Uint8List(0));
      cubit = InventoryCubit(
          products: repo,
          store: InventoryStore(),
          dayBook: DayBookStore(dayBox));
    });

    tearDown(() async {
      await cubit.close();
      await dayBox.close();
    });

    test('receiving adds stock, updates cost and can come out of the drawer',
        () async {
      final azam = await cubit.addSupplier(' Azam ', phone: '0755');
      expect(cubit.state.suppliers.single.name, 'Azam');
      await cubit.receive(
        lines: [
          const ReceiveLine(_rice, 10, 2500),
          const ReceiveLine(_soap, 5, 0), // keeps its cost
          const ReceiveLine(_airtime, 3, 900), // starts counting
          const ReceiveLine(_sugar, 0, 1000), // nothing to add
        ],
        supplier: azam,
        paidFromDrawer: true,
        note: 'Invoice 7',
        time: _now,
      );
      expect(repo.items['rice']!.stock, 10);
      expect(repo.items['rice']!.costPrice, 2500);
      expect(repo.items['soap']!.stock, 25);
      expect(repo.items['soap']!.costPrice, 500);
      expect(repo.items['airtime']!.trackStock, isTrue);
      expect(repo.items['airtime']!.stock, 3);
      expect(repo.items['sugar']!.stock, 3);

      expect(cubit.state.moves, hasLength(3));
      expect(cubit.state.moves.every((m) => m.supplierName == 'Azam'), isTrue);
      expect(
          cubit.state.moves
              .map((m) => m.value)
              .fold<double>(0, (a, b) => a + b),
          25000 + 2500 + 2700);

      final day = DayBookStore(dayBox).load(_now);
      expect(day.cashOut, 30200);
      expect(day.moves.single.reason, 'Stock from Azam');
    });

    test('a count sets stock to what was counted', () async {
      final changed = await cubit
          .count({'soap': 18, 'sugar': 3, 'airtime': 7, 'gone': 1}, time: _now);
      expect(changed, 2);
      expect(repo.items['soap']!.stock, 18);
      expect(repo.items['airtime']!.trackStock, isTrue);
      expect(repo.items['airtime']!.stock, 7);
      final soap = cubit.state.moves.firstWhere((m) => m.productId == 'soap');
      expect(soap.quantity, -2);
      expect(soap.kind, StockMoveKind.counted);
    });

    test('write-offs and alert levels', () async {
      final move = await cubit.writeOff(
          product: _soap,
          quantity: 4,
          kind: StockMoveKind.damaged,
          note: 'Wet');
      expect(repo.items['soap']!.stock, 16);
      expect(move.quantity, -4);
      expect(move.value, 2000);
      expect(cubit.state.moves.single.note, 'Wet');

      await cubit.setReorderLevel(_soap, 30);
      expect(repo.items['soap']!.reorderLevel, 30);
      expect(repo.items['soap']!.stock, 16);
      await cubit.setReorderLevel(_soap, null);
      expect(repo.items['soap']!.reorderLevel, isNull);
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);

    for (final c in layoutCases) {
      testWidgets('inventory works and fits: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        final repo = MemoryProductRepository(_products);
        final products = ProductBloc(
          getProductsUseCase: GetProductsUseCase(repo),
          addProductUseCase: AddProductUseCase(repo),
          updateProductUseCase: UpdateProductUseCase(repo),
          deleteProductUseCase: DeleteProductUseCase(repo),
        )..add(LoadProducts());
        final sales = SalesBloc(
          saveSaleUseCase: SaveSaleUseCase(_Sales()),
          getAllSalesUseCase: GetAllSalesUseCase(_Sales()),
        )..add(LoadDashboardEvent());
        final dayBox = await tester.runAsync(
            () => Hive.openBox('inv_screen_${c.name}', bytes: Uint8List(0)));
        final inventory = InventoryCubit(
            products: repo,
            store: InventoryStore(),
            dayBook: DayBookStore(dayBox));

        final router = GoRouter(
          initialLocation: '/inventory',
          routes: [
            GoRoute(
              path: '/inventory',
              builder: (_, __) => const InventoryPage(),
              routes: [
                GoRoute(
                  path: 'receive',
                  builder: (_, s) => ReceiveStockPage(
                    initial: (s.extra as List?)?.cast<Product>() ?? const [],
                    now: _now,
                  ),
                ),
                GoRoute(
                    path: 'count',
                    builder: (_, __) => StockCountPage(now: _now)),
                GoRoute(
                    path: 'alerts',
                    builder: (_, __) => StockAlertsPage(now: _now)),
                GoRoute(
                    path: 'history',
                    builder: (_, __) => StockHistoryPage(now: _now)),
              ],
            ),
          ],
        );
        final shot = GlobalKey();
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: products),
            BlocProvider.value(value: sales),
            BlocProvider.value(value: inventory),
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

        // The hub.
        expect(find.text('TZS 13,000'), findsOneWidget);
        expect(find.text('Sells for TZS 20,500'), findsOneWidget);
        expect(find.text('23'), findsOneWidget);
        expectNoOverflow(tester, 'inventory');
        await screenshot(tester, shot, 'inv_hub_${c.name}');

        // Alerts: rice is out, sugar is low and sold 4 lately.
        await _tap(tester, find.text('Stock alerts'));
        expect(find.text('Out of stock (1)'), findsOneWidget);
        expect(find.text('Running low (1)'), findsOneWidget);
        expect(find.text('Sold 4 in 30 days'), findsOneWidget);
        expect(find.text('3 left · alert at 5'), findsOneWidget);
        expectNoOverflow(tester, 'alerts');
        await screenshot(tester, shot, 'inv_alerts_${c.name}');

        // Sugar should only alert at 2.
        await _tap(tester, find.text('Sugar'));
        expect(find.text('Alert for Sugar'), findsOneWidget);
        await _tap(tester, find.byTooltip('One less'));
        await _tap(tester, find.byTooltip('One less'));
        await _tap(tester, find.byTooltip('One less'));
        await _tap(tester, find.text('Save'));
        await tester.pumpAndSettle();
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(repo.items['sugar']!.reorderLevel, 2);
        expect(find.text('Running low (1)'), findsNothing);

        // Restock the rice from a new supplier, paid from the drawer.
        await _tap(tester, find.text('Restock it'));
        expect(find.text('Receive stock'), findsWidgets);
        expect(find.text('Rice'), findsOneWidget);
        expect(find.text('10'), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextField, 'Cost'), '2500');
        await tester.pumpAndSettle();
        expect(find.text('TZS 25,000'), findsOneWidget);
        await _tap(tester, find.text('Supplier'));
        await _tap(tester, find.text('New supplier'));
        await tester.enterText(
            find.byKey(const ValueKey('supplier-name')), 'Azam Mills');
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Add supplier'));
        expect(find.text('Azam Mills'), findsOneWidget);
        await _tap(tester, find.text('Add another item'));
        await _tap(tester, find.text('Soap'));
        await _see(tester, find.text('Paid from the cash drawer'));
        await _tap(tester, find.text('Paid from the cash drawer'));
        expect(find.text('TZS 25,500'), findsOneWidget);
        expect(find.text('11 units'), findsOneWidget);
        expectNoOverflow(tester, 'receive');
        await screenshot(tester, shot, 'inv_receive_${c.name}');
        await _tap(tester, find.byIcon(Icons.check_rounded));
        expect(find.text('Stock received: 11 units'), findsOneWidget);
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(repo.items['rice']!.stock, 10);
        expect(repo.items['rice']!.costPrice, 2500);
        expect(repo.items['soap']!.stock, 21);
        final day = DayBookStore(dayBox).load(_now);
        expect(day.moves.single.amount, 25500);
        expect(day.moves.single.reason, 'Stock from Azam Mills');
        expect(find.text('Everything is stocked'), findsOneWidget);
        await _tap(tester, find.byTooltip('Back'));

        // Count: soap is short by 3.
        await _tap(tester, find.text('Stock count'));
        await tester.enterText(find.byKey(const ValueKey('count-soap')), '18');
        await tester.enterText(find.byKey(const ValueKey('count-sugar')), '3');
        await tester.pumpAndSettle();
        expect(find.text('2 of 3 counted'), findsOneWidget);
        expect(find.text('1 different'), findsOneWidget);
        expect(find.text('-3'), findsOneWidget);
        await _tap(tester, find.text('Different'));
        expect(find.text('Sugar'), findsNothing);
        expectNoOverflow(tester, 'count');
        await screenshot(tester, shot, 'inv_count_${c.name}');
        await _tap(tester, find.widgetWithText(AppButton, 'Save count'));
        expect(
            find.text('1 product changes to what you counted. Stock value '
                'goes down by TZS 1,500.'),
            findsOneWidget);
        await _tap(tester, find.widgetWithText(AppButton, 'Save count').last);
        expect(find.text('Stock corrected for 1 product'), findsOneWidget);
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(repo.items['soap']!.stock, 18);

        // One sugar expired.
        await _tap(tester, find.text('Damaged or lost'));
        await _tap(tester, find.text('Sugar'));
        expect(find.text('Write off Sugar'), findsOneWidget);
        await _tap(tester, find.text('Expired'));
        expect(find.text('Cost to the shop: TZS 1,000'), findsOneWidget);
        expectNoOverflow(tester, 'write off');
        await screenshot(tester, shot, 'inv_writeoff_${c.name}');
        await _tap(tester, find.widgetWithText(AppButton, 'Write off'));
        expect(find.text('1 × Sugar written off'), findsOneWidget);
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(repo.items['sugar']!.stock, 2);

        // History.
        await _see(tester, find.text('See all'));
        await _tap(tester, find.text('See all'));
        expect(find.text('Today'), findsOneWidget);
        await _tap(tester, find.text('Sold'));
        expect(find.textContaining('#SALE0001'), findsOneWidget);
        await _tap(tester, find.text('Written off'));
        expect(find.textContaining('Expired'), findsOneWidget);
        await _tap(tester, find.text('All'));
        await tester.enterText(find.byType(TextField), 'rice');
        await tester.pumpAndSettle();
        expect(find.textContaining('Azam Mills'), findsOneWidget);
        expectNoOverflow(tester, 'history');
        await screenshot(tester, shot, 'inv_history_${c.name}');

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await products.close();
          await sales.close();
          await inventory.close();
          await dayBox!.close();
        });
      });
    }
  });
}
