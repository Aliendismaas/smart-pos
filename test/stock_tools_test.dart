import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/services/table_reader.dart';
import 'package:billing_app/core/services/xlsx.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/whatsapp.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/product_import.dart';
import 'package:billing_app/features/inventory/domain/purchase_order.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/inventory/domain/stock_places.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/inventory/presentation/pages/import_products_page.dart';
import 'package:billing_app/features/inventory/presentation/stock_summary.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/safety/activity_log.dart';
import 'package:billing_app/features/safety/data_export.dart';
import 'package:billing_app/features/safety/pages/export_page.dart';
import 'package:billing_app/features/safety/recycle_bin.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_products.dart';
import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

final _now = DateTime(2026, 12, 18, 10);

const _sugar = Product(
    id: 'sugar',
    name: 'Sugar 1kg',
    barcode: '6201',
    price: 3500,
    costPrice: 3000,
    stock: 30,
    trackStock: true,
    category: 'Groceries');
const _rice = Product(
    id: 'rice',
    name: 'Rice',
    barcode: '',
    price: 3000,
    costPrice: 2500,
    stock: 12.5,
    trackStock: true,
    unit: 'Kg');
const _soap = Product(
    id: 'soap',
    name: 'Soap',
    barcode: '6203',
    price: 800,
    costPrice: 500,
    stock: 2,
    trackStock: true);

