import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/app_files.dart';
import 'package:billing_app/core/data/businesses.dart';
import 'package:billing_app/core/data/hive_bytes.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/go_back.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/backup/backup_service.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
// ignore: implementation_imports
import 'package:hive/src/binary/binary_reader_impl.dart';
// ignore: implementation_imports
import 'package:hive/src/binary/binary_writer_impl.dart';

/// The browser's side of the app, tried here with [onWeb] on.

ProductModel _product(String id, {String? photo}) => ProductModel(
    id: id, name: 'Soda $id', barcode: id, price: 1500, stock: 4, imagePath: photo);

void _adapters() {
  void add<T>(TypeAdapter<T> a) {
    if (!Hive.isAdapterRegistered(a.typeId)) Hive.registerAdapter<T>(a);
  }

  add(ProductModelAdapter());
  add(ShopModelAdapter());
  add(SaleItemModelAdapter());
  add(SaleTransactionModelAdapter());
  add(ExpenseModelAdapter());
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('web_version');
    Hive.init(dir.path);
    _adapters();
    onWeb = true;
    HiveDatabase.webDatabaseRoot = '${dir.path}/sqlite';
    await Hive.openBox(HiveDatabase.businessesBoxName);
    await AppFiles.init();
    await HiveDatabase.openBusiness('');
  });

  tearDown(() async {
    await HiveDatabase.closeBusiness();
    await Hive.close();
    onWeb = false;
    await dir.delete(recursive: true);
  });

  test('two businesses keep their data apart', () async {
    final second = Businesses.folderOf('k2');
    await HiveDatabase.productBox.put('1', _product('1'));
    await HiveDatabase.settingsBox.put('note', 'first');

    await HiveDatabase.closeBusiness();
    await HiveDatabase.openBusiness(second);
    expect(HiveDatabase.productBox.isEmpty, isTrue);
    expect(HiveDatabase.settingsBox.get('note'), isNull);
    await HiveDatabase.productBox.put('9', _product('9'));
    await HiveDatabase.settingsBox.put('note', 'second');

    await HiveDatabase.closeBusiness();
    await HiveDatabase.openBusiness('');
    expect(HiveDatabase.productBox.keys, ['1']);
    expect(HiveDatabase.settingsBox.get('note'), 'first');

    // Forgetting the second leaves the first alone.
    await AppFiles.write('/trezora/$second/product_photos/a.jpg', [1]);
    await AppFiles.write('/trezora/product_photos/b.jpg', [2]);
    await HiveDatabase.deleteBusiness(second);
    expect(AppFiles.exists('/trezora/$second/product_photos/a.jpg'), isFalse);
    expect(AppFiles.exists('/trezora/product_photos/b.jpg'), isTrue);
    await HiveDatabase.closeBusiness();
    await HiveDatabase.openBusiness(second);
    expect(HiveDatabase.productBox.isEmpty, isTrue);
  });

  test('boxes are only opened by name through HiveDatabase', () {
    // Hive.box('products') would be the first business's in a browser.
    final wrong = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          if (!f.path.endsWith('hive_database.dart') &&
              RegExp(r'\bHive\.(box|isBoxOpen)[<(]')
                  .hasMatch(f.readAsStringSync()))
            f.path,
    ];
    expect(wrong, isEmpty);
  });

  test('files are kept, listed and deleted', () async {
    await AppFiles.write('/a/one.jpg', [1, 2]);
    await AppFiles.write('/a/deep/two.jpg', [3]);
    expect(AppFiles.exists('/a/one.jpg'), isTrue);
    expect(await AppFiles.read('/a/one.jpg'), [1, 2]);
    expect(AppFiles.list('/a'), ['/a/one.jpg']);
    await AppFiles.delete('/a/one.jpg');
    expect(AppFiles.exists('/a/one.jpg'), isFalse);
    expect(AppFiles.read('/a/one.jpg'), throwsStateError);
    await AppFiles.deleteFolder('/a');
    expect(AppFiles.exists('/a/deep/two.jpg'), isFalse);
  });

  test('a box is written exactly as a phone writes it', () async {
    final entries = <dynamic, dynamic>{
      'p': _product('p'),
      7: 'text',
      'map': {'a': 1.5, 'b': null, 'when': DateTime(2026, 12, 21)},
      'bytes': Uint8List.fromList([1, 2, 3]),
    };
    final box = await Hive.openBox('real_file');
    await box.putAll(entries);
    final path = box.path!;
    await box.close();
    expect(hiveFileBytes(entries), await File(path).readAsBytes());
  });

  test('a backup keeps data and photos, and restores', () async {
    const photo = '/trezora/product_photos/x.jpg';
    await AppFiles.write(photo, [9, 8, 7]);
    await HiveDatabase.productBox.put('1', _product('1', photo: photo));
    final bytes = await BackupService.create(password: 'siri');
    expect(BackupService.readInfo(bytes).photos, 1);

    await HiveDatabase.productBox.clear();
    await HiveDatabase.productBox.put('2', _product('2'));
    await AppFiles.delete(photo);
    await BackupService.restore(bytes, password: 'siri');

    expect(HiveDatabase.productBox.keys, ['1']);
    expect(HiveDatabase.productBox.get('1')!.imagePath, photo);
    expect(await AppFiles.read(photo), [9, 8, 7]);
    // What was there before is kept as a restore point.
    final points = await BackupService.restorePoints();
    expect(points.single.beforeRestore, isTrue);
    await BackupService.restore(await AppFiles.read(points.single.file.path));
    expect(HiveDatabase.productBox.keys, ['2']);
  });

  test('whole numbers saved by a browser open on a phone', () {
    // A browser can't tell 1000.0 from 1000, and saves the second.
    T read<T>(TypeAdapter<T> adapter, List<Object?> fields) {
      final w = BinaryWriterImpl(Hive)..writeByte(fields.length);
      for (final (i, f) in fields.indexed) {
        w
          ..writeByte(i)
          ..write(f);
      }
      return adapter.read(BinaryReaderImpl(w.toBytes(), Hive));
    }

    final when = DateTime(2026);
    final expense = read(ExpenseModelAdapter(),
        ['e', 'Rent', '', 1000, when, 'Rent', 'one_time', 'none', null]);
    expect(expense.amount, 1000.0);
    final sale = read(SaleTransactionModelAdapter(),
        ['s', when, <SaleItemModel>[], 3500, 'Cash', 500]);
    expect((sale.totalAmount, sale.discountAmount), (3500.0, 500.0));
  });

  testWidgets('back always leads somewhere', (tester) async {
    Widget page(String name) => Builder(
        builder: (context) => TextButton(
            onPressed: () => context.goBack('/list'), child: Text(name)));
    final router = GoRouter(initialLocation: '/item', routes: [
      GoRoute(path: '/list', builder: (_, __) => page('list')),
      GoRoute(path: '/item', builder: (_, __) => page('item')),
      GoRoute(path: '/home', builder: (_, __) => page('home')),
    ]);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    // Opened by its address: nothing behind it.
    await tester.tap(find.text('item'));
    await tester.pumpAndSettle();
    expect(find.text('list'), findsOneWidget);

    // Opened from another page: back to that one.
    router.go('/home');
    await tester.pumpAndSettle();
    router.push('/item');
    await tester.pumpAndSettle();
    await tester.tap(find.text('item'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  test('pages never go back without checking there is a page behind', () {
    // goBack() does; a plain pop() of a refreshed page breaks later clicks.
    final wrong = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (final (i, line) in lines.indexed) {
        if (!line.contains('context.pop(')) continue;
        final near = lines.sublist(i < 2 ? 0 : i - 2, i + 1).join();
        if (!near.contains('canPop') && !f.path.endsWith('list_page.dart') &&
            !f.path.endsWith('sales_page.dart')) {
          wrong.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(wrong, isEmpty);
  });
}
