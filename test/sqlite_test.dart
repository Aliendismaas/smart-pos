import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/db/app_db.dart';
import 'package:billing_app/core/db/hive_move.dart';
import 'package:billing_app/core/db/sql_box.dart';
import 'package:billing_app/core/db/sale_table.dart';
import 'package:billing_app/core/db/schema.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/sales/data/app_sales.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/sales/domain/entities/sale_charge.dart';
import 'package:billing_app/features/sales/domain/entities/sale_points.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

SaleTransactionModel _sale(String id, DateTime at,
        {List<SaleItemModel>? items, String? returnOf}) =>
    SaleTransactionModel(
      id: id,
      dateTime: at,
      itemModels: items ??
          [
            const SaleItemModel(
                productId: 'p1',
                productName: 'Sugar 1kg',
                price: 3000,
                quantity: 2,
                total: 6000,
                costPrice: 2500,
                unit: 'kg',
                perUnit: 1),
            const SaleItemModel(
                productId: 'p2',
                productName: 'Rice',
                price: 2500,
                quantity: 0.5,
                total: 1250),
          ],
      totalAmount: 7750,
      paymentMethod: 'Mobile money',
      discountAmount: 500,
      customerId: 'c1',
      customerName: 'Amina',
      servedById: 'u1',
      servedByName: 'Neema',
      returnOfId: returnOf,
      returnNote: returnOf == null ? null : 'Broken',
      chargeMaps: [const SaleCharge('Delivery', 1000).toMap()],
      pointsMap: const SalePoints(earned: 7, used: 2, value: 200, balance: 40)
          .toMap(),
    );

