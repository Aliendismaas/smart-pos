import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/invoices/data/invoice_store.dart';
import 'package:billing_app/features/invoices/domain/invoice.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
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

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_invoice_payment');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.invoicesBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.customersBoxName, bytes: Uint8List(0));
    final asha = Customer(
        id: 'c1', name: 'Asha Mollel', phone: '', createdAt: DateTime(2026));
    await CustomerStore().saveCustomer(asha);
    await InvoiceStore().save(Invoice.draft(
      kind: InvoiceKind.invoice,
      number: 'INV-0001',
      now: DateTime.now(),
      dueDays: 14,
      customer: asha,
      lines: [const InvoiceLine(name: 'Rice 5kg', price: 40000, quantity: 1)],
    ).copyWith(id: 'INV-0001'));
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

  testWidgets('record a payment on an invoice', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/invoices/INV-0001');
    await tester.pumpAndSettle();
    expect(_key('invoice-page'), findsOneWidget);
    await tester.ensureVisible(_key('record-payment'));
    await tester.tap(_key('record-payment'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('payment-amount'), '15000');
    await tester.pumpAndSettle();
    await tester.tap(_key('payment-save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Payment of'), findsOneWidget);
    expect(
        find.descendant(
            of: _key('invoice-balance'), matching: find.text('TZS 25,000')),
        findsOneWidget);
    expect(find.descendant(
            of: _key('invoice-payments'), matching: find.text('TZS 15,000')),
        findsOneWidget);
    expectNoOverflow(tester, 'after payment');
    await screenshot(tester, app.shot, 'desktop_invoice_paid_part');
  });
}
