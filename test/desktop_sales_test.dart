import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/presentation/sales_overview.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(id: 'coke', name: 'Coca-Cola 500ml', barcode: '90338052', price: 1000),
  Product(id: 'rice', name: 'Rice 5kg', barcode: '6200000000035', price: 18000),
];

SaleTransaction _sale(String id, String name, double total, DateTime at,
        {String pay = 'Cash', String? customer, String? served}) =>
    SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
          productId: name,
          productName: name,
          price: total,
          quantity: 1,
          total: total,
          costPrice: total * 0.8,
        ),
      ],
      totalAmount: total,
      discountAmount: 0,
      paymentMethod: pay,
      customerId: customer == null ? null : 'c-$customer',
      customerName: customer,
      servedByName: served,
    );

List<SaleTransaction> _sales() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return [
    _sale('s1', 'Coca-Cola 500ml', 3000, today.add(const Duration(hours: 9)),
        served: 'Asha'),
    _sale('s2', 'Rice 5kg', 18000, today.add(const Duration(hours: 10)),
        pay: 'Mobile Money', customer: 'Juma Ali'),
    _sale('s3', 'Rice 5kg', 18000, today.add(const Duration(hours: 11)),
        pay: SaleTransaction.payLater, customer: 'Neema'),
    _sale('s4', 'Coca-Cola 500ml', 2000,
        today.subtract(const Duration(hours: 5))),
  ];
}

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, Finder target) async {
  final page = _key('sales-page');
  if (page.evaluate().isNotEmpty && target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 150,
        scrollable: find
            .descendant(of: page, matching: find.byType(Scrollable))
            .first);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_sales_test');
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

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('sales: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, sales: _sales(), initialLocation: '/sales');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      // Today: three sales; pay later isn't collected yet.
      expect(
          find.descendant(
              of: _key('sales-orders'), matching: find.text('3')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('sales-collected'), matching: find.text('TZS 21,000')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('sales-credit'), matching: find.text('TZS 18,000')),
          findsOneWidget);
      expect(_key('sale-s1'), findsOneWidget);
      expect(_key('sale-s4'), findsNothing);
      expectNoOverflow(tester, 'sales');
      await screenshot(tester, app.shot, 'desktop_sales_$name');

      // Mobile money only.
      await _tap(tester, _key('sales-pay-Mobile money'));
      expect(_key('sale-s2'), findsOneWidget);
      expect(_key('sale-s1'), findsNothing);
      await _tap(tester, _key('sales-pay-all'));

      // Yesterday from the period menu.
      await _tap(tester, _key('sales-period'));
      await _tap(tester, _key(PickButton.keyOf(SalesPeriod.yesterday)));
      expect(_key('sale-s4'), findsOneWidget);
      expect(_key('sale-s1'), findsNothing);
      expectNoOverflow(tester, 'sales yesterday');
    });
  }

  testWidgets('sales: search, empty, and a row opens the receipt',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, sales: _sales(), initialLocation: '/sales');

    final box = find.descendant(
        of: _key('sales-search'), matching: find.byType(TextField));
    await tester.enterText(box, 'juma');
    await tester.pumpAndSettle();
    expect(_key('sale-s2'), findsOneWidget);
    expect(_key('sale-s3'), findsNothing);

    await tester.enterText(box, 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);

    await tester.enterText(box, '');
    await tester.pumpAndSettle();
    await _tap(tester, _key('sale-s1'));
    expect(app.router.state.uri.path, '/sales/receipt/s1');
    // A full page beside the menu, not a phone-sized window.
    expect(_key('receipt-page'), findsOneWidget);
    expect(_key('phone-window'), findsNothing);
    expect(_key('receipt-line-0'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    expect(_key('receipt-reprint'), findsOneWidget);
    expect(_key('return-items'), findsOneWidget);
    expectNoOverflow(tester, 'receipt page');
    await screenshot(tester, app.shot, 'desktop_sales_receipt');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sales');
    expect(_key('receipt-page'), findsNothing);
  });

  testWidgets('sales: no sales yet', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await pumpDesktopApp(tester, products: _products, initialLocation: '/sales');
    expect(find.text('No sales yet'), findsOneWidget);
    expectNoOverflow(tester, 'sales empty');
  });

  for (final (size, dark) in const [
    (Size(1024, 620), false),
    (Size(1360, 820), true),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('receipt page: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products,
          sales: _sales(),
          initialLocation: '/sales/receipt/s2');
      expect(_key('receipt-page'), findsOneWidget);
      expect(find.text('Juma Ali  ›'), findsOneWidget);
      expectNoOverflow(tester, 'receipt $name');
      await screenshot(tester, app.shot, 'desktop_receipt_$name');
      await tester.tap(_key('detail-back'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/sales');
    });
  }

  testWidgets('return items opens as a window', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products,
        sales: _sales(),
        initialLocation: '/sales/receipt/s2');
    await tester.tap(_key('return-items'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sales/return/s2');
    expect(_key('return-window'), findsOneWidget);
    expect(_key('phone-window'), findsNothing);
    // One line with one unit: it is already chosen.
    await tester.tap(_key('return-all'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: _key('return-summary'),
            matching: find.textContaining('TZS 18,000', findRichText: true)),
        findsOneWidget);
    expectNoOverflow(tester, 'return window');
    await screenshot(tester, app.shot, 'desktop_return_window');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('return-window'), findsNothing);
    expect(_key('receipt-page'), findsOneWidget);
  });
}
