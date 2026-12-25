import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/purchase_order.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/inventory/presentation/pages/deliveries_page.dart';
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
      barcode: '1',
      price: 3500,
      costPrice: 3000,
      stock: 4,
      trackStock: true),
  Product(
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '2',
      price: 16000,
      costPrice: 14000,
      stock: 10,
      trackStock: true),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;
  late String orderId;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_deliveries_test');
    Hive.init(hiveDir.path);
    for (final name in [
      HiveDatabase.settingsBoxName,
      HiveDatabase.inventoryBoxName,
      HiveDatabase.safetyBoxName,
      HiveDatabase.dayBookBoxName,
    ]) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    final cubit = InventoryCubit(
        products: MemoryProductRepository(_products.toList()),
        store: InventoryStore());
    await cubit.receive(
      lines: [
        ReceiveLine(_products[0], 24, 3000),
        ReceiveLine(_products[1], 5, 14000),
      ],
      supplier: const Supplier(id: 's1', name: 'Azam Wholesale'),
      note: 'Invoice 1182',
      time: DateTime.now().subtract(const Duration(hours: 2)),
    );
    final order = PurchaseOrder.create(
      number: cubit.nextOrderNumber,
      supplier: const Supplier(id: 's2', name: 'Bakhresa'),
      expected: DateTime.now().add(const Duration(days: 2)),
      lines: const [
        OrderLine(
            productId: 'rice',
            productName: 'Rice 5kg',
            unit: 'Piece',
            quantity: 10,
            unitCost: 14000),
      ],
    );
    orderId = order.id;
    await cubit.saveOrder(order);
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
    testWidgets('receive stock page: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/received');

      // A page first, not the form.
      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('receive-window'), findsNothing);
      expect(_key('delivery-0'), findsOneWidget);
      expect(find.text('Azam Wholesale'), findsOneWidget);
      expect(find.textContaining('Invoice 1182'), findsOneWidget);
      expect(find.text('TZS 142,000'), findsWidgets); // 24×3,000 + 5×14,000
      expect(_key('waiting-$orderId'), findsOneWidget);
      expectNoOverflow(tester, 'receive stock page');
      await screenshot(tester, app.shot, 'desktop_deliveries_$name');

      // The button opens the window over the page; Esc goes back to it.
      await tester.tap(_key('deliveries-receive'));
      await tester.pumpAndSettle();
      expect(_key('receive-window'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_key('receive-window'), findsNothing);
      expect(app.router.state.uri.path, '/inventory/received');

      // A waiting order is received from its row.
      await tester.ensureVisible(_key('receive-order-$orderId'));
      await tester.pumpAndSettle();
      await tester.tap(_key('receive-order-$orderId'));
      await tester.pumpAndSettle();
      expect(_key('receive-window'), findsOneWidget);
      expect(find.text('Rice 5kg'), findsWidgets);
    });
  }

  testWidgets('the side menu opens the page, not the form', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/inventory/orders');
    await tester.tap(find.text('Receive stock').first);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/inventory/received');
    expect(_key('receive-window'), findsNothing);
  });

  test('a delivery is the products received together', () {
    final at = DateTime(2026, 12, 1, 10);
    StockMove move(String id, DateTime time, {String? supplier}) =>
        StockMove.create(
          productId: id,
          productName: id,
          kind: StockMoveKind.received,
          quantity: 2,
          unitCost: 100,
          supplierName: supplier,
          time: time,
        );
    final list = Delivery.of([
      move('a', at, supplier: 'X'),
      move('b', at, supplier: 'X'),
      move('c', at.add(const Duration(minutes: 5))),
    ]);
    expect(list.length, 2);
    expect(list.first.moves.single.productId, 'c');
    expect(list.last.amount, 400);
    expect(list.last.units, 4);
  });
}
