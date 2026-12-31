import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:billing_app/features/invoices/presentation/invoices_cubit.dart';
import 'package:billing_app/features/invoices/data/invoice_service.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/qty.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/home/presentation/pages/home_tab_page.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/expiry.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/inventory/presentation/pages/expiry_page.dart';
import 'package:billing_app/features/inventory/presentation/pages/inventory_page.dart';
import 'package:billing_app/features/inventory/presentation/pages/receive_stock_page.dart';
import 'package:billing_app/features/inventory/presentation/stock_summary.dart';
import 'package:billing_app/features/inventory/presentation/widgets/expiry_widgets.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/pages/product_form_page.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';

import 'support/memory_products.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Repo implements SalesRepository, ShopRepository {
  final List<SaleTransaction> sales;

  _Repo([List<SaleTransaction>? sales]) : sales = sales ?? [];

  @override
  Future<void> saveSale(SaleTransaction sale) async => sales.add(sale);

  @override
  Future<List<SaleTransaction>> getAllSales() async => [...sales];

  @override

  SalesQueries get queries => ListSales(() => [...sales]);

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Duka la Asha'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

const _milk = Product(
    id: 'milk',
    name: 'Milk',
    barcode: '1',
    price: 2000,
    costPrice: 1500,
    stock: 0,
    trackStock: true);

final _jan = DateTime(2027, 1, 10);
final _mar = DateTime(2027, 3, 31);

DateTime _day(int d, [int hour = 9]) => DateTime(2026, 12, d, hour);

StockMove _in(double q, DateTime? expiry, DateTime time, {String no = ''}) =>
    StockMove.create(
        productId: 'milk',
        productName: 'Milk',
        kind: StockMoveKind.received,
        quantity: q,
        expiry: expiry,
        batchNo: no,
        time: time);

SaleTransaction _sale(String id, double q, DateTime time,
        {String? returnOf, double perUnit = 1}) =>
    SaleTransaction(
      id: id,
      dateTime: time,
      items: [
        SaleItem(
            productId: 'milk',
            productName: 'Milk',
            price: 2000,
            quantity: q,
            total: q * 2000,
            perUnit: perUnit),
      ],
      totalAmount: q * 2000,
      returnOfId: returnOf,
    );

/// What is left as {"2027-01-10|": 5, "-": 3} ("-" has no date).
Map<String, double> _left(
    double stock, List<StockMove> moves, List<SaleTransaction> sales) {
  final p = ExpiryBook.compute([_milk.copyWith(stock: stock)], moves, sales)
      .byProduct['milk'];
  if (p == null) return {};
  return {
    for (final b in p.batches) b.key: b.quantity,
    if (p.undated > 0) '-': p.undated,
  };
}

const _janKey = '2027-01-10|';
const _marKey = '2027-03-31|';

