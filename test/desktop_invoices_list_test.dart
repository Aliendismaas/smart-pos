import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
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

Customer _customer(String id, String name) =>
    Customer(id: id, name: name, phone: '', createdAt: DateTime(2026));

Invoice _invoice(String number, String who, double price,
    {InvoiceKind kind = InvoiceKind.invoice,
    int daysAgo = 0,
    int dueDays = 14,
    double paid = 0,
    String? convertedTo}) {
  final now = DateTime.now().subtract(Duration(days: daysAgo));
  return Invoice.draft(
    kind: kind,
    number: number,
    now: now,
    dueDays: dueDays,
    customer: _customer('c-$number', who),
    lines: [InvoiceLine(name: 'Rice 5kg', price: price, quantity: 1)],
  ).copyWith(id: number, paidUpfront: paid, convertedToId: convertedTo);
}

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, Finder target) async {
  final page = _key('invoices-page');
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
    hiveDir = await Directory.systemTemp.createTemp('desktop_invoices_list');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.invoicesBoxName, bytes: Uint8List(0));
    final store = InvoiceStore();
    for (final inv in [
      _invoice('INV-0001', 'Asha Mollel', 40000),
      _invoice('INV-0002', 'Juma Ali', 30000, paid: 10000),
      // Due 20 days ago.
      _invoice('INV-0003', 'Neema', 25000, daysAgo: 34),
      _invoice('INV-0004', 'Baraka', 12000, paid: 12000),
      _invoice('EST-0001', 'Asha Mollel', 90000, kind: InvoiceKind.estimate),
      _invoice('EST-0002', 'Juma Ali', 15000,
          kind: InvoiceKind.estimate, convertedTo: 'INV-0004'),
    ]) {
      await store.save(inv);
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
    testWidgets('invoices: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/invoices');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      // 40,000 + 20,000 + 25,000 still to collect; 25,000 overdue.
      expect(
          find.descendant(
              of: _key('invoices-collect'), matching: find.text('TZS 85,000')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('invoices-overdue'), matching: find.text('TZS 25,000')),
          findsOneWidget);
      expect(_key('invoice-INV-0001'), findsOneWidget);
      expect(_key('invoice-EST-0001'), findsNothing);
      expectNoOverflow(tester, 'invoices');
      await screenshot(tester, app.shot, 'desktop_invoices_$name');

      await _tap(tester, _key('invoices-filter-overdue'));
      expect(_key('invoice-INV-0003'), findsOneWidget);
      expect(_key('invoice-INV-0001'), findsNothing);

      // Estimates.
      await _tap(tester, _key('tab-estimate'));
      expect(_key('invoice-EST-0001'), findsOneWidget);
      expect(_key('invoice-INV-0001'), findsNothing);
      expect(
          find.descendant(
              of: _key('invoices-open'), matching: find.text('TZS 90,000')),
          findsOneWidget);
      expect(find.text('New estimate'), findsWidgets);
      expectNoOverflow(tester, 'estimates');
      await screenshot(tester, app.shot, 'desktop_estimates_$name');
    });
  }

  testWidgets('invoices: search, open one as a window, Esc closes it',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/invoices');

    final box = find.descendant(
        of: _key('invoices-search'), matching: find.byType(TextField));
    await tester.enterText(box, 'juma');
    await tester.pumpAndSettle();
    expect(_key('invoice-INV-0002'), findsOneWidget);
    expect(_key('invoice-INV-0001'), findsNothing);
    await tester.enterText(box, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.enterText(box, '');
    await tester.pumpAndSettle();

    await _tap(tester, _key('invoice-INV-0002'));
    expect(app.router.state.uri.path, '/invoices/INV-0002');
    expect(_key('phone-window'), findsNothing);
    expect(_key('invoice-page'), findsOneWidget);
    expect(_key('invoice-paper'), findsOneWidget);
    // 30,000 with 10,000 paid when issued.
    expect(
        find.descendant(
            of: _key('invoice-balance'), matching: find.text('TZS 20,000')),
        findsOneWidget);
    expect(_key('record-payment'), findsOneWidget);
    expectNoOverflow(tester, 'invoice page');
    await screenshot(tester, app.shot, 'desktop_invoice_page');

    // The PDF preview, without the phone's button bar.
    // (The PDF draws with a spinner that never settles in a test, and the
    // printing plugin isn't there: it says it can do nothing.)
    const printing = MethodChannel('net.nfet.printing');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(printing,
        (call) async => call.method == 'printingInfo' ? <String, Object>{} : null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(printing, null));
    await tester.tap(_key('invoice-preview'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(app.router.state.uri.path, '/invoices/preview');
    expect(_key('preview-print'), findsOneWidget);
    expect(_key('invoice-pdf-preview'), findsOneWidget);
    expectNoOverflow(tester, 'preview');
    await tester.tap(_key('detail-back').last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(_key('detail-back'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/invoices');

    // An estimate: turn it into an invoice is the main button.
    await _tap(tester, _key('tab-estimate'));
    await _tap(tester, _key('invoice-EST-0001'));
    expect(_key('convert'), findsOneWidget);
    expect(_key('invoice-payments'), findsNothing);
    expectNoOverflow(tester, 'estimate page');
    await screenshot(tester, app.shot, 'desktop_estimate_page');
    await tester.tap(_key('detail-back'));
    await tester.pumpAndSettle();

    await _tap(tester, _key('new-invoice'));
    expect(app.router.state.uri.path, '/invoices/new');
  });
}
