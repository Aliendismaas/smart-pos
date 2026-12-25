import 'dart:convert';
import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/table_reader.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/inventory/presentation/pages/import_products_page.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/memory_products.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(
      id: 'sugar',
      name: 'Sugar 1kg',
      barcode: '1001',
      price: 3500,
      costPrice: 3000,
      stock: 40,
      trackStock: true),
  Product(
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '1002',
      price: 16000,
      costPrice: 14000,
      stock: 3,
      trackStock: true),
  Product(
      id: 'oil',
      name: 'Cooking oil 1L',
      barcode: '1003',
      price: 6000,
      costPrice: 5200,
      stock: 0,
      trackStock: true),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_stock_tools');
    Hive.init(hiveDir.path);
    for (final name in [
      HiveDatabase.settingsBoxName,
      HiveDatabase.inventoryBoxName,
      HiveDatabase.safetyBoxName,
    ]) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    final cubit = InventoryCubit(
        products: MemoryProductRepository(_products.toList()),
        store: InventoryStore());
    final store = await cubit.addPlace('Store room');
    await cubit.moveStock({_products[0]: 10}, from: null, to: store);
    await cubit.close();
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  setUp(() {
    onWindows = true;
    StaffSession.instance.reset();
  });
  tearDown(() => onWindows = false);

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('stock count: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/count');
      expect(_key('count-page'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expect(_key('count-row-sugar'), findsOneWidget);
      await tester.enterText(_key('count-sugar'), '28');
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: _key('count-progress'), matching: find.text('1 / 3')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('count-different'), matching: find.text('1')),
          findsOneWidget);
      expectNoOverflow(tester, 'count $name');
      await screenshot(tester, app.shot, 'desktop_count_$name');

      await tester.tap(_key('count-show-different'));
      await tester.pumpAndSettle();
      expect(_key('count-row-rice'), findsNothing);
      expect(_key('count-row-sugar'), findsOneWidget);
    });

    testWidgets('stock alerts: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/alerts');
      expect(_key('alerts-page'), findsOneWidget);
      expect(_key('alert-oil'), findsOneWidget);
      expect(_key('alert-rice'), findsOneWidget);
      expect(_key('alert-sugar'), findsNothing);
      expect(_key('order-low'), findsOneWidget);
      expectNoOverflow(tester, 'alerts $name');
      await screenshot(tester, app.shot, 'desktop_alerts_$name');

      await tester.tap(_key('alert-level-rice'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expectNoOverflow(tester, 'alert level $name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/inventory');
    });
  }

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1024, 620), true),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('import products: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final read = ImportFiles.read, pick = ImportFiles.pick;
      addTearDown(() {
        ImportFiles.read = read;
        ImportFiles.pick = pick;
      });
      ImportFiles.read = (bytes) async => TableReader.read(bytes);
      ImportFiles.pick = () async => (
            name: 'stock_list.csv',
            bytes: Uint8List.fromList(utf8.encode(
                'Name,Barcode,Selling price,Qty\n'
                'Sugar 1kg,1001,3800,40\n'
                'Soda 500ml,6209,700,24\n'
                ',,,\n'
                'Soap,6203,800,2\n')),
          );
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/import');
      expect(_key('import-page'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expectNoOverflow(tester, 'import start $name');
      await screenshot(tester, app.shot, 'desktop_import_start_$name');

      await tester.tap(_key('choose-file'));
      await tester.pumpAndSettle();
      expect(_key('import-rows'), findsOneWidget);
      expect(
          find.descendant(
              of: _key('import-count-new'), matching: find.text('2')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('import-count-changed'), matching: find.text('1')),
          findsOneWidget);
      expectNoOverflow(tester, 'import check $name');
      await screenshot(tester, app.shot, 'desktop_import_check_$name');
    });
  }

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1024, 620), true),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('food label: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/products/view/sugar/food');
      await tester.pumpAndSettle();
      expect(_key('food-window'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expect(find.text('Sugar 1kg'), findsWidgets);

      await tester.tap(_key('food-veg-true'));
      await tester.enterText(_key('food-quantity'), '1 kg');
      await tester.enterText(_key('nutrient-energy'), '1.2.3');
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'food label $name');
      await screenshot(tester, app.shot, 'desktop_food_label_$name');

      // A wrong number keeps it open and says so.
      await tester.tap(_key('food-save'));
      await tester.pumpAndSettle();
      expect(_key('food-window'), findsOneWidget);
      expect(find.text('Not valid'), findsOneWidget);

      await tester.enterText(_key('nutrient-energy'), '387');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(_key('food-window'), findsNothing);
      final label = app.repos.products
          .firstWhere((p) => p.id == 'sugar')
          .foodLabel!;
      expect(label.veg, isTrue);
      expect(label.netQuantity, '1 kg');
      expect(label.nutrition['energy'], 387);
    });
  }
}
