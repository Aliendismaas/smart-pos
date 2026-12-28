import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/invoices/domain/invoice.dart';
import 'package:billing_app/features/invoices/presentation/invoice_paper.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      stock: 24,
      trackStock: true,
      category: 'Drinks'),
  const Product(
      id: 'sugar',
      name: 'Sugar',
      barcode: '6200000000028',
      price: 3200,
      unit: 'Kg',
      category: 'Groceries'),
  const Product(
      id: 'bread',
      name: 'Bread',
      barcode: '6001234500017',
      price: 2500,
      category: 'Bakery'),
];

/// Text on the live page (not in the cards or the template thumbnail).
Finder _onPaper(String text) => find.descendant(
    of: find.byKey(const ValueKey('invoice-paper')), matching: find.text(text));

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _find(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('invoice-find')), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_invoice_test');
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
    (Size(1024, 680), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('a bill becomes an invoice beside its page: $name',
        (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/scan');

      // Two Cokes on the bill, then Invoice in the top bar.
      await _tap(tester, 'sell-product-coke');
      await _tap(tester, 'sell-product-coke');
      await _tap(tester, 'mode-invoice');
      expect(app.router.state.uri.path, '/invoices/new');
      expectNoOverflow(tester, 'invoice from the bill');
      expect(find.text('Review & save'), findsOneWidget);
      expect(find.text('Templates'), findsOneWidget);
      expect(find.text('Bill from'), findsOneWidget);
      expect(find.text('PSN Corner Store'), findsWidgets);
      expect(_onPaper('Coca-Cola 500ml'), findsOneWidget);
      expect(_onPaper('INVOICE'), findsOneWidget);
      expect(find.byKey(const ValueKey('invoice-total')), findsOneWidget);
      expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('invoice-total')))
              .data,
          'TZS 2,000');
      // The top bar now has Invoice picked; Sale goes back.
      expect(find.byKey(const ValueKey('mode-sale')), findsOneWidget);

      // A product by search and one by its barcode, as a scanner types it.
      await _find(tester, 'sug');
      expect(_onPaper('Sugar'), findsOneWidget);
      await _find(tester, '6001234500017');
      expect(_onPaper('Bread'), findsOneWidget);
      // One more bread from the line's stepper.
      final plus = find.descendant(
          of: find.byKey(const ValueKey('invoice-line-2')),
          matching: find.byTooltip('One more'));
      await tester.ensureVisible(plus);
      await tester.pumpAndSettle();
      await tester.tap(plus);
      await tester.pumpAndSettle();
      // 2×1,000 + 3,200 + 2×2,500
      expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('invoice-total')))
              .data,
          'TZS 10,200');

      // A discount, live on the page.
      await _tap(tester, 'invoice-adjust');
      await tester.enterText(
          find.byKey(const ValueKey('invoice-discount')), '200');
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('invoice-total')))
              .data,
          'TZS 10,000');
      expect(_onPaper('-200.00'), findsOneWidget);
      if (name == '1360_light') {
        await screenshot(tester, app.shot, 'desktop_invoice_editor');
      }
      if (name == '1360_dark') {
        await screenshot(tester, app.shot, 'desktop_invoice_editor_dark');
      }

      // Another look: Minimal in green.
      await _tap(tester, 'invoice-templates');
      expectNoOverflow(tester, 'template dialog');
      await _tap(tester, 'look-minimal');
      await _tap(tester, 'look-colour-${invoiceColors[2]}');
      if (name == '1360_light') {
        await screenshot(tester, app.shot, 'desktop_invoice_templates');
      }
      await _tap(tester, 'look-done');
      final paper = tester.widget<InvoicePaper>(
          find.byKey(const ValueKey('invoice-paper')));
      expect(paper.invoice.template, InvoiceTemplate.minimal);
      expect(paper.invoice.color, invoiceColors[2]);

      // Paid in cash (no customer, so it can't go on account).
      await _tap(tester, 'invoice-payment');
      expect(find.text('Recorded as a sale paid in full.'), findsOneWidget);

      // Review, then save.
      await _tap(tester, 'invoice-review');
      expectNoOverflow(tester, 'review');
      expect(find.text('Keep editing'), findsOneWidget);
      if (name == '1360_light') {
        await screenshot(tester, app.shot, 'desktop_invoice_review');
      }
      await _tap(tester, 'review-save');
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, startsWith('/invoices/'));
      expect(app.router.state.uri.path, isNot('/invoices/new'));
      expect(app.repos.sales, hasLength(1));
      expect(app.repos.sales.single.totalAmount, 10000);
      final coke = app.repos.products.firstWhere((p) => p.id == 'coke');
      expect(coke.stock, 22);
    });
  }

  testWidgets('Ctrl+Enter reviews; an empty invoice cannot be saved',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    await pumpDesktopApp(tester, products: _products, initialLocation: '/scan');
    await _tap(tester, 'mode-invoice');
    expect(find.text('No items yet.'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Keep editing'), findsNothing);
    expect(find.text('Add at least one item.'), findsOneWidget);
    // Sale goes back to selling.
    await _tap(tester, 'mode-sale');
    expect(find.byKey(const ValueKey('sell-search')), findsOneWidget);
  });

  testWidgets('Bill to: search, add a new customer with an address',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/scan');
    await _tap(tester, 'sell-product-bread');
    await _tap(tester, 'mode-invoice');

    // The window: a search box, New customer, and (none yet) customers.
    await _tap(tester, 'bill-to');
    expectNoOverflow(tester, 'bill to');
    expect(find.text('Name or phone'), findsOneWidget);
    expect(find.text('No customers yet. Add one to sell on credit.'),
        findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('customer-search')), 'Juma Fundi');
    await tester.pumpAndSettle();
    await _tap(tester, 'customer-new');
    expectNoOverflow(tester, 'new customer');
    expect(find.text('Billing address'), findsOneWidget);
    final name = tester.widget<TextField>(
        find.byKey(const ValueKey('customer-name')));
    expect(name.controller!.text, 'Juma Fundi');
    await tester.enterText(
        find.byKey(const ValueKey('customer-phone')), '0712 345 678');
    await tester.enterText(find.byKey(const ValueKey('customer-address')),
        'Plot 12, Kariakoo');
    await tester.pumpAndSettle();
    await screenshot(tester, app.shot, 'desktop_invoice_new_customer');
    await _tap(tester, 'customer-done');

    // Both windows close; the card and the page show who it is for.
    expect(find.text('Name or phone'), findsNothing);
    expect(find.text('Juma Fundi · 0712 345 678'), findsOneWidget);
    expect(_onPaper('Juma Fundi'), findsOneWidget);
    expect(_onPaper('Plot 12, Kariakoo'), findsOneWidget);

    // Next time they are in the list.
    await _tap(tester, 'bill-to');
    expect(
        find.descendant(
            of: find.byType(Dialog), matching: find.text('Juma Fundi')),
        findsOneWidget);
    await screenshot(tester, app.shot, 'desktop_invoice_bill_to');
    await tester.enterText(
        find.byKey(const ValueKey('customer-search')), '0712');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Name or phone'), findsNothing);
    expect(find.text('Juma Fundi · 0712 345 678'), findsOneWidget);

    // The selling screen uses the same window, without the address.
    await _tap(tester, 'mode-sale');
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    expect(find.text('Name or phone'), findsOneWidget);
    await _tap(tester, 'customer-new');
    expect(find.text('Billing address'), findsNothing);
    // The form's close button, then the list's.
    await tester.tap(find.byKey(const ValueKey('dialog-close')).last);
    await tester.pumpAndSettle();
    await _tap(tester, 'dialog-close');
    expect(find.text('Name or phone'), findsNothing);
  });

  // A plan check or a staff change makes the router re-check the open
  // pages; the invoice being written must stay (it used to break).
  testWidgets('the invoice being written survives the router re-checking',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/scan');
    await _tap(tester, 'sell-product-coke');
    await _tap(tester, 'mode-invoice');
    app.router.refresh();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(app.router.state.uri.path, '/invoices/new');
    expect(_onPaper('Coca-Cola 500ml'), findsOneWidget);

    // New invoice from the list, on top of it.
    app.router.go('/invoices');
    await tester.pumpAndSettle();
    await _tap(tester, 'new-invoice');
    app.router.refresh();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(app.router.state.uri.path, '/invoices/new');
    expect(find.text('Review & save'), findsOneWidget);
  });
}
