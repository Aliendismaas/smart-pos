import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(
      id: 'milk',
      name: 'Fresh milk 500ml',
      barcode: '1',
      price: 1500,
      costPrice: 1100,
      stock: 60,
      trackStock: true),
  Product(
      id: 'bread',
      name: 'Bread',
      barcode: '2',
      price: 2500,
      costPrice: 1800,
      stock: 30,
      trackStock: true),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_expiry_test');
    Hive.init(hiveDir.path);
    for (final name in [
      HiveDatabase.settingsBoxName,
      HiveDatabase.inventoryBoxName,
      HiveDatabase.safetyBoxName,
    ]) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final store = InventoryStore();
    StockMove move(String id, String name, double q, int days, String no) =>
        StockMove.create(
          productId: id,
          productName: name,
          kind: StockMoveKind.received,
          quantity: q,
          expiry: day.add(Duration(days: days)),
          batchNo: no,
          time: now.subtract(const Duration(days: 20)),
        );
    for (final m in [
      move('milk', 'Fresh milk 500ml', 20, -2, 'M-101'),
      move('milk', 'Fresh milk 500ml', 25, 5, 'M-102'),
      move('bread', 'Bread', 10, -1, ''),
      move('bread', 'Bread', 12, 120, 'B-7'),
    ]) {
      await store.saveMove(m);
    }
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
    testWidgets('expiry: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory/expiry');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      // Expired is shown first when there is any.
      expect(find.text('Fresh milk 500ml'), findsOneWidget);
      expect(find.text('Bread'), findsOneWidget);
      expect(_key('write-off-expired'), findsOneWidget);
      expectNoOverflow(tester, 'expiry');
      await screenshot(tester, app.shot, 'desktop_expiry_$name');

      await tester.tap(_key('expiry-soon'));
      await tester.pumpAndSettle();
      expect(find.text('M-102'), findsOneWidget);
      expect(_key('write-off-expired'), findsNothing);

      await tester.tap(_key('expiry-later'));
      await tester.pumpAndSettle();
      expect(find.text('B-7'), findsOneWidget);

      // Search narrows the rows.
      await tester.tap(_key('expiry-expired'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('expiry-search'), 'bread');
      await tester.pumpAndSettle();
      expect(find.text('Fresh milk 500ml'), findsNothing);
      expect(find.text('Bread'), findsOneWidget);
      expectNoOverflow(tester, 'expiry search');
    });
  }
}
