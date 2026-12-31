@Tags(['load'])
library;

import 'dart:io';
import 'dart:math';

import 'package:billing_app/core/db/app_db.dart';
import 'package:billing_app/core/db/hive_move.dart';
import 'package:billing_app/core/db/sql_box.dart';
import 'package:billing_app/core/db/sale_table.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/sales/presentation/dashboard_summary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

/// How the app's storage copes with a big shop: 10,000 products and
/// 100,000 sales (about 3 years at 90 sales a day). Slow, so it only runs
/// when asked:
///
///   flutter test test/load --run-skipped -t load
///
/// Works in its own temporary folder, never in the shop's data.
const _products = 10000;
const _sales = 100000;
const _days = 3 * 365;

String _mb(int bytes) => '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

Future<Duration> _time(Future<void> Function() body) async {
  final watch = Stopwatch()..start();
  await body();
  return watch.elapsed;
}

String _ms(Duration d) => '${d.inMilliseconds} ms';

List<ProductModel> fakeProducts() => [
      for (var i = 0; i < _products; i++)
        ProductModel(
          id: 'p$i',
          name: 'Product number $i',
          barcode: (6000000000000 + i).toString(),
          price: 1000.0 + (i % 50) * 250,
          stock: (i % 200).toDouble(),
          costPrice: 800.0 + (i % 50) * 200,
          category: 'Group ${i % 25}',
        ),
    ];

List<SaleTransactionModel> fakeSales(DateTime now) {
  final r = Random(7);
  final start = now.subtract(const Duration(days: _days));
  return [
    for (var i = 0; i < _sales; i++)
      () {
        final items = [
          for (var k = 0; k < 1 + r.nextInt(4); k++)
            () {
              final p = r.nextInt(_products);
              final qty = 1.0 + r.nextInt(3);
              final price = 1000.0 + (p % 50) * 250;
              return SaleItemModel(
                productId: 'p$p',
                productName: 'Product number $p',
                price: price,
                quantity: qty,
                total: price * qty,
                costPrice: 800.0 + (p % 50) * 200,
              );
            }(),
        ];
        return SaleTransactionModel(
          id: 's$i',
          dateTime: start.add(Duration(minutes: (i * _days * 24 * 60) ~/ _sales)),
          itemModels: items,
          totalAmount: items.fold(0.0, (a, b) => a + b.total),
          paymentMethod: i % 3 == 0 ? 'Mobile money' : 'Cash',
          customerId: i % 4 == 0 ? 'c${i % 500}' : null,
          customerName: i % 4 == 0 ? 'Customer ${i % 500}' : null,
          servedById: 'u1',
          servedByName: 'Owner',
        );
      }(),
  ];
}

