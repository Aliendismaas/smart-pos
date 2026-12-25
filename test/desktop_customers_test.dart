import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(id: 'rice', name: 'Rice 5kg', barcode: '2', price: 16000),
];

SaleTransaction _credit(String id, String customer, double total, DateTime at) =>
    SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
            productId: 'rice',
            productName: 'Rice 5kg',
            price: total,
            quantity: 1,
            total: total),
      ],
      totalAmount: total,
      discountAmount: 0,
      paymentMethod: SaleTransaction.payLater,
      customerId: customer,
      customerName: customer,
    );

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_customers_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.customersBoxName, bytes: Uint8List(0));
    final store = CustomerStore();
    await store.saveCustomer(Customer(
        id: 'asha',
        name: 'Asha Mollel',
        phone: '0754 111 222',
        createdAt: DateTime(2026),
        promised: today.subtract(const Duration(days: 2))));
    await store.saveCustomer(Customer(
        id: 'juma', name: 'Juma Ali', phone: '0713 000 999',
        createdAt: DateTime(2026)));
    await store.saveCustomer(Customer(
        id: 'neema', name: 'Neema', phone: '', createdAt: DateTime(2026)));
    await store.savePayment(DebtPayment(
        id: 'p1',
        customerId: 'juma',
        amount: 5000,
        method: 'Cash',
        time: today.add(const Duration(hours: 8))));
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

  List<SaleTransaction> sales() => [
        _credit('s1', 'asha', 30000, today.subtract(const Duration(days: 10))),
        _credit('s2', 'juma', 12000, today.subtract(const Duration(days: 3))),
      ];

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('customers: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, sales: sales(), initialLocation: '/customers');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      // 30,000 + 7,000 owed.
      expect(
          find.descendant(
              of: _key('customers-owed'), matching: find.text('TZS 37,000')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('customers-collected'),
              matching: find.text('TZS 5,000')),
          findsOneWidget);
      expect(find.text('1 past their promise'), findsOneWidget);
      expect(_key('customer-neema'), findsOneWidget);
      expectNoOverflow(tester, 'customers');
      await screenshot(tester, app.shot, 'desktop_customers_$name');

      await tester.tap(_key('customers-filter-owing'));
      await tester.pumpAndSettle();
      expect(_key('customer-neema'), findsNothing);
      expect(_key('customer-asha'), findsOneWidget);
    });
  }

  testWidgets('customers: search, open one, add one',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, sales: sales(), initialLocation: '/customers');

    final box = find.descendant(
        of: _key('customers-search'), matching: find.byType(TextField));
    await tester.enterText(box, '0713');
    await tester.pumpAndSettle();
    expect(_key('customer-juma'), findsOneWidget);
    expect(_key('customer-asha'), findsNothing);
    await tester.enterText(box, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.enterText(box, '');
    await tester.pumpAndSettle();

    await tester.tap(_key('customer-asha'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/customers/asha');
    // A full page beside the menu, not a phone-sized window.
    expect(_key('customer-page'), findsOneWidget);
    expect(_key('phone-window'), findsNothing);
    expect(
        find.descendant(
            of: _key('customer-balance'), matching: find.text('TZS 30,000')),
        findsOneWidget);
    expect(_key('remind-debt'), findsOneWidget);
    expect(find.text('That day has passed'), findsOneWidget);
    expectNoOverflow(tester, 'customer page');
    await screenshot(tester, app.shot, 'desktop_customer_page');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/customers');

    // The new customer form is a window too.
    await tester.tap(_key('customers-add'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('New customer'), findsOneWidget);
    expectNoOverflow(tester, 'new customer');
    await screenshot(tester, app.shot, 'desktop_customer_new');
  });

  for (final (size, dark) in const [
    (Size(1024, 620), false),
    (Size(1360, 820), true),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('customer page: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products,
          sales: sales(),
          initialLocation: '/customers/juma');
      expect(_key('customer-page'), findsOneWidget);
      // 12,000 on credit, 5,000 paid back.
      expect(
          find.descendant(
              of: _key('customer-balance'), matching: find.text('TZS 7,000')),
          findsOneWidget);
      expect(find.text('Paid · Cash'), findsOneWidget);
      expectNoOverflow(tester, 'customer $name');
      await screenshot(tester, app.shot, 'desktop_customer_$name');
      await tester.tap(_key('customer-record-payment'));
      await tester.pumpAndSettle();
      expect(find.text('Record payment'), findsWidgets);
      expectNoOverflow(tester, 'record payment $name');
      await screenshot(tester, app.shot, 'desktop_customer_pay_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(_key('detail-back'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/customers');
    });
  }
}