void main() {
  group('reading dates', () {
    test('the ways they are printed', () {
      final ny = DateTime(2027, 12, 31);
      for (final text in [
        '31/12/2027',
        '31-12-27',
        '31.12.2027',
        '31122027',
        '311227',
        '12/2027',
        '12/27',
        '1227',
        '122027',
        '2027-12-31',
      ]) {
        expect(parseExpiry(text), ny, reason: text);
      }
      expect(parseExpiry('02/2028'), DateTime(2028, 2, 29));
      for (final text in ['', '12', '13/2027', '31/02/2027', '1/1/1', 'abc']) {
        expect(parseExpiry(text), isNull, reason: text);
      }
    });

    test('days left; good until the end of the day itself', () {
      final now = DateTime(2026, 12, 18, 23, 59);
      expect(daysLeft(DateTime(2026, 12, 18), now), 0);
      expect(daysLeft(DateTime(2026, 12, 17), now), -1);
      expect(daysLeft(DateTime(2027, 1, 1), now), 14);
      final today = StockBatch(expiry: DateTime(2026, 12, 18), quantity: 1);
      expect(today.isExpired(now), isFalse);
      expect(expiryIn(DateTime(2026, 12, 18), now), 'Expires today');
      expect(expiryIn(DateTime(2026, 12, 15), now), 'Expired 3 days ago');
      expect(expiryIn(DateTime(2027, 12, 18), now), 'In 12 months');
    });
  });

  group('what is left of each date', () {
    test('the earliest date is sold first, whatever the delivery order', () {
      final moves = [_in(10, _mar, _day(1)), _in(5, _jan, _day(2))];
      expect(_left(15, moves, []), {_janKey: 5, _marKey: 10});
      expect(_left(8, moves, [_sale('a', 7, _day(3))]), {_marKey: 8});
      expect(_left(12, moves, [_sale('a', 3, _day(3))]),
          {_janKey: 2, _marKey: 10});
    });

    test('a later delivery can\'t have been sold earlier', () {
      // 4 sold before the January milk came: they were March ones.
      final moves = [_in(10, _mar, _day(1)), _in(5, _jan, _day(5))];
      expect(
          _left(11, moves, [_sale('a', 4, _day(3))]), {_janKey: 5, _marKey: 6});
    });

    test('stock from before dates were used goes first', () {
      final moves = [_in(10, _jan, _day(2))];
      expect(_left(22, moves, []), {_janKey: 10, '-': 12});
      expect(_left(8, moves, [_sale('a', 14, _day(3))]), {_janKey: 8});
      // Sales before the first date don't matter.
      expect(_left(10, moves, [_sale('a', 14, _day(1))]), {_janKey: 10});
    });

    test('expired units stay until written off', () {
      final old = DateTime(2026, 12, 5);
      final moves = [_in(6, old, _day(1)), _in(10, _jan, _day(1, 10))];
      final sales = [_sale('a', 2, _day(4)), _sale('b', 3, _day(8))];
      expect(_left(11, moves, sales), {'2026-12-05|': 4, _janKey: 7});

      final off = StockMove.create(
          productId: 'milk',
          productName: 'Milk',
          kind: StockMoveKind.expired,
          quantity: -4,
          time: _day(9));
      expect(_left(7, [...moves, off], sales), {_janKey: 7});
    });

    test('a write-off takes from the batch it names', () {
      final moves = [_in(5, _jan, _day(1)), _in(5, _mar, _day(1), no: 'L9')];
      final off = StockMove.create(
          productId: 'milk',
          productName: 'Milk',
          kind: StockMoveKind.damaged,
          quantity: -2,
          expiry: _mar,
          batchNo: 'l9',
          time: _day(2));
      expect(_left(8, [...moves, off], []), {_janKey: 5, '2027-03-31|l9': 3});
    });

    test('returned units go back to the date they came from', () {
      final moves = [_in(5, _jan, _day(1)), _in(5, _mar, _day(1))];
      final sales = [
        _sale('a', 7, _day(2)),
        _sale('r', -3, _day(3), returnOf: 'a'),
      ];
      // 5 January and 2 March were sold; 2 March and 1 January came back.
      expect(_left(6, moves, sales), {_janKey: 1, _marKey: 5});
    });

    test('packs count in units; a date can be added later', () {
      final dated = StockMove.create(
          productId: 'milk',
          productName: 'Milk',
          kind: StockMoveKind.dated,
          quantity: 0,
          datedQuantity: 20,
          expiry: _jan,
          time: _day(2));
      expect(_left(30, [dated], []), {_janKey: 20, '-': 10});
      expect(_left(6, [dated], [_sale('a', 1, _day(3), perUnit: 24)]),
          {_janKey: 6});
    });

    test('stock typed over by hand still adds up', () {
      final moves = [_in(10, _jan, _day(1)), _in(10, _mar, _day(1))];
      expect(_left(4, moves, []), {_marKey: 4});
      expect(_left(25, moves, []), {_janKey: 10, _marKey: 10, '-': 5});
      expect(_left(0, moves, []), isEmpty);
    });

    test('always adds up to the stock, in any order of arrival', () {
      final random = Random(7);
      for (var round = 0; round < 200; round++) {
        final moves = <StockMove>[];
        final sales = <SaleTransaction>[];
        var stock = random.nextInt(20) / 2;
        for (var i = 0; i < 40; i++) {
          final at = _day(1).add(Duration(hours: i * 9));
          final q = (1 + random.nextInt(12)) / 2;
          switch (random.nextInt(5)) {
            case 0 || 1:
              final days = random.nextInt(30);
              moves.add(_in(q, days > 25 ? null : _day(1 + days), at));
              stock += q;
            case 2 || 3:
              if (q > stock) continue;
              sales.add(_sale('s$i', q, at));
              stock -= q;
            default:
              if (sales.isEmpty) continue;
              final of = sales[random.nextInt(sales.length)];
              if (of.isReturn) continue;
              sales.add(_sale('r$i', -0.5, at, returnOf: of.id));
              stock += 0.5;
          }
        }
        final left = _left(stock, moves, sales);
        if (!moves.any((m) => m.addsDatedStock)) continue;
        if (left.isNotEmpty) {
          expect(roundQty(left.values.fold(0.0, (a, b) => a + b)),
              roundQty(stock));
        }
        expect(left.values.every((q) => q > 0), isTrue);
        expect(
            _left(stock, [...moves]..shuffle(random),
                [...sales]..shuffle(random)),
            left);
      }
    });
  });

  group('recording', () {
    late MemoryProductRepository repo;
    late InventoryCubit cubit;

    setUp(() {
      repo = MemoryProductRepository([_milk]);
      cubit = InventoryCubit(products: repo, store: InventoryStore());
    });
    tearDown(() => cubit.close());

    Map<String, double> left() =>
        _left(repo.items['milk']!.stock, cubit.state.moves, const []);

    test('one delivery with two dates, then a correction', () async {
      await cubit.receive(lines: [
        ReceiveLine(_milk, 10, 1600, expiry: _jan, batchNo: 'A1'),
        ReceiveLine(_milk, 5, 1600, expiry: _mar),
      ], time: _day(1));
      expect(repo.items['milk']!.stock, 15);
      expect(repo.items['milk']!.costPrice, 1600);
      expect(left(), {'2027-01-10|a1': 10, _marKey: 5});

      final batch = StockBatch(expiry: _jan, batchNo: 'A1', quantity: 10);
      await cubit.writeOff(
          product: _milk,
          quantity: 2,
          kind: StockMoveKind.damaged,
          batch: batch,
          time: _day(2));
      await cubit.changeBatch(
          product: _milk, batch: batch, expiry: DateTime(2027, 2, 28));
      expect(left(), {'2027-02-28|': 8, _marKey: 5});

      await cubit.changeBatch(
          product: _milk,
          batch: StockBatch(expiry: _mar, quantity: 5),
          expiry: null);
      expect(left()['-'], isNotNull);
      expect(left().containsKey(_marKey), isFalse);
      expect(repo.items['milk']!.stock, 13);
    });

    test('first stock of an uncounted product in two lines', () async {
      repo.items['milk'] = _milk.copyWith(trackStock: false);
      await cubit.receive(lines: [
        ReceiveLine(repo.items['milk']!, 4, 1500, expiry: _jan),
        ReceiveLine(repo.items['milk']!, 6, 1500, expiry: _mar),
      ], time: _day(1));
      expect(repo.items['milk']!.stock, 10);
      expect(left(), {_janKey: 4, _marKey: 6});
    });

    test('dates survive a restart and the trip to another phone', () async {
      final box = await Hive.openBox(HiveDatabase.inventoryBoxName,
          bytes: Uint8List(0));
      final move = _in(5, _jan, _day(1), no: 'L204');
      await InventoryStore(box).saveMove(move);
      final stored = Map<String, dynamic>.from(box.get('m:${move.id}') as Map);
      expect(stored['expiry'], '2027-01-10');
      expect(InventoryStore(box).moves(), [move]);

      await SyncCollections.byName('stock_moves')!
          .apply('other', {...stored, 'id': 'other'});
      final other =
          InventoryStore(box).moves().singleWhere((m) => m.id == 'other');
      expect(other.expiry, _jan);
      expect(other.batchNo, 'L204');
      await box.close();
    });

    test('history names the date; adding a date isn\'t a stock change', () {
      final events = StockEvent.merge([
        _in(5, _jan, _day(1), no: 'L2'),
        StockMove.create(
            productId: 'milk',
            productName: 'Milk',
            kind: StockMoveKind.dated,
            quantity: 0,
            datedQuantity: 2,
            expiry: _mar),
      ], const []);
      expect(events.single.detail, 'Exp. 10 Jan 2027 · L2');
    });
  });

  group('screens', () {
    late Directory dir;

    setUpAll(() async {
      await loadAppFonts();
      dir = await Directory.systemTemp.createTemp('expiry_test');
      Hive.init(dir.path);
      for (final name in [
        HiveDatabase.settingsBoxName,
        HiveDatabase.staffBoxName,
      ]) {
        await Hive.openBox(name, bytes: Uint8List(0));
      }
    });
    tearDownAll(() async {
      await Hive.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    setUp(() => StaffSession.instance.reset());

    Future<void> see(WidgetTester tester, Finder finder) async {
      if (finder.evaluate().isEmpty) {
        await tester.scrollUntilVisible(finder, 200,
            scrollable: find
                .byWidgetPredicate((w) =>
                    w is Scrollable && w.axisDirection == AxisDirection.down)
                .first);
      }
      await tester.ensureVisible(finder.first);
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await see(tester, finder);
      await tester.tap(finder.first);
      await tester.pumpAndSettle();
    }

    void clearSnacks(WidgetTester tester) => tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .clearSnackBars();

    final today = DateTime.now();
    DateTime inDays(int n) => DateTime(today.year, today.month, today.day + n);
    String typed(DateTime d) => '${'${d.day}'.padLeft(2, '0')}/'
        '${'${d.month}'.padLeft(2, '0')}/${d.year}';

    Future<
        ({
          MemoryProductRepository repo,
          InventoryCubit inventory,
          GlobalKey shot,
          GoRouter router,
        })> pump(
      WidgetTester tester,
      ({String name, Size size, bool dark, double scale}) c,
      List<Product> stock,
      String location, {
      Future<void> Function(InventoryCubit)? before,
      void Function(BillingBloc)? cart,
    }) async {
      setScreen(tester, c.size, c.scale);
      final repo = MemoryProductRepository(stock);
      final sales = _Repo();
      final inventory = InventoryCubit(products: repo, store: InventoryStore());
      await before?.call(inventory);
      final products = ProductBloc(
        getProductsUseCase: GetProductsUseCase(repo),
        addProductUseCase: AddProductUseCase(repo),
        updateProductUseCase: UpdateProductUseCase(repo),
        deleteProductUseCase: DeleteProductUseCase(repo),
      )..add(LoadProducts());
      final billing = BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repo),
        saveSaleUseCase: SaveSaleUseCase(sales),
        adjustStockUseCase: AdjustStockUseCase(repo),
      );
      cart?.call(billing);
      final router = GoRouter(initialLocation: location, routes: [
        GoRoute(path: '/home', builder: (_, __) => const HomeTabPage()),
        GoRoute(path: '/checkout', builder: (_, __) => const CheckoutPage()),
        GoRoute(
            path: '/manage',
            builder: (_, __) => const Scaffold(body: Text('Manage page'))),
        GoRoute(
            path: '/products/add', builder: (_, __) => const ProductFormPage()),
        GoRoute(
          path: '/inventory',
          builder: (_, __) => const InventoryPage(),
          routes: [
            GoRoute(path: 'expiry', builder: (_, __) => const ExpiryPage()),
            GoRoute(
                path: 'receive',
                builder: (_, state) => ReceiveStockPage(
                    initial:
                        (state.extra as List?)?.cast<Product>() ?? const [])),
          ],
        ),
      ]);
      final shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: products),
          BlocProvider.value(value: inventory),
          BlocProvider.value(value: billing),
          BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
          // Home's Invoices card, as in main.dart.
          BlocProvider(
              create: (_) => InvoicesCubit(
                  InvoiceService(sales: sales, products: repo))),
          BlocProvider.value(
              value: SalesBloc(
            saveSaleUseCase: SaveSaleUseCase(sales),
            getAllSalesUseCase: GetAllSalesUseCase(sales),
          )..add(LoadDashboardEvent())),
          BlocProvider.value(
              value: ShopBloc(
            getShopUseCase: GetShopUseCase(sales),
            updateShopUseCase: UpdateShopUseCase(sales),
          )..add(LoadShopEvent())),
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
      return (repo: repo, inventory: inventory, shot: shot, router: router);
    }

    const milk = Product(
        id: 'milk',
        name: 'Fresh milk 500ml',
        barcode: '1',
        price: 2000,
        costPrice: 1500,
        stock: 20,
        trackStock: true);
    const bread = Product(
        id: 'bread',
        name: 'Bread',
        barcode: '2',
        price: 1800,
        costPrice: 1200,
        stock: 12,
        trackStock: true);

    Future<void> stocked(InventoryCubit c) async {
      await c.addExpiry(
          product: milk, quantity: 6, expiry: inDays(-3), batchNo: 'M-118');
      await c.addExpiry(product: milk, quantity: 14, expiry: inDays(9));
      await c.addExpiry(product: bread, quantity: 12, expiry: inDays(200));
    }

    for (final c in layoutCases) {
      testWidgets('receive with two dates: ${c.name}', (tester) async {
        final (:repo, :inventory, :shot, router: _) =
            await pump(tester, c, [milk], '/inventory');
        await tap(tester, find.text('Receive stock'));
        await tap(tester, find.text('Add item'));
        await tap(tester, find.text(milk.name));
        await tap(tester, find.byKey(const ValueKey('expiry-milk')));
        expectNoOverflow(tester, 'expiry sheet');
        await tester.enterText(
            find.byKey(const ValueKey('expiry-field')), '99/2027');
        await tester.pumpAndSettle();
        expect(find.text('Not a date yet'), findsOneWidget);
        await tester.enterText(
            find.byKey(const ValueKey('expiry-field')), typed(inDays(20)));
        await tester.enterText(
            find.byKey(const ValueKey('batch-field')), 'L204');
        await tester.pumpAndSettle();
        expect(find.textContaining('In 20 days'), findsOneWidget);
        await screenshot(tester, shot, 'expiry_sheet_${c.name}');
        await tap(tester, find.byKey(const ValueKey('save-expiry')));
        expect(find.textContaining('L204'), findsOneWidget);

        await tap(tester, find.text('Some have another date'));
        await tap(tester, find.text('Add expiry date'));
        await tester.enterText(
            find.byKey(const ValueKey('expiry-field')), typed(inDays(60)));
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(const ValueKey('save-expiry')));
        expectNoOverflow(tester, 'receive');
        await screenshot(tester, shot, 'expiry_receive_${c.name}');
        await tester.tap(find.byIcon(Icons.check_rounded));
        await tester.pumpAndSettle();
        clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(repo.items['milk']!.stock, 22);
        expect(inventory.state.moves, hasLength(2));

        // The hub counts the batch inside the 30 days.
        await see(tester, find.byKey(const ValueKey('expiry-dates')));
        expect(find.text('1 soon'), findsOneWidget);
        expectNoOverflow(tester, 'hub');
      });

      testWidgets('expired stock: warn, correct, write off: ${c.name}',
          (tester) async {
        final (:repo, inventory: _, :shot, router: _) =
            await pump(tester, c, [milk, bread], '/home', before: stocked);
        expect(find.text('Expired stock on the shelf'), findsOneWidget);
        expect(find.text('You\'re all caught up'), findsNothing);
        expectNoOverflow(tester, 'home');
        await screenshot(tester, shot, 'expiry_home_${c.name}');
        await tap(tester, find.byKey(const ValueKey('expiry-banner')));

        expect(find.text('Expired (1)'), findsOneWidget);
        expect(find.text('Worth TZS 9,000 at cost'), findsOneWidget);
        expectNoOverflow(tester, 'expiry page');
        await screenshot(tester, shot, 'expiry_page_${c.name}');
        await see(tester, find.text('Next 30 days (1)'));
        await see(tester, find.text('Later (1)'));
        await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(const ValueKey('warn-7')));
        await see(tester, find.text('Nothing expires in the next 7 days.'));
        expectNoOverflow(tester, 'nothing soon');
        await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(const ValueKey('warn-30')));

        // Correct the second date.
        await tap(tester, find.textContaining('In 9 days'));
        expectNoOverflow(tester, 'actions');
        await tap(tester, find.text('Correct the date'));
        await tester.enterText(
            find.byKey(const ValueKey('expiry-field')), typed(inDays(12)));
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(const ValueKey('save-expiry')));
        clearSnacks(tester);
        await tester.pumpAndSettle();
        await see(tester, find.textContaining('In 12 days'));

        // One damaged from that batch.
        await tap(tester, find.textContaining('In 12 days'));
        await tap(tester, find.text('Write off'));
        expect(find.text('Which expiry date?'), findsOneWidget);
        expectNoOverflow(tester, 'write off');
        await screenshot(tester, shot, 'expiry_writeoff_${c.name}');
        await tester.enterText(find.widgetWithText(TextField, '14'), '1');
        await tester.pumpAndSettle();
        await tap(tester, find.text('Write off').last);
        clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(repo.items['milk']!.stock, 19);

        // Everything expired at once.
        await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(const ValueKey('write-off-expired')));
        expect(find.textContaining('It counts as a loss of TZS 9,000.'),
            findsOneWidget);
        await tester.tap(find.text('Write off').last);
        await tester.pumpAndSettle();
        expect(repo.items['milk']!.stock, 13);
        expect(find.text('Expired (1)'), findsNothing);
        expectNoOverflow(tester, 'after write off');
      });

      testWidgets('the cart warns about expired stock: ${c.name}',
          (tester) async {
        final (repo: _, :inventory, :shot, router: _) =
            await pump(tester, c, [milk, bread], '/checkout',
                before: stocked,
                cart: (b) => b
                  ..add(const AddProductToCartEvent(milk))
                  ..add(const AddProductToCartEvent(bread)));
        expect(find.text('6 on the shelf expired. Check the date.'),
            findsOneWidget);
        expect(find.byKey(const ValueKey('expiry-hint-bread')), findsNothing);
        expectNoOverflow(tester, 'cart');
        await screenshot(tester, shot, 'expiry_cart_${c.name}');

        // With the expired ones gone there is one batch, expiring soon.
        await inventory.writeOff(
            product: milk,
            quantity: 6,
            kind: StockMoveKind.expired,
            batch:
                StockBatch(expiry: inDays(-3), batchNo: 'M-118', quantity: 6));
        await tester.pumpAndSettle();
        expect(find.textContaining('Expires '), findsOneWidget);
      });
    }

    testWidgets('date stock you already have', (tester) async {
      final (repo: _, :inventory, shot: _, router: _) =
          await pump(tester, layoutCases[1], [milk], '/inventory/expiry');
      expect(find.text('No expiry dates yet'), findsOneWidget);
      await tap(tester, find.text('Add a date'));
      await tap(tester, find.text(milk.name));
      expect(find.text('20 in stock without a date'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('expiry-field')), typed(inDays(5)));
      await tester.enterText(
          find.byKey(const ValueKey('expiry-quantity')), '25');
      await tester.pumpAndSettle();
      // More than there is: can't save.
      await tester.tap(find.byKey(const ValueKey('save-expiry')),
          warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(inventory.state.moves, isEmpty);
      await tester.enterText(
          find.byKey(const ValueKey('expiry-quantity')), '8');
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('save-expiry')));
      expect(inventory.state.moves.single.datedQuantity, 8);
      expect(find.text('8 left'), findsOneWidget);
    });

    testWidgets('a new product can start with an expiry date', (tester) async {
      final (:repo, :inventory, shot: _, :router) =
          await pump(tester, layoutCases[1], const [], '/manage');
      router.push('/products/add');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'Yoghurt');
      await tester.enterText(find.byType(TextFormField).at(1), '1500');
      await tap(tester, find.byKey(const ValueKey('track-stock')));
      await see(tester, find.byKey(const ValueKey('stock-field')));
      await tester.enterText(find.byKey(const ValueKey('stock-field')), '30');
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('opening-expiry')));
      await tester.enterText(
          find.byKey(const ValueKey('expiry-field')), typed(inDays(10)));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('save-expiry')));
      expect(find.textContaining('Exp. '), findsOneWidget);
      // The scanned-barcode case isn't needed: one is generated.
      final save = find.textContaining('Save').evaluate().isEmpty
          ? find.text('Add product')
          : find.textContaining('Save');
      await tester.tap(save.last);
      await tester.pumpAndSettle();
      final p = repo.items.values.single;
      expect(p.stock, 30);
      final move = inventory.state.moves.single;
      expect(move.productId, p.id);
      expect(move.datedQuantity, 30);
      expect(
          ExpiryBook.compute([p], inventory.state.moves, const [])
              .byProduct[p.id]!
              .batches
              .single
              .quantity,
          30);
    });
  });
}