void main() {
  test('Hive with a big shop', () async {
    final dir = await Directory.systemTemp.createTemp('trezora_load_');
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(ProductModelAdapter());
    }
    if (!Hive.isAdapterRegistered(3)) {
      Hive.registerAdapter(SaleItemModelAdapter());
    }
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(SaleTransactionModelAdapter());
    }
    final now = DateTime.now();
    final report = <String>[];

    // Fill once, then close, as if the app had been used for years.
    final products = fakeProducts();
    final sales = fakeSales(now);
    final fill = await _time(() async {
      final p = await Hive.openBox<ProductModel>('products');
      await p.putAll({for (final x in products) x.id: x});
      final s = await Hive.openBox<SaleTransactionModel>('sales');
      for (var i = 0; i < sales.length; i += 5000) {
        await s.putAll({
          for (final x in sales.skip(i).take(5000)) x.id: x,
        });
      }
      await Hive.close();
    });
    report.add('fill (one time): ${_ms(fill)}');
    int size(String name) => File('${dir.path}/$name.hive').lengthSync();
    report.add('products file: ${_mb(size('products'))}, '
        'sales file: ${_mb(size('sales'))}');

    // Start-up: what the app does each time it opens.
    final before = ProcessInfo.currentRss;
    late Box<SaleTransactionModel> salesBox;
    final open = await _time(() async {
      await Hive.openBox<ProductModel>('products');
      salesBox = await Hive.openBox<SaleTransactionModel>('sales');
    });
    report.add('open products + sales (start-up): ${_ms(open)}');
    report.add('memory taken by the open boxes: '
        '${_mb(ProcessInfo.currentRss - before)}');

    late List<SaleTransactionModel> all;
    final list = await _time(() async => all = salesBox.values.toList());
    report.add('load every sale (SalesBloc): ${_ms(list)}');

    late DashboardSummary summary;
    final dash = await _time(() async => summary = DashboardSummary.compute(
        sales: all, expenses: const [], month: now, now: now));
    report.add('dashboard for this month: ${_ms(dash)}');

    final day = DateTime(now.year, now.month, now.day);
    final today = await _time(() async => salesBox.values
        .where((s) => !s.dateTime.isBefore(day))
        .toList());
    report.add("today's sales only: ${_ms(today)}");

    final code = (6000000000000 + 9876).toString();
    final products2 = Hive.box<ProductModel>('products');
    final find = await _time(() async =>
        products2.values.firstWhere((p) => p.barcode == code));
    report.add('find one barcode among products: ${_ms(find)}');

    expect(all, hasLength(_sales));
    expect(summary.saleCount, greaterThan(0));
    // ignore: avoid_print
    print('\n=== Hive, $_products products, $_sales sales ===\n'
        '${report.join('\n')}\n');
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('SQLite with a big shop', () async {
    final dir = await Directory.systemTemp.createTemp('trezora_load_db_');
    addTearDown(() async {
      AppDb.close();
      await dir.delete(recursive: true);
    });
    final now = DateTime.now();
    final report = <String>[];
    final sales = fakeSales(now);

    final fill = await _time(() async {
      AppDb.openIn(dir.path);
      for (var i = 0; i < sales.length; i += 5000) {
        SaleTable.putAll(sales.skip(i).take(5000));
      }
      AppDb.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      AppDb.close();
    });
    report.add('fill (one time): ${_ms(fill)}');
    report.add('database file: '
        '${_mb(File('${dir.path}/${AppDb.fileName}').lengthSync())}');

    final before = ProcessInfo.currentRss;
    final open = await _time(() async => AppDb.openIn(dir.path));
    report.add('open (start-up): ${_ms(open)}');
    report.add('memory taken by the open database: '
        '${_mb(ProcessInfo.currentRss - before)}');

    final month = DateTime(now.year, now.month);
    late List<SaleTransactionModel> twoMonths;
    late DashboardSummary summary;
    final dash = await _time(() async {
      // The dashboard needs this month and the one before.
      twoMonths = SaleTable.between(
          DateTime(month.year, month.month - 1), DateTime(month.year, month.month + 1));
      summary = DashboardSummary.compute(
          sales: twoMonths, expenses: const [], month: now, now: now);
    });
    report.add('dashboard for this month (read + add up): ${_ms(dash)}');

    final day = DateTime(now.year, now.month, now.day);
    final today = await _time(() async =>
        SaleTable.between(day, day.add(const Duration(days: 1))));
    report.add("today's sales only: ${_ms(today)}");

    late List<SaleTransactionModel> all;
    final list = await _time(() async => all = SaleTable.all());
    report.add('load every sale (only if a screen still asks): ${_ms(list)}');

    expect(all, hasLength(_sales));
    expect(summary.saleCount, greaterThan(0));
    // ignore: avoid_print
    print('\n=== SQLite, $_sales sales ===\n${report.join('\n')}\n');
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('Hive with the rest of a big shop (3 years)', () async {
    // Generous guesses for a busy shop: deliveries and counts, invoices,
    // credit payments, days and attendance, and the activity log (which
    // keeps 180 days). Each a map of about a dozen fields, as stored now.
    const sizes = {
      'inventory': 6000,
      'invoices': 5000,
      'customers': 4000,
      'day_book': 7000,
      'safety': 15000,
    };
    final dir = await Directory.systemTemp.createTemp('trezora_load_maps_');
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    Map<String, dynamic> row(int i) => {
          'id': 'id-$i-${i * 7919}',
          'product_id': 'p${i % 10000}',
          'product_name': 'Product number ${i % 10000}',
          'quantity': (i % 20) + 1.5,
          'amount': 1000.0 * (i % 50),
          'time': DateTime(2024).add(Duration(minutes: i * 13)).toIso8601String(),
          'note': i % 3 == 0 ? 'Delivered by the usual supplier' : '',
          'by_id': 'u${i % 5}',
          'by_name': 'Worker ${i % 5}',
          'method': i.isEven ? 'Cash' : 'Mobile money',
          'kind': 'received',
          'lines': [
            for (var k = 0; k < 2; k++) {'name': 'Line $k', 'qty': k + 1.0},
          ],
        };
    for (final MapEntry(:key, :value) in sizes.entries) {
      final box = await Hive.openBox(key);
      await box.putAll({for (var i = 0; i < value; i++) 'x:$i': row(i)});
    }
    await Hive.close();
    var bytes = 0;
    for (final name in sizes.keys) {
      bytes += File('${dir.path}/$name.hive').lengthSync();
    }

    final before = ProcessInfo.currentRss;
    final open = await _time(() async {
      for (final name in sizes.keys) {
        await Hive.openBox(name);
      }
    });
    final total = sizes.values.fold(0, (a, b) => a + b);
    // ignore: avoid_print
    print('\n=== Hive, the rest: $total records in ${sizes.length} boxes ===\n'
        'files: ${_mb(bytes)}\n'
        'open (start-up): ${_ms(open)}\n'
        'memory taken: ${_mb(ProcessInfo.currentRss - before)}\n');

    // The same records moved into SQLite, then opened as after a restart.
    AppDb.openIn(dir.path);
    final move = await _time(() async {
      for (final name in sizes.keys) {
        HiveMove.box(name, Hive.box(name));
      }
    });
    await Hive.close();
    SqlBox.forget();
    AppDb.close();
    final before2 = ProcessInfo.currentRss;
    final open2 = await _time(() async {
      AppDb.openIn(dir.path);
      for (final name in sizes.keys) {
        SqlBox.of(name).length;
      }
    });
    final put = await _time(() async {
      for (var i = 0; i < 100; i++) {
        await SqlBox.of('inventory').put('m:new$i', row(i));
      }
    });
    // ignore: avoid_print
    print('=== SQLite, the rest ===\n'
        'one-time move: ${_ms(move)}\n'
        'database file: ${_mb(File(AppDb.path!).lengthSync())}\n'
        'open (start-up): ${_ms(open2)}\n'
        'memory taken: ${_mb(ProcessInfo.currentRss - before2)}\n'
        'save one record: ${put.inMicroseconds ~/ 100} µs\n');
    SqlBox.forget();
    AppDb.close();
  }, timeout: const Timeout(Duration(minutes: 10)));
}
