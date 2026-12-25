import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/purchase_order.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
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
  Product(id: 'sugar', name: 'Sugar 1kg', barcode: '1', price: 3500),
  Product(id: 'rice', name: 'Rice 5kg', barcode: '2', price: 16000),
  Product(
      id: 'oil',
      name: 'Cooking oil 1L',
      barcode: '3',
      price: 6000,
      costPrice: 5200,
      trackStock: true),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_orders_test');
    Hive.init(hiveDir.path);
    for (final name in [
      HiveDatabase.settingsBoxName,
      HiveDatabase.inventoryBoxName,
      HiveDatabase.safetyBoxName,
    ]) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    final cubit = InventoryCubit(
        products: MemoryProductRepository(_products.toList()), store: InventoryStore());
    final soon = DateTime.now().add(const Duration(days: 3));
    await cubit.saveOrder(PurchaseOrder.create(
      number: cubit.nextOrderNumber,
      supplier: const Supplier(id: 's1', name: 'Azam Wholesale'),
      expected: soon,
      lines: const [
        OrderLine(
            productId: 'sugar',
            productName: 'Sugar 1kg',
            unit: 'Piece',
            quantity: 20,
            unitCost: 3000),
        OrderLine(
            productId: 'rice',
            productName: 'Rice 5kg',
            unit: 'Piece',
            quantity: 5,
            unitCost: 14000),
      ],
    ));
    await cubit.saveOrder(PurchaseOrder.create(
      number: cubit.nextOrderNumber,
      supplier: const Supplier(id: 's2', name: 'Bakhresa'),
      expected: DateTime.now().subtract(const Duration(days: 2)),
      lines: const [
        OrderLine(
            productId: 'rice',
            productName: 'Rice 5kg',
            unit: 'Piece',
            quantity: 10,
            unitCost: 14000),
      ],
    ));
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
    testWidgets('orders: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/orders');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(find.text('Azam Wholesale'), findsOneWidget);
      expect(find.text('Bakhresa'), findsOneWidget);
      expect(_key('orders-late'), findsOneWidget);
      expectNoOverflow(tester, 'orders');
      await screenshot(tester, app.shot, 'desktop_orders_$name');

      // Finished is empty; Coming shows both again.
      await tester.tap(_key('orders-done'));
      await tester.pumpAndSettle();
      expect(find.text('No finished orders'), findsOneWidget);
      await tester.tap(_key('orders-coming'));
      await tester.pumpAndSettle();

      // An order opens as its own page: totals, lines, supplier.
      await tester.tap(find.text('Azam Wholesale'));
      await tester.pumpAndSettle();
      expect(_key('phone-window'), findsNothing);
      expect(_key('order-page'), findsOneWidget);
      expect(
          find.descendant(
              of: _key('order-total'), matching: find.text('TZS 130,000')),
          findsOneWidget);
      expect(_key('order-line-1'), findsOneWidget);
      expect(_key('receive-order'), findsOneWidget);
      expect(
          find.descendant(
              of: _key('order-supplier'), matching: find.text('Azam Wholesale')),
          findsOneWidget);
      expectNoOverflow(tester, 'order page');
      await screenshot(tester, app.shot, 'desktop_order_page_$name');

      // Receiving opens the receive window with the order.
      await tester.tap(_key('receive-order'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/inventory/receive');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_key('order-page'), findsOneWidget);
      await tester.tap(_key('detail-back'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/inventory/orders');
    });
    testWidgets('new order window: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/orders');
      await tester.tap(find.text('New order'));
      await tester.pumpAndSettle();

      // A window over the list, not the phone page.
      expect(_key('order-window'), findsOneWidget);
      expect(_key('order-empty'), findsOneWidget);
      // Oil is out and not on an order, until the first run orders it.
      if (name == '1360_light') expect(_key('add-low'), findsOneWidget);
      expectNoOverflow(tester, 'new order');

      // The search box finds a product; Enter adds it, again adds one more.
      await tester.showKeyboard(_key('order-search'));
      await tester.enterText(_key('order-search'), 'sugar');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(_key('order-line-0'), findsOneWidget);
      if (_key('add-low').evaluate().isNotEmpty) {
        await tester.tap(_key('add-low'));
      } else {
        await tester.enterText(_key('order-search'), 'oil');
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }
      await tester.pumpAndSettle();
      expect(find.text('Cooking oil 1L'), findsOneWidget);
      await tester.enterText(_key('order-qty-1'), '12');
      await tester.pumpAndSettle();
      expect(find.text('TZS 62,400'), findsWidgets); // 12 × 5,200
      expectNoOverflow(tester, 'new order with items');
      await screenshot(tester, app.shot, 'desktop_new_order_$name');

      // Ctrl+S saves it and shows the order.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(_key('order-window'), findsNothing);
      expect(app.router.state.uri.path, startsWith('/inventory/orders/'));
      expect(_key('order-page'), findsOneWidget);
    });
  }
}