void main() {
  setUp(AppDb.openInMemory);
  tearDown(AppDb.close);

  test('a new database gets every table step', () {
    expect(AppDb.db.userVersion, Schema.version);
    final tables = AppDb.db
        .select("SELECT name FROM sqlite_master WHERE type = 'table'")
        .map((r) => r['name'])
        .toSet();
    expect(tables, containsAll(['sales', 'sale_items']));
  });

  test('a sale comes back exactly as it was saved', () {
    final at = DateTime(2026, 12, 31, 14, 5, 9, 123);
    final sale = _sale('s1', at);
    SaleTable.put(sale);
    final back = SaleTable.byId('s1')!;
    expect(back, sale);
    expect(back.dateTime, at);
    expect(back.items, sale.items);
    expect(back.charges, sale.charges);
    expect(back.points, sale.points);
    expect(back.customerName, 'Amina');
    expect(back.servedByName, 'Neema');
    expect(SaleTable.count, 1);
  });

  test('saving again replaces the sale and its lines', () {
    final at = DateTime(2026, 12, 1);
    SaleTable.put(_sale('s1', at));
    SaleTable.put(_sale('s1', at, items: [
      const SaleItemModel(
          productId: 'p9', productName: 'Soap', price: 900, quantity: 1, total: 900),
    ]));
    expect(SaleTable.count, 1);
    expect(SaleTable.byId('s1')!.items.single.productName, 'Soap');
    expect(AppDb.db.select('SELECT * FROM sale_items'), hasLength(1));
  });

  test('a sale without charges, points or customer', () {
    final plain = SaleTransactionModel(
        id: 's2', dateTime: DateTime(2026, 1, 2), itemModels: const [],
        totalAmount: 0);
    SaleTable.put(plain);
    final back = SaleTable.byId('s2')!;
    expect(back.charges, isEmpty);
    expect(back.points, isNull);
    expect(back.customerId, isNull);
    expect(back.items, isEmpty);
    expect(back.paymentMethod, 'Cash');
  });

  test('sales by date range, oldest first', () {
    SaleTable.putAll([
      _sale('c', DateTime(2026, 12, 31, 23, 59)),
      _sale('a', DateTime(2026, 12, 30, 8)),
      _sale('b', DateTime(2026, 12, 31, 0, 0)),
      _sale('d', DateTime(2027, 1, 1)),
    ]);
    final day = SaleTable.between(DateTime(2026, 12, 31), DateTime(2027, 1, 1));
    expect(day.map((s) => s.id), ['b', 'c']);
    expect(day.first.items, hasLength(2));
    expect(SaleTable.all().map((s) => s.id), ['a', 'b', 'c', 'd']);
  });

  test('deleting a sale deletes its lines; clear empties', () {
    SaleTable.putAll([_sale('a', DateTime(2026)), _sale('b', DateTime(2026))]);
    SaleTable.delete('a');
    expect(SaleTable.byId('a'), isNull);
    expect(AppDb.db.select("SELECT * FROM sale_items WHERE sale_id = 'a'"),
        isEmpty);
    SaleTable.clear();
    expect(SaleTable.isEmpty, isTrue);
    expect(AppDb.db.select('SELECT * FROM sale_items'), isEmpty);
  });

  test('a failure half way saves none of the sales', () {
    SaleTable.put(_sale('ok', DateTime(2026)));
    expect(
        () => AppDb.transaction((db) {
              SaleTable.put(_sale('lost', DateTime(2026)));
              throw StateError('power cut');
            }),
        throwsStateError);
    expect(SaleTable.byId('lost'), isNull);
    expect(SaleTable.count, 1);
  });

  test('a file database keeps its sales after closing', () async {
    final dir = await Directory.systemTemp.createTemp('trezora_db_');
    addTearDown(() async {
      AppDb.close();
      await dir.delete(recursive: true);
    });
    AppDb.openIn(dir.path);
    expect(AppDb.path, '${dir.path}/${AppDb.fileName}');
    SaleTable.put(_sale('kept', DateTime(2026, 6, 1)));
    AppDb.close();
    expect(AppDb.isOpen, isFalse);

    AppDb.openIn(dir.path);
    expect(SaleTable.byId('kept')!.totalAmount, 7750);
    expect(AppDb.db.select('PRAGMA journal_mode').first.values.first, 'wal');
    expect(AppDb.db.userVersion, Schema.version);
  });

  test('a database from a newer app is not touched', () async {
    final dir = await Directory.systemTemp.createTemp('trezora_db_');
    addTearDown(() async {
      AppDb.close();
      await dir.delete(recursive: true);
    });
    AppDb.openIn(dir.path);
    AppDb.db.userVersion = Schema.version + 1;
    AppDb.close();
    expect(() => AppDb.openIn(dir.path), throwsStateError);
  });

  test('inside tests an unopened database starts empty in memory', () {
    AppDb.close();
    expect(SaleTable.isEmpty, isTrue);
    expect(AppDb.path, isNull);
  });

  group('questions about sales', () {
    // A small shop over a few months: sales, returns, customers, points.
    List<SaleTransactionModel> shop() {
      SaleItemModel line(String id, String name, double qty) => SaleItemModel(
          productId: id, productName: name, price: 1000, quantity: qty,
          total: 1000 * qty);
      SaleTransactionModel sale(String id, DateTime at,
              {List<SaleItemModel>? items,
              String? customer,
              String? returnOf,
              String pay = 'Cash',
              bool points = false,
              String? by}) =>
          SaleTransactionModel(
            id: id,
            dateTime: at,
            itemModels: items ?? [line('sugar', 'Sukari 1kg', 1)],
            totalAmount: returnOf == null ? 1000 : -1000,
            paymentMethod: pay,
            customerId: customer,
            customerName: customer == null ? null : 'Mama $customer',
            servedByName: by ?? 'Neema',
            returnOfId: returnOf,
            pointsMap: points ? const SalePoints(earned: 3).toMap() : null,
          );
      return [
        sale('a1', DateTime(2026, 10, 3, 9), customer: 'juma', points: true),
        sale('a2', DateTime(2026, 11, 30, 23, 59),
            items: [line('rice', 'Mchele', 2), line('sugar', 'Sukari 1kg', 1)]),
        sale('a3', DateTime(2026, 12, 1), customer: 'asha', pay: 'Pay later'),
        sale('a4', DateTime(2026, 12, 15, 12),
            items: [line('soap', 'Sabuni_50%', 1)], by: 'Baraka'),
        sale('r1', DateTime(2026, 12, 16), returnOf: 'a3', customer: 'asha'),
        sale('a5', DateTime(2026, 12, 31, 18), customer: 'juma', points: true),
      ];
    }

    Iterable<String> ids(Iterable<SaleTransaction> list) =>
        list.map((s) => s.id);

    test('SQLite and the plain list give the same answers', () {
      final sales = shop();
      SaleTable.putAll(sales);
      const db = SqliteSales();
      final list = ListSales(() => sales);
      for (final q in <SalesQueries>[db, list]) {
        expect(ids(q.all()), ['a1', 'a2', 'a3', 'a4', 'r1', 'a5'], reason: '$q');
        expect(ids(q.month(DateTime(2026, 12))), ['a3', 'a4', 'r1', 'a5']);
        expect(ids(q.day(DateTime(2026, 11, 30))), ['a2']);
        expect(ids(q.since(DateTime(2026, 12, 16))), ['r1', 'a5']);
        expect(ids(q.latest(2)), ['r1', 'a5']);
        expect(ids(q.withCustomer()), ['a1', 'a3', 'r1', 'a5']);
        expect(ids(q.ofCustomer('juma')), ['a1', 'a5']);
        expect(ids(q.withPoints()), ['a1', 'a5']);
        expect(ids(q.withProduct('rice')), ['a2']);
        expect(q.withProduct('rice').single.items, hasLength(2),
            reason: 'all the lines come along');
        expect(ids(q.withProducts({'rice', 'soap'})), ['a2', 'a4']);
        expect(q.withProducts({}), isEmpty);
        expect(ids(q.withProductNamed('sabuni_5')), ['a4']);
        expect(ids(q.withProductNamed('MCHELE')), ['a2']);
        expect(ids(q.returnsOf('a3')), ['r1']);
        expect(q.byId('a4')!.servedByName, 'Baraka');
        expect(q.byId('nope'), isNull);
        expect(q.count, 6);
        expect(q.isEmpty, isFalse);
        expect(q.countIn(DateTime(2026, 12), DateTime(2027)), 4);
        expect(q.countMatching('baraka'), 1);
        expect(q.countMatching('mama'), 4);
        expect(q.countMatching('sukari'), 5);
        expect(q.countMatching('50%'), 1, reason: '% is a plain letter here');
        expect(q.countMatching('#${SaleTransaction.receiptNumberOf('a2')}'), 1);
        expect(q.countMatching(''), 6);
        final money = q.money();
        expect(money.map((m) => m.total), [1000, 1000, 1000, 1000, -1000, 1000]);
        expect(money[2].payment, 'Pay later');
        expect(money[4].isReturn, isTrue);
      }
    });

    test('answers change as soon as the sales do', () {
      SaleTable.putAll(shop());
      final before = SaleTable.month(DateTime(2026, 12));
      expect(identical(before, SaleTable.month(DateTime(2026, 12))), isTrue,
          reason: 'remembered while nothing changes');
      expect(() => (before as List).add(before.first), throwsUnsupportedError,
          reason: 'shared, so nobody may change it');
      SaleTable.put(_sale('new', DateTime(2026, 12, 20)));
      expect(ids(SaleTable.month(DateTime(2026, 12))), contains('new'));
      expect(SaleTable.count, 7);
      SaleTable.delete('new');
      expect(SaleTable.count, 6);
      AppDb.openInMemory();
      expect(SaleTable.isEmpty, isTrue, reason: 'another database');
    });
  });

  group('moving from Hive', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('trezora_move_');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(2)) {
        Hive.registerAdapter(SaleTransactionModelAdapter());
      }
      if (!Hive.isAdapterRegistered(3)) {
        Hive.registerAdapter(SaleItemModelAdapter());
      }
    });
    tearDown(() async {
      AppDb.close();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('every sale moves over once, and the Hive file stays', () async {
      final box = await Hive.openBox<SaleTransactionModel>(
          HiveDatabase.salesBoxName);
      await box.putAll({
        for (var i = 0; i < 50; i++)
          's$i': _sale('s$i', DateTime(2026, 1, 1).add(Duration(hours: i))),
      });
      AppDb.openIn(dir.path);
      expect(HiveMove.sales(box), 50);
      expect(SaleTable.count, 50);
      expect(SaleTable.byId('s7'), box.get('s7'));
      expect(HiveMove.moved(HiveMove.salesKey), isTrue);

      // A sale made after the move is not overwritten or doubled.
      SaleTable.put(_sale('after', DateTime(2026, 6, 1)));
      expect(HiveMove.sales(box), isNull, reason: 'done before');
      expect(SaleTable.count, 51);
      expect(box.length, 50, reason: 'Hive kept as a safety copy');
      await box.close();
      expect(File('${dir.path}/${HiveDatabase.salesBoxName}.hive').existsSync(),
          isTrue);

      // Opening again later: still moved, still there.
      AppDb.openIn(dir.path);
      expect(HiveMove.moved(HiveMove.salesKey), isTrue);
      expect(SaleTable.count, 51);
    });

    test('an empty shop is marked moved too', () async {
      final box = await Hive.openBox<SaleTransactionModel>(
          HiveDatabase.salesBoxName);
      AppDb.openIn(dir.path);
      expect(HiveMove.sales(box), 0);
      expect(HiveMove.moved(HiveMove.salesKey), isTrue);
    });
  });

  group('boxes of maps in SQLite', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('trezora_box_');
      AppDb.openIn(dir.path);
    });
    tearDown(() async {
      SqlBox.forget();
      AppDb.close();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('works like the Hive box it replaces', () async {
      final box = SqlBox.of('inventory');
      expect(identical(box, SqlBox.of('inventory')), isTrue);
      final events = <BoxEvent>[];
      final sub = box.watch().listen(events.add);
      await box.put('m:2', {'id': '2', 'qty': 1.0, 'lines': [1, 'a', null]});
      await box.put('m:1', {'id': '1', 'when': DateTime(2026, 12, 31, 8)});
      await box.putAll({'s:1': {'name': 'Bakhresa'}, 'o:1': {'total': 5}});
      expect(box.keys, ['m:1', 'm:2', 'o:1', 's:1'], reason: 'sorted as Hive');
      expect(box.length, 4);
      expect(box.get('m:2'), {'id': '2', 'qty': 1.0, 'lines': [1, 'a', null]});
      expect((box.get('m:2') as Map)['qty'], isA<double>());
      expect((box.get('m:1') as Map)['when'], DateTime(2026, 12, 31, 8));
      expect(box.get('none', defaultValue: 7), 7);
      expect(box.containsKey('s:1'), isTrue);
      await box.delete('o:1');
      await box.delete('o:1');
      await box.deleteAll(['s:1', 'nope']);
      expect(box.keys, ['m:1', 'm:2']);
      await Future<void>.delayed(Duration.zero);
      expect(events.map((e) => '${e.key}${e.deleted ? '-' : '+'}'),
          ['m:2+', 'm:1+', 's:1+', 'o:1+', 'o:1-', 's:1-']);
      await sub.cancel();

      // Still there after the database is opened again (a restart).
      SqlBox.forget();
      AppDb.openIn(dir.path);
      final again = SqlBox.of('inventory');
      expect(identical(again, box), isFalse);
      expect(again.keys, ['m:1', 'm:2']);
      expect((again.get('m:1') as Map)['when'], DateTime(2026, 12, 31, 8));
      expect(SqlBox.of('invoices').isEmpty, isTrue, reason: 'each box apart');
      expect(await again.clear(), 2);
      expect(again.isEmpty, isTrue);
    });

    test('a value it cannot hold is refused, and nothing is half saved',
        () async {
      final box = SqlBox.of('inventory');
      await box.put('a', {'n': 1});
      await expectLater(
          box.putAll({'b': {'n': 2}, 'c': {'n': Object()}}), throwsA(anything));
      expect(box.keys, ['a']);
      expect(() => box.put(1, {}), throwsArgumentError);
      SqlBox.forget();
      expect(SqlBox.of('inventory').keys, ['a']);
    });

    test('a box written while closed for a business switch is refused',
        () async {
      final box = SqlBox.of('inventory');
      AppDb.openInMemory();
      expect(SqlBox.of('inventory').isEmpty, isTrue, reason: 'other business');
      expect(box.isOpen, isFalse);
      await expectLater(box.put('x', {}), throwsA(isA<HiveError>()));
    });

    test('a Hive box moves over once, and the Hive file stays', () async {
      Hive.init(dir.path);
      final hive = await Hive.openBox(HiveDatabase.inventoryBoxName);
      final move = StockMove(
          id: 'd1',
          productId: 'p1',
          productName: 'Sukari',
          kind: StockMoveKind.parse('received'),
          quantity: 12,
          unitCost: 2500,
          time: DateTime(2026, 12, 30, 10),
          expiry: DateTime(2027, 6, 1),
          batchNo: 'L7');
      await hive.putAll({
        'm:d1': move.toMap(),
        's:x': {'id': 'x', 'name': 'Azam', 'phone': ''},
      });
      expect(HiveMove.box(HiveDatabase.inventoryBoxName, hive), 2);
      expect(HiveMove.box(HiveDatabase.inventoryBoxName, hive), isNull);
      final store = InventoryStore(SqlBox.of(HiveDatabase.inventoryBoxName));
      final back = store.moves().single;
      expect(back.toMap(), move.toMap());
      expect(back.expiry, DateTime(2027, 6, 1));
      expect(store.suppliers().single.name, 'Azam');
      expect(hive.length, 2, reason: 'Hive kept as a safety copy');
    });
  });
}
