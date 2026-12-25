import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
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
      stock: 12,
      trackStock: true),
  Product(
      id: 'oil',
      name: 'Cooking oil 1L',
      barcode: '1003',
      price: 6000,
      costPrice: 5200,
      stock: 8,
      trackStock: true),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_places_test');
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
    await cubit.addPlace('Godown');
    await cubit.moveStock({_products[0]: 25, _products[1]: 4},
        from: null, to: store);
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
    testWidgets('stock places: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/places');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('place-shop'), findsOneWidget);
      // 25 sugar × 3,000 + 4 rice × 14,000 in the store room.
      expect(
          find.descendant(
              of: _key('places-outside'), matching: find.text('TZS 131,000')),
          findsOneWidget);
      expectNoOverflow(tester, 'places');
      await screenshot(tester, app.shot, 'desktop_places_$name');

      // The store room: its stock as a table.
      final room = find.ancestor(
          of: find.text('Store room'), matching: find.byType(InkWell));
      await tester.tap(room.first);
      await tester.pumpAndSettle();
      expect(_key('place-page'), findsOneWidget);
      expect(_key('place-row-sugar'), findsOneWidget);
      expect(_key('place-row-oil'), findsNothing);
      expectNoOverflow(tester, 'store room');
      await screenshot(tester, app.shot, 'desktop_place_$name');

      // Move opens as a window, from the store room.
      await tester.tap(_key('place-move'));
      await tester.pumpAndSettle();
      expect(_key('move-window'), findsOneWidget);
      expect(find.descendant(
              of: _key('move-from'), matching: find.text('Store room')),
          findsOneWidget);
      expect(_key('move-all'), findsOneWidget);
      await tester.tap(_key('move-all'));
      await tester.pumpAndSettle();
      expect(_key('move-line-1'), findsOneWidget);
      expectNoOverflow(tester, 'move window');
      await screenshot(tester, app.shot, 'desktop_move_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_key('move-window'), findsNothing);
      expect(_key('place-page'), findsOneWidget);
    });
  }

  testWidgets('moving stock back to the shop', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/inventory/places');
    await tester.tap(_key('move-stock'));
    await tester.pumpAndSettle();
    expect(_key('move-window'), findsOneWidget);
    // From the shop: oil is there.
    await tester.showKeyboard(_key('move-search'));
    await tester.enterText(_key('move-search'), 'Cooking');
    await tester.pumpAndSettle();
    await tester.tap(_key('move-result-oil'));
    await tester.pumpAndSettle();
    expect(_key('move-line-0'), findsOneWidget);
    await tester.enterText(_key('move-qty-0'), '3');
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(_key('move-window'), findsNothing);
    expect(app.router.state.uri.path, '/inventory/places');
    expect(find.text('3'), findsWidgets);
  });
}