void main() {
  group('stock places', () {
    late MemoryProductRepository repo;
    late InventoryCubit cubit;
    late StockPlace store;

    PlacesBook book() => cubit.state.book;
    Product now(String id) => repo.items[id]!;

    setUp(() async {
      repo = MemoryProductRepository([_sugar, _rice, _soap]);
      cubit = InventoryCubit(products: repo, store: InventoryStore());
      store = await cubit.addPlace(' Store room ');
    });
    tearDown(() => cubit.close());

    test('the shop has what the other places do not', () async {
      expect(store.name, 'Store room');
      expect(book().quantity(_sugar, null), 30);
      expect(book().quantity(_sugar, store.id), 0);

      final n = await cubit
          .moveStock({_sugar: 20, _rice: 99}, from: null, to: store);
      expect(n, 2);
      expect(book().quantity(_sugar, store.id), 20);
      expect(book().quantity(_sugar, null), 10);
      // Never more than there is.
      expect(book().quantity(_rice, store.id), 12.5);
      // The total didn't change.
      expect(now('sugar').stock, 30);
      expect(cubit.state.moves.every((m) => m.quantity == 0), isTrue);

      await cubit.moveStock({_sugar: 5}, from: store, to: null);
      expect(book().quantity(_sugar, store.id), 15);

      // Sales come out of the shop.
      await repo.adjustStock('sugar', -4);
      expect(book().quantity(now('sugar'), null), 11);
      expect(book().stockIn(store.id, repo.items.values.toList()).map((s) =>
          (s.product.name, s.quantity)), [('Rice', 12.5), ('Sugar 1kg', 15.0)]);
    });

    test('deliveries, write-offs and counts happen in a place', () async {
      await cubit.receive(
          lines: [const ReceiveLine(_soap, 48, 500)], place: store);
      expect(now('soap').stock, 50);
      expect(book().quantity(now('soap'), store.id), 48);
      expect(book().quantity(now('soap'), null), 2);

      await cubit.writeOff(
          product: now('soap'),
          quantity: 3,
          kind: StockMoveKind.damaged,
          place: store);
      expect(book().quantity(now('soap'), store.id), 45);
      expect(now('soap').stock, 47);

      // 40 in the store, and 1 in the shop.
      expect(await cubit.count({'soap': 40}, place: store), 1);
      expect(now('soap').stock, 42);
      expect(book().quantity(now('soap'), store.id), 40);
      expect(await cubit.count({'soap': 1}), 1);
      expect(now('soap').stock, 41);
      expect(book().quantity(now('soap'), null), 1);
      expect(await cubit.count({'soap': 1}), 0);
    });

    test('selling more than the shop had, then counting it', () async {
      // Clearly before the count: on one clock tick their order is random.
      await cubit.moveStock({_sugar: 28},
          from: null,
          to: store,
          time: DateTime.now().subtract(const Duration(minutes: 1)));
      // 5 sold, though only 2 were in the shop: 3 were never brought over.
      await repo.adjustStock('sugar', -5);
      expect(book().quantity(now('sugar'), null), 0);
      expect(book().missing(now('sugar')), 3);

      await cubit.count({'sugar': 25}, place: store);
      // They are not lost: they were sold.
      expect(book().missing(now('sugar')), 0);
      expect(now('sugar').stock, 25);
      expect(await cubit.count({'sugar': 0}), 0);
      expect(book().quantity(now('sugar'), null), 0);
      expect(book().quantity(now('sugar'), store.id), 25);
    });

    test('two phones taking the last units cannot go below zero', () {
      StockMove move(int minute, double q, {bool into = false}) =>
          StockMove.create(
              productId: 'soap',
              productName: 'Soap',
              kind: StockMoveKind.moved,
              quantity: 0,
              movedQuantity: q,
              placeId: into ? null : 's',
              toPlaceId: into ? 's' : null,
              time: _now.add(Duration(minutes: minute)));
      const s = StockPlace(id: 's', name: 'Store');
      final moves = [
        move(3, 4, into: true),
        move(2, 5),
        move(1, 5),
        move(0, 5, into: true),
      ];
      expect(PlacesBook.compute(const [s], moves).quantity(_soap, 's'), 4);
      // A removed place gives its units back to the shop.
      expect(PlacesBook.compute(const [], moves).quantity(_soap, null), 2);
    });

    test('what to bring to the shop', () async {
      await cubit.moveStock({_sugar: 27}, from: null, to: store);
      final bring = book().toBring(repo.items.values.toList());
      expect(bring.map((b) => (b.product.id, b.from.id, b.there)),
          [('sugar', store.id, 27.0)]);
    });

    test('history says where from and where to', () async {
      await cubit.moveStock({_sugar: 20}, from: null, to: store);
      final event = StockEvent.merge(cubit.state.moves, const []).single;
      expect(event.detail, 'Shop → Store room');
      expect(event.moved, 20);
      expect(event.quantity, 0);
    });
  });

  group('purchase orders', () {
    late MemoryProductRepository repo;
    late InventoryCubit cubit;

    setUp(() {
      repo = MemoryProductRepository([_sugar, _rice, _soap]);
      cubit = InventoryCubit(products: repo, store: InventoryStore());
    });
    tearDown(() => cubit.close());

    PurchaseOrder order({DateTime? expected}) => PurchaseOrder.create(
          number: cubit.nextOrderNumber,
          supplier: const Supplier(id: 's1', name: 'Azam'),
          expected: expected,
          note: 'Before noon',
          now: _now,
          lines: const [
            OrderLine(
                productId: 'sugar',
                productName: 'Sugar 1kg',
                unit: 'Piece',
                quantity: 20,
                unitCost: 3000),
            OrderLine(
                productId: 'rice',
                productName: 'Rice',
                unit: 'Kg',
                quantity: 12.5),
          ],
        );

    test('arrives in parts', () async {
      final o = order(expected: DateTime(2026, 12, 20));
      expect(o.number, 'PO-0001');
      await cubit.saveOrder(o);
      expect(cubit.nextOrderNumber, 'PO-0002');
      OrderStatus status([DateTime? at]) =>
          cubit.state.progress(cubit.state.orders.single).status(now: at ?? _now);
      expect(status(), OrderStatus.waiting);
      expect(status(DateTime(2026, 12, 20, 23)), OrderStatus.waiting);
      expect(status(DateTime(2026, 12, 21)), OrderStatus.late);

      await cubit.receive(
          lines: [const ReceiveLine(_sugar, 15, 3100)], orderId: o.id);
      // Another delivery of the same product, not for this order.
      await cubit.receive(lines: [const ReceiveLine(_rice, 50, 2500)]);
      expect(status(), OrderStatus.partly);
      final p = cubit.state.progress(o);
      expect(p.remaining(o.lines[0]), 5);
      expect(p.remaining(o.lines[1]), 12.5);
      expect(p.receivedCost, 46500);
      expect(repo.items['sugar']!.stock, 45);

      await cubit.closeOrder(o);
      expect(status(), OrderStatus.closed);
      await cubit.reopenOrder(cubit.state.orders.single);
      expect(status(), OrderStatus.partly);
      await cubit.receive(lines: const [
        ReceiveLine(_sugar, 6, 3100),
        ReceiveLine(_rice, 12.5, 2500),
      ], orderId: o.id);
      expect(status(), OrderStatus.received);
    });

    test('survives saving, and reads as a message without costs', () {
      final o = order(expected: DateTime(2026, 12, 20));
      expect(
          PurchaseOrder.fromMap(jsonDecode(jsonEncode(o.toMap())) as Map), o);
      final text = o.message(shopName: 'Duka la Asha', shopPhone: '0712');
      expect(text, '''
*Order PO-0001*
Duka la Asha · 0712
18 Dec 2026

1. Sugar 1kg: *20*
2. Rice: *12.5 Kg*

Please deliver by 20 Dec 2026.

Before noon''');
      expect(text, isNot(contains('3,000')));
    });

    test('suggests what sells', () {
      // Sells 40 in 30 days, 30 left.
      expect(suggestedOrder(_sugar, 40), 10);
      // Doesn't sell, but is low: back above the alert level of 5.
      expect(suggestedOrder(_soap, 0), 8);
      expect(suggestedOrder(_sugar, 0), 1);
    });
  });

  group('reading spreadsheets', () {
    List<List<String>> csv(String s) =>
        TableReader.read(Uint8List.fromList(utf8.encode(s))).single.rows;

    test('csv in the shapes Excel writes', () {
      expect(csv('Name,Price\r\n"Sugar, 1kg","3,500"\r\n'), [
        ['Name', 'Price'],
        ['Sugar, 1kg', '3,500']
      ]);
      expect(csv('\uFEFFJina;Bei\nUnga "Dona";2500\n;\n'), [
        ['Jina', 'Bei'],
        ['Unga "Dona"', '2500']
      ]);
      expect(csv('A\tB\n"two\nlines"\t"say ""hi"""'), [
        ['A', 'B'],
        ['two\nlines', 'say "hi"']
      ]);
      // Excel's "Unicode text" and an old Windows file.
      final utf16 = [0xFF, 0xFE, for (final c in 'A\té'.codeUnits) ...[c, 0]];
      expect(TableReader.read(Uint8List.fromList(utf16)).single.rows, [
        ['A', 'é']
      ]);
      expect(TableReader.read(Uint8List.fromList([0x41, 0xE9])).single.rows, [
        ['Aé']
      ]);
    });

    test('files that cannot be used say why', () {
      TableProblem problem(List<int> bytes) {
        try {
          TableReader.read(Uint8List.fromList(bytes));
        } on TableException catch (e) {
          return e.problem;
        }
        fail('read it');
      }

      expect(problem([]), TableProblem.empty);
      expect(problem(utf8.encode('\n ,\n')), TableProblem.empty);
      expect(problem([0xD0, 0xCF, 0x11, 0xE0, 1]), TableProblem.oldExcel);
      expect(problem([0x50, 0x4B, 3, 4, 9, 9]), TableProblem.unreadable);
      expect(problem([0xFF, 0xD8, 0, 1, 0]), TableProblem.unreadable);
    });

    test('a workbook from another program', () {
      final sheets = TableReader.read(
          File('test/fixtures/stock_list.xlsx').readAsBytesSync());
      expect(sheets.map((s) => s.name), ['Maelezo', 'Stock']);
      final rows = sheets[1].rows;
      expect(rows[0].first, 'DUKA LA ASHA - STOCK LIST');
      expect(rows[2].take(3), ['No', 'Item Name', 'Selling Price (TZS)']);
      // A long number keeps every digit; text keeps its zeros.
      expect(rows[3][6], '6201234567890');
      expect(rows[5][6], '0012345');
      expect(rows[4][4], '12.5');
    });

    test('our own files come back the same', () {
      final rows = TableReader.read(Xlsx.encode([
        const XlsxSheet('Products', [
          'Name',
          'Price'
        ], [
          ['Sugar & "co" <1kg>', 3500],
          [null, 12.5],
          ['=1+1', null],
        ])
      ])).single.rows;
      expect(rows.skip(1).map((r) => [...r, ''].take(2)), [
        ['Sugar & "co" <1kg>', '3500'],
        ['', '12.5'],
        ['=1+1', ''],
      ]);
    });
  });

  group('matching an import', () {
    ProductImport from(String csv) => ProductImport.detect(
        TableReader.read(Uint8List.fromList(utf8.encode(csv))));

    test('finds the sheet, headings and rows of a messy file', () {
      final import = ProductImport.detect(TableReader.read(
          File('test/fixtures/stock_list.xlsx').readAsBytesSync()));
      expect(import.sheet.name, 'Stock');
      expect(import.headerRow, 2);
      expect(import.columns, {
        ImportField.name: 1,
        ImportField.price: 2,
        ImportField.costPrice: 3,
        ImportField.stock: 4,
        ImportField.unit: 5,
        ImportField.barcode: 6,
        ImportField.category: 7,
      });
      expect(import.rowCount, 7);

      final rows = import.plan(const []);
      expect(rows.map((r) => (r.number, r.action)), [
        (4, ImportAction.add),
        (5, ImportAction.add),
        (6, ImportAction.add),
        (7, ImportAction.skip), // no name
        (8, ImportAction.skip), // price isn't a number
        (9, ImportAction.skip), // same as row 5
        (11, ImportAction.skip), // a formula that was never worked out
      ]);
      expect(rows[4].note, 'Price "bei?" is not a number');
      expect(rows[5].note, 'Same product as row 5');
      expect(rows[6].note, 'No selling price');
      final rice = rows[1].product!;
      expect((rice.price, rice.costPrice, rice.stock, rice.unit),
          (3500.0, 2900.0, 12.5, 'Kg'));
      final soap = rows[2].product!;
      expect((soap.barcode, soap.trackStock, soap.unit),
          ('0012345', false, 'Piece'));
      expect(rows[0].product!.category, 'Groceries');
    });

    test('updates products it knows and leaves the rest of them alone', () {
      final import = from('Name,Barcode,Price,Cost,Qty,Category\n'
          'Sukari 1kg,6201,3800,,99,GROCERIES\n'
          'rice,,3000,,12.5,\n'
          'Soap,9999,800,,5,\n'
          'Soap,6203,,,,\n');
      final rows = import.plan(const [_sugar, _rice, _soap]);
      expect(rows.map((r) => r.action), [
        ImportAction.update,
        ImportAction.update,
        ImportAction.add, // another barcode: another soap
        ImportAction.same,
      ]);
      final sugar = rows[0].product!;
      expect(sugar.id, 'sugar');
      expect((sugar.name, sugar.price, sugar.costPrice, sugar.stock,
              sugar.category),
          ('Sukari 1kg', 3800.0, 3000.0, 30.0, 'Groceries'));
      expect(rows[1].product!.barcode, '');

      final withStock =
          import.plan(const [_sugar, _rice, _soap], updateStock: true);
      expect(withStock[0].product!.stock, 99);
      expect(withStock[3].product!.stock, 2);
    });

    test('a barcode ruined by Excel is not used', () {
      final row = from('Name,Price,Barcode\nSoda,700,6.20123E+12\n')
          .plan(const [])
          .single;
      expect(row.action, ImportAction.add);
      expect(row.product!.barcode, '');
      expect(row.note, 'Barcode left out: Excel shortened it');
    });

    test('columns can be chosen when headings mean nothing', () {
      var import = from('Kitu,Thamani\nSoda,700\n');
      expect(import.hasName, isFalse);
      expect(import.plan(const []), isEmpty);
      expect(import.choices.map((c) => (c.heading, c.example)),
          [('Kitu', 'Soda'), ('Thamani', '700')]);
      import = import
          .withColumn(ImportField.name, 0)
          .withColumn(ImportField.price, 1);
      expect(import.plan(const []).single.product!.price, 700);
      // A column is one thing at a time.
      import = import.withColumn(ImportField.costPrice, 1);
      expect(import.columns,
          {ImportField.name: 0, ImportField.costPrice: 1});
    });

    test('Swahili headings and units work', () {
      final rows = from('Jina,Bei,Stoku,Kipimo,Kundi\nMaziwa,1500,10,Chupa,'
              'Vinywaji\n')
          .plan(const []);
      final p = rows.single.product!;
      expect((p.price, p.stock, p.unit), (1500.0, 10.0, 'Bottle'));
    });

    test('numbers as people write them', () {
      for (final (text, value) in [
        ('3500', 3500.0),
        ('3,500', 3500.0),
        ('TZS 3,500/=', 3500.0),
        ('Tsh. 1,234,567', 1234567.0),
        ('3500.50', 3500.5),
        ('3.500,50', 3500.5),
        ('2,5', 2.5),
        ('1.234.567', 1234567.0),
        ('1 500', 1500.0),
        ('abc', null),
        ('.', null),
        ('', null),
      ]) {
        expect(ProductImport.parseNumber(text), value, reason: text);
      }
    });
  });

  group('on a real phone', () {
    late FakeSyncServer server;
    late TestPhone a;
    late TestPhone b;
    final products = ProductRepositoryImpl();

    setUp(() async {
      server = FakeSyncServer();
      SyncService.client = server.client;
      SyncService.autoSync = false;
      a = await TestPhone.create('a');
      b = await TestPhone.create('b');
      await a.open();
    });
    tearDown(() async {
      await a.destroy();
      await b.destroy();
    });

    List<Product> all() =>
        HiveDatabase.productBox.values.map((p) => p.toEntity()).toList();
    Product product(String id) => all().firstWhere((p) => p.id == id);

    test('importing is one line in the activity log, and can be undone',
        () async {
      await products.addProduct(_sugar);
      await products.addProduct(_soap);
      final before = ActivityLog.all().length;
      final cubit = InventoryCubit(products: products);
      addTearDown(cubit.close);
      final import = ProductImport.detect(TableReader.read(Uint8List.fromList(
          utf8.encode('Name,Barcode,Price,Qty\n'
              'Sugar 1kg,6201,3800,25\n'
              'Soap,6203,800,2\n'
              'Soda,6205,700,24\n'))));
      final result =
          await cubit.importProducts(import.plan(all(), updateStock: true));
      expect((result.added.length, result.updated.length), (1, 1));
      expect((product('sugar').price, product('sugar').stock), (3800, 25));
      expect(all().map((p) => p.name), containsAll(['Soda', 'Soap']));
      final log = ActivityLog.all();
      expect(log, hasLength(before + 1));
      expect(log.map((e) => e.kind), contains(ActivityKind.productsImported));
      final move = cubit.state.moves.single;
      expect((move.productId, move.quantity, move.note),
          ('sugar', -5.0, 'Import'));

      // Two sugars are sold, then the import is undone.
      await products.adjustStock('sugar', -2);
      await cubit.undoImport(result);
      expect((product('sugar').price, product('sugar').stock), (3500, 28));
      expect(all().any((p) => p.name == 'Soda'), isFalse);
      expect(RecycleBin.items(), isEmpty);
      expect(RecycleBin.paused, isFalse);
      expect(ActivityLog.all().map((e) => e.kind),
          contains(ActivityKind.importUndone));
    });

    test('our own export can be changed and imported, in both languages',
        () async {
      addTearDown(() => L10n.use(AppLanguage.en));
      await products.addProduct(_sugar);
      await products.addProduct(_rice);
      for (final language in AppLanguage.values) {
        await L10n.use(language);
        final import = ProductImport.detect(
            TableReader.read(await DataExport.create(ExportPeriod.all)));
        expect(import.columns.keys,
            containsAll([ImportField.name, ImportField.price]));
        expect(import.plan(all(), updateStock: true).map((r) => r.action),
            everyElement(ImportAction.same),
            reason: language.name);
      }
    });

    test('orders and places reach the other phone', () async {
      var r = await SyncService.register(
          serverUrl: 'http://pos.test',
          businessName: 'Duka la Asha',
          name: 'Asha',
          email: 'asha@example.com',
          password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      await products.addProduct(_sugar);
      final onA = InventoryCubit(products: products);
      final store = await onA.addPlace('Store room');
      await onA.moveStock({_sugar: 20}, from: null, to: store);
      final order = PurchaseOrder.create(number: onA.nextOrderNumber, lines: const [
        OrderLine(
            productId: 'sugar', productName: 'Sugar 1kg', quantity: 10),
      ]);
      await onA.saveOrder(order);
      await onA.close();
      r = await SyncService.performSync();
      expect(r.success, isTrue, reason: r.message);

      await b.open();
      r = await SyncService.connect(
          serverUrl: 'http://pos.test',
          email: 'asha@example.com',
          password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      final onB = InventoryCubit(products: products);
      expect(onB.state.places, [store]);
      expect(onB.state.orders.single, order);
      expect(onB.state.book.quantity(product('sugar'), store.id), 20);
      // B receives 4 into the store.
      await onB.receive(
          lines: [ReceiveLine(product('sugar'), 4, 3000)],
          place: store,
          orderId: order.id);
      await onB.close();
      await SyncService.performSync();

      await a.open();
      await SyncService.performSync();
      final again = InventoryCubit(products: products);
      addTearDown(again.close);
      expect(product('sugar').stock, 34);
      expect(again.state.book.quantity(product('sugar'), store.id), 24);
      expect(again.state.progress(order).status(), OrderStatus.partly);

      // Deleted orders go to the recycle bin and come back.
      await again.deleteOrder(order);
      expect(again.state.orders, isEmpty);
      final item = RecycleBin.items().single;
      expect(item.collection, 'purchase_orders');
      await RecycleBin.restore(item);
      again.load();
      expect(again.state.orders.single, order);
    });
  });

  test('only people who change products can import', () {
    expect(permissionFor('/inventory/import'), Permission.manageProducts);
    expect(permissionFor('/inventory/orders/x'), Permission.manageStock);
    expect(permissionFor('/inventory/places'), Permission.manageStock);
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    late MemoryProductRepository repo;
    late InventoryCubit cubit;
    late GlobalKey shot;
    late TestPhone phone;

    Future<void> see(WidgetTester tester, Finder f) async {
      if (f.evaluate().isEmpty) {
        // Back to the top: the search goes downwards only.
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

    Future<void> clearSnacks(WidgetTester tester) async {
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars();
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c, String path) async {
      setScreen(tester, c.size, c.scale);
      await tester.runAsync(() async {
        SyncService.autoSync = false;
        phone = await TestPhone.create('tools');
        await phone.open(inMemory: true);
      });
      repo = MemoryProductRepository([_sugar, _rice, _soap]);
      cubit = InventoryCubit(products: repo, store: InventoryStore());
      final shopRepo = ShopRepositoryImpl();
      shot = GlobalKey();
      final router = buildAppRouter(
          initialLocation: path, navigatorKey: GlobalKey<NavigatorState>());
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider(
              create: (_) => ProductBloc(
                    getProductsUseCase: GetProductsUseCase(repo),
                    addProductUseCase: AddProductUseCase(repo),
                    updateProductUseCase: UpdateProductUseCase(repo),
                    deleteProductUseCase: DeleteProductUseCase(repo),
                  )..add(LoadProducts())),
          BlocProvider(
              create: (_) => SalesBloc(
                    saveSaleUseCase: SaveSaleUseCase(_NoSales()),
                    getAllSalesUseCase: GetAllSalesUseCase(_NoSales()),
                  )..add(LoadDashboardEvent())),
          BlocProvider(
              create: (_) => ShopBloc(
                    getShopUseCase: GetShopUseCase(shopRepo),
                    updateShopUseCase: UpdateShopUseCase(shopRepo),
                  )..add(LoadShopEvent())),
          BlocProvider.value(value: cubit),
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
      testWidgets('orders: ${c.name}', (tester) async {
        final links = <Uri>[];
        WhatsApp.openLink = (uri) async {
          links.add(uri);
          return true;
        };
        addTearDown(WhatsApp.resetOpenLink);
        await open(tester, c, '/inventory');
        await see(tester, key('import'));
        expectNoOverflow(tester, 'hub');
        await screenshot(tester, shot, 'tools_hub_${c.name}');

        await tap(tester, key('orders'));
        expect(find.text('No orders yet'), findsOneWidget);
        expectNoOverflow(tester, 'no orders');
        await screenshot(tester, shot, 'tools_orders_empty_${c.name}');
        await tap(tester, key('new-order'));

        // Soap is low: 2 left, alert at 5.
        await tap(tester, key('add-low'));
        expect(find.text('Soap'), findsOneWidget);
        expect(find.text('8'), findsOneWidget);
        await tap(tester, find.text('Supplier'));
        await tap(tester, find.text('New supplier'));
        await tester.enterText(key('supplier-name'), 'Bakhresa Wholesale');
        await tester.enterText(key('supplier-phone'), '0712345678');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'supplier');
        await screenshot(tester, shot, 'tools_supplier_${c.name}');
        await tap(tester, find.text('Add supplier'));
        expect(find.text('TZS 4,000'), findsOneWidget);
        expectNoOverflow(tester, 'editor');
        await screenshot(tester, shot, 'tools_order_edit_${c.name}');
        await tap(tester, find.text('Save order'));

        // On the order's own page; send it.
        expect(find.text('PO-0001'), findsOneWidget);
        expect(find.text('Waiting'), findsOneWidget);
        expectNoOverflow(tester, 'order');
        await screenshot(tester, shot, 'tools_order_${c.name}');
        await tap(tester, key('send-order'));
        expect(links.single.path, '/255712345678');
        expect(links.single.queryParameters['text'], contains('Soap: *8*'));

        // 5 of the 8 arrive.
        await tap(tester, key('receive-order'));
        expect(find.text('8'), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextField, '8'), '5');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'receive order');
        await screenshot(tester, shot, 'tools_order_receive_${c.name}');
        await tap(tester, find.text('Receive'));
        await clearSnacks(tester);
        expect(repo.items['soap']!.stock, 7);
        expect(find.text('Partly received'), findsOneWidget);
        expect(find.text('Receive the rest'), findsOneWidget);
        await screenshot(tester, shot, 'tools_order_partly_${c.name}');

        await tap(tester, key('order-more'));
        expect(find.text('Cancel order'), findsNothing);
        expectNoOverflow(tester, 'order menu');
        await tap(tester, find.text('Finish this order'));
        expect(find.text('Closed'), findsOneWidget);
        expect(key('receive-order'), findsNothing);
        await tap(tester, find.byTooltip('Back'));
        expect(find.text('Nothing on its way'), findsOneWidget);
        await tap(tester, find.text('Finished'));
        expect(find.text('Bakhresa Wholesale'), findsOneWidget);
        expectNoOverflow(tester, 'orders');
        await screenshot(tester, shot, 'tools_orders_${c.name}');

        // Deleting leaves the stock.
        await tap(tester, find.text('Bakhresa Wholesale'));
        await tap(tester, key('order-more'));
        await tap(tester, find.text('Delete'));
        await tap(tester, find.text('Delete'));
        expect(cubit.state.orders, isEmpty);
        expect(repo.items['soap']!.stock, 7);
        expect(find.text('No orders yet'), findsOneWidget);
        await finish(tester);
      });

      testWidgets('places: ${c.name}', (tester) async {
        await open(tester, c, '/inventory/places');
        expect(find.text('All your stock is in the shop'), findsOneWidget);
        expectNoOverflow(tester, 'no places');
        await screenshot(tester, shot, 'tools_places_empty_${c.name}');
        await tap(tester, find.text('Add place'));
        await tester.enterText(find.byType(TextField).last, 'shop');
        await tester.pumpAndSettle();
        await tap(tester, find.text('Add place').last);
        expect(find.text('There is already a place called shop'),
            findsOneWidget);
        await clearSnacks(tester);
        await tap(tester, find.text('Add place'));
        await tester.enterText(find.byType(TextField).last, 'Store room');
        await tester.pumpAndSettle();
        await tap(tester, find.text('Add place').last);
        final store = cubit.state.places.single;

        // 27 sugar to the store.
        await tap(tester, key('move-stock'));
        await tap(tester, find.text('Add item'));
        await tap(tester, find.text('Sugar 1kg'));
        await tester.enterText(find.widgetWithText(TextField, '1'), '31');
        await tester.pumpAndSettle();
        expect(find.text('More than there is'), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextField, '31'), '27');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'move');
        await screenshot(tester, shot, 'tools_move_${c.name}');
        await tap(tester, find.text('Move'));
        expect(find.text('1 product moved to Store room'), findsOneWidget);
        await clearSnacks(tester);
        expect(find.textContaining('TZS 81,000'), findsOneWidget);
        expectNoOverflow(tester, 'places');
        await screenshot(tester, shot, 'tools_places_${c.name}');

        await tap(tester, key('place-${store.id}'));
        expect(find.text('Shop: 3'), findsOneWidget);
        expectNoOverflow(tester, 'place');
        await screenshot(tester, shot, 'tools_place_${c.name}');

        // 26 counted there.
        await tap(tester, find.byTooltip('Stock count'));
        expect(find.text('Expected 27'), findsOneWidget);
        await tester.enterText(key('count-sugar'), '26');
        await tester.pumpAndSettle();
        expect(find.text('-1'), findsOneWidget);
        expectNoOverflow(tester, 'count');
        await screenshot(tester, shot, 'tools_count_${c.name}');
        // The shop's own count starts empty.
        await tap(tester, key('place-shop'));
        expect(find.text('Count Shop instead?'), findsOneWidget);
        await tap(tester, find.text('Back').last);
        await tap(tester, find.text('Save count'));
        await tap(tester, find.text('Save count').last);
        await clearSnacks(tester);
        expect(repo.items['sugar']!.stock, 29);
        expect(cubit.state.book.quantity(repo.items['sugar']!, store.id), 26);

        // It can't be removed while there is stock in it.
        await tap(tester, key('place-more'));
        expect(find.text('Move its stock out first'), findsOneWidget);
        await tap(tester, find.text('Remove this place'));
        expect(cubit.state.places, hasLength(1));
        await tap(tester, find.byTooltip('Close'));
        await tap(tester, find.byTooltip('Back'));
        await tap(tester, find.byTooltip('Back'));

        // Sugar is low in the shop but not out: bring some over.
        await tap(tester, find.text('Stock alerts'));
        expect(find.text('Bring to the shop (1)'), findsOneWidget);
        expectNoOverflow(tester, 'alerts');
        await screenshot(tester, shot, 'tools_alerts_${c.name}');
        await tap(tester, key('bring-sugar'));
        expect(find.widgetWithText(TextField, '10'), findsOneWidget);
        await tap(tester, find.text('Move'));
        await clearSnacks(tester);
        expect(find.text('Bring to the shop (1)'), findsNothing);
        expect(cubit.state.book.quantity(repo.items['sugar']!, null), 13);
        await tap(tester, find.byTooltip('Back'));

        // Writing off from the store.
        await tap(tester, find.text('Damaged or lost'));
        await tap(tester, find.text('Sugar 1kg').last);
        await tap(tester, key('write-off-place-${store.id}'));
        expectNoOverflow(tester, 'write off');
        await screenshot(tester, shot, 'tools_writeoff_${c.name}');
        await tap(tester, find.text('Write off'));
        await clearSnacks(tester);
        expect(cubit.state.book.quantity(repo.items['sugar']!, store.id), 15);
        await finish(tester);
      });

      testWidgets('import: ${c.name}', (tester) async {
        final read = ImportFiles.read, pick = ImportFiles.pick;
        final save = ExportFiles.save;
        addTearDown(() {
          ImportFiles.read = read;
          ImportFiles.pick = pick;
          ExportFiles.save = save;
        });
        ImportFiles.read = (bytes) async => TableReader.read(bytes);
        Uint8List? emptyFile;
        ExportFiles.save = (bytes, name) async {
          expect(name, 'Products.xlsx');
          emptyFile = bytes;
          return true;
        };
        await open(tester, c, '/inventory/import');
        expectNoOverflow(tester, 'import start');
        await screenshot(tester, shot, 'tools_import_start_${c.name}');

        // The empty file has every heading.
        await tap(tester, key('empty-file'));
        expectNoOverflow(tester, 'empty file');
        await tap(tester, find.text('Save to this phone'));
        expect(ProductImport.detect(TableReader.read(emptyFile!)).columns,
            hasLength(ImportField.values.length));

        // An old .xls is refused with the reason.
        ImportFiles.pick = () async => (
              name: 'old.xls',
              bytes: Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0])
            );
        await tap(tester, key('choose-file'));
        expect(find.textContaining('old Excel file'), findsOneWidget);
        await clearSnacks(tester);

        ImportFiles.pick = () async => (
              name: 'stock_list.csv',
              bytes: Uint8List.fromList(utf8.encode(
                  'Kitu,Barcode,Selling price,Qty,Notes\n'
                  'Sugar 1kg,6201,3800,40,\n'
                  'Soda 500ml,6209,700,24,Cold\n'
                  'Soap,6203,800,2,\n'
                  ',6210,500,1,\n'))
            );
        await tap(tester, key('choose-file'));
        expect(find.textContaining('Which column has the product names?'),
            findsOneWidget);
        expectNoOverflow(tester, 'no name');
        await screenshot(tester, shot, 'tools_import_columns_${c.name}');
        await tap(tester, key('column-name'));
        expectNoOverflow(tester, 'column picker');
        await tap(tester, find.text('Kitu'));

        expect(find.text('1 new'), findsOneWidget);
        expect(find.text('1 changed'), findsOneWidget);
        await see(tester, key('show-skip'));
        expectNoOverflow(tester, 'check');
        await screenshot(tester, shot, 'tools_import_check_${c.name}');
        await tap(tester, key('show-skip'));
        await see(tester, find.text('Row 5'));
        expect(find.text('No name'), findsOneWidget);
        await tap(tester, key('update-stock'));
        await tap(tester, key('show-update'));
        await see(tester, find.textContaining('Stock: 30 → 40'));
        expectNoOverflow(tester, 'changes');
        await screenshot(tester, shot, 'tools_import_changes_${c.name}');

        await tap(tester, find.text('Import'));
        expect(find.text('2 products imported'), findsOneWidget);
        expect(repo.items['sugar']!.price, 3800);
        expect(repo.items['sugar']!.stock, 40);
        expect(repo.items, hasLength(4));
        expectNoOverflow(tester, 'done');
        await screenshot(tester, shot, 'tools_import_done_${c.name}');

        await tap(tester, key('undo-import'));
        await tap(tester, find.text('Undo import').last);
        expect(repo.items, hasLength(3));
        expect(repo.items['sugar']!.price, 3500);
        expect(repo.items['sugar']!.stock, 30);
        expect(key('choose-file'), findsOneWidget);
        await finish(tester);
      });
    }
  });
}

class _NoSales implements SalesRepository {
  @override
  Future<List<SaleTransaction>> getAllSales() async => const [];
  @override
  SalesQueries get queries => ListSales(() => const []);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}
