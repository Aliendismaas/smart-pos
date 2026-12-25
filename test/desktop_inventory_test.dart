import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/catalogue/desktop_inventory_page.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

final _products = [
  const Product(
      id: 'coke',
      name: 'Coca-Cola 500ml',
      barcode: '90338052',
      price: 1000,
      costPrice: 800,
      stock: 24,
      trackStock: true,
      category: 'Drinks'),
  const Product(
      id: 'juice',
      name: 'Azam Juice',
      barcode: '6200000000011',
      price: 1500,
      costPrice: 1200,
      stock: 2,
      reorderLevel: 5,
      trackStock: true,
      category: 'Drinks'),
  const Product(
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '6200000000035',
      price: 18000,
      costPrice: 16000,
      stock: 0,
      trackStock: true),
  const Product(
      id: 'soap',
      name: 'Soap bar',
      barcode: '6200000000042',
      price: 1000,
      stock: 10,
      trackStock: true),
  // Not counted: not on the inventory page.
  const Product(
      id: 'bread', name: 'Bread', barcode: '6001234500017', price: 2500),
];

SaleTransaction _sale(String id, String productId, String name, int qty,
        DateTime at) =>
    SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
          productId: productId,
          productName: name,
          price: 1000,
          quantity: qty.toDouble(),
          total: qty * 1000,
          costPrice: 800,
        ),
      ],
      totalAmount: qty * 1000,
      discountAmount: 0,
      paymentMethod: 'Cash',
    );

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _row(String id) => find.byKey(ValueKey('inv-row-$id'));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_inventory_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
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

  final now = DateTime.now();
  final sales = [
    _sale('s1', 'coke', 'Coca-Cola 500ml', 6,
        now.subtract(const Duration(days: 2))),
    // Too old to count in the last 30 days.
    _sale('s2', 'coke', 'Coca-Cola 500ml', 9,
        now.subtract(const Duration(days: 45))),
  ];

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('inventory stock: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, sales: sales, initialLocation: '/inventory');
      expect(find.byType(DesktopInventoryPage), findsOneWidget);
      expectNoOverflow(tester, 'inventory');
      await screenshot(tester, app.shot, 'desktop_inventory_$name');

      // 24×800 + 2×1,200; rice has none, soap has no cost.
      expect(find.text('TZS 21,600'), findsWidgets);
      expect(find.byKey(const ValueKey('inv-no-cost')), findsOneWidget);
      // Counted products only.
      await tester.scrollUntilVisible(_row('soap'), 200,
          scrollable: find.byType(Scrollable).last);
      expect(find.byKey(_rowKey('bread'), skipOffstage: false), findsNothing);

      // Restock card: juice is low, rice is out.
      await _tap(tester, find.byKey(const ValueKey('inv-restock')));
      expect(find.byKey(_rowKey('coke'), skipOffstage: false), findsNothing);
      expect(find.byKey(_rowKey('juice'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(_rowKey('rice'), skipOffstage: false), findsOneWidget);

      await _tap(tester, find.byKey(const ValueKey('inv-filter-all')));
      await tester.enterText(find.byKey(const ValueKey('inv-search')), 'coca');
      await tester.pumpAndSettle();
      expect(find.byKey(_rowKey('juice'), skipOffstage: false), findsNothing);
      if (size.width > 1300) {
        // Sold in the last 30 days only.
        expect(
            find.descendant(of: _row('coke'), matching: find.text('6')),
            findsOneWidget);
      }
      expectNoOverflow(tester, 'inventory search');

      // A row opens the product.
      await _tap(tester, _row('coke'));
      expect(app.router.state.uri.path, '/products/view/coke');
    });
  }

  testWidgets('inventory tabs: deliveries, counts, history', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, sales: sales, initialLocation: '/inventory');
    final cubit = tester
        .element(find.byType(DesktopInventoryPage))
        .read<InventoryCubit>();
    await tester.runAsync(() async {
      await cubit.receive(lines: [ReceiveLine(_products[1], 12, 1200)]);
      await cubit.count({'soap': 8});
    });
    await tester.pumpAndSettle();

    await _tap(tester, find.byKey(const ValueKey('tab-deliveries')));
    expect(find.text('Azam Juice'), findsOneWidget);
    expect(find.text('+12'), findsOneWidget);
    expect(find.byKey(const ValueKey('events-receive')), findsOneWidget);
    expectNoOverflow(tester, 'deliveries');
    await screenshot(tester, app.shot, 'desktop_inventory_deliveries');

    await _tap(tester, find.byKey(const ValueKey('tab-counts')));
    expect(find.text('Soap bar'), findsOneWidget);
    expect(find.text('Azam Juice'), findsNothing);

    await _tap(tester, find.byKey(const ValueKey('tab-history')));
    // The delivery, the count and the recent sale (the old one too).
    expect(find.text('Coca-Cola 500ml'), findsNWidgets(2));
    await _tap(tester, find.byKey(const ValueKey('history-sold')));
    expect(find.text('Azam Juice'), findsNothing);
    expectNoOverflow(tester, 'history');
    await screenshot(tester, app.shot, 'desktop_inventory_history');

    // A row's "Stock history" opens this tab searched for it.
    await _tap(tester, find.byKey(const ValueKey('tab-stock')));
    await _tap(tester, find.byKey(const ValueKey('inv-more-juice')));
    await _tap(tester, find.byKey(const ValueKey('action-history')));
    expect(find.byKey(const ValueKey('history-search')), findsOneWidget);
    expect(find.text('Coca-Cola 500ml'), findsNothing);
    expect(find.text('Azam Juice'), findsWidgets);

    // "More" holds the other stock tasks.
    await _tap(tester, find.byKey(const ValueKey('inventory-more')));
    await _tap(tester, find.byKey(const ValueKey('action-expiry')));
    expect(app.router.state.uri.path, '/inventory/expiry');
  });

  testWidgets('stock history route opens the history tab', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    await pumpDesktopApp(tester,
        products: _products,
        sales: sales,
        initialLocation: '/inventory/history?q=Coca');
    final page =
        tester.widget<DesktopInventoryPage>(find.byType(DesktopInventoryPage));
    expect(page.tab, InventoryTab.history);
    expect(find.text('Coca-Cola 500ml'), findsNWidgets(2));
  });
}

ValueKey<String> _rowKey(String id) => ValueKey('inv-row-$id');
