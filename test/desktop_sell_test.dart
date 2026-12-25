import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/billing/domain/entities/cart_item.dart';
import 'package:billing_app/features/billing/domain/entities/held_cart.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/desktop/sell/bill_panel.dart';
import 'package:billing_app/features/desktop/sell/bill_tabs.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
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
      id: 'juice',
      name: 'Azam Juice',
      barcode: '6200000000011',
      price: 1500,
      stock: 2,
      reorderLevel: 5,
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
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '6200000000035',
      price: 18000,
      stock: 0,
      trackStock: true,
      category: 'Groceries'),
  const Product(
      id: 'bread',
      name: 'Bread',
      barcode: '6001234500017',
      price: 2500,
      category: 'Bakery'),
  const Product(
      id: 'soap',
      name: 'Soap bar',
      barcode: '6200000000042',
      price: 1000,
      packName: 'Box',
      packSize: 12,
      packPrice: 11000,
      category: 'Household'),
];

/// The bill's total, as the Charge button says it (in a short window the
/// total row itself may be scrolled away).
Finder _total(String amount) => find.text('Charge $amount');

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Clicks a product card, scrolling to it first in a small window.
Future<void> _click(WidgetTester tester, String id) async {
  final card = find.byKey(ValueKey('sell-product-$id'));
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('sell-search')), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_sell_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  setUp(() => onWindows = true);
  tearDown(() => onWindows = false);

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(960, 600), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('sell from the products and charge: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/scan');
      expectNoOverflow(tester, 'empty bill');
      expect(find.text('Current bill'), findsOneWidget);
      expect(find.text('No items yet'), findsOneWidget);
      expect(find.text('Out of stock'), findsOneWidget);
      // The top bar trades its search for Sale | Invoice here.
      expect(find.byKey(const ValueKey('desktop-search')), findsNothing);
      expect(find.byKey(const ValueKey('mode-invoice')), findsOneWidget);
      await screenshot(tester, app.shot, 'desktop_pos_empty_$name');

      // Click, click again, then find one by name and press Enter.
      await _click(tester, 'bread');
      await _click(tester, 'coke');
      await _click(tester, 'coke');
      await _type(tester, 'sug');
      expect(find.byKey(const ValueKey('bill-line-sugar')), findsOneWidget);
      // 2,500 + 2 × 1,000 + 3,200.
      expect(_total('TZS 7,700'), findsOneWidget);
      // The search is empty again and keeps the focus for the next one.
      expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('sell-search')))
              .controller!
              .text,
          isEmpty);

      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('bill-cash')), 120,
          scrollable: find
              .descendant(
                  of: find.byType(BillPanel), matching: find.byType(Scrollable))
              .first);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('bill-cash')), '10000');
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('bill-change')),
              matching: find.text('TZS 2,300'),
              matchRoot: true),
          findsOneWidget);
      expectNoOverflow(tester, 'bill with lines');
      await screenshot(tester, app.shot, 'desktop_pos_bill_$name');

      await _key(tester, LogicalKeyboardKey.f12);
      expect(app.repos.sales, hasLength(1));
      expect(app.repos.sales.single.totalAmount, 7700);
      expect(app.repos.sales.single.paymentMethod, 'Cash');
      expect(find.text('No items yet'), findsOneWidget);
      expect(find.textContaining('recorded'), findsWidgets);
      // Stock went down.
      expect(app.repos.products.firstWhere((p) => p.id == 'coke').stock, 22);
    });
  }

  testWidgets('a scanned code is sold; an unknown one can be added',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/scan');

    await _type(tester, '6001234500017');
    expect(find.byKey(const ValueKey('bill-line-bread')), findsOneWidget);
    await _type(tester, '6001234500017');
    expect(_total('TZS 5,000'), findsOneWidget);

    await _type(tester, '99999999');
    expect(find.byKey(const ValueKey('sell-unknown-code')), findsOneWidget);
    expect(find.text('No product has the code 99999999'), findsOneWidget);
    await screenshot(tester, app.shot, 'desktop_pos_unknown');
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.byKey(const ValueKey('sell-unknown-code')), findsNothing);

    // A category, and the list view.
    await tester.tap(find.byKey(const ValueKey('category-Drinks')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sell-product-bread')), findsNothing);
    expect(find.byKey(const ValueKey('sell-product-juice')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('view-list')));
    await tester.pumpAndSettle();
    expectNoOverflow(tester, 'list view');
    await screenshot(tester, app.shot, 'desktop_pos_list');

    // A pack: the soap is sold by the box.
    await tester.tap(find.byKey(const ValueKey('category-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sell-product-soap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bill-pack-soap')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bill-line-soap#pack')), findsOneWidget);
    expect(_total('TZS 16,000'), findsOneWidget);
  });

  testWidgets('bills in tabs keep their place', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/scan');

    await tester.tap(find.byKey(const ValueKey('sell-product-bread')));
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.f2);
    expect(find.text('Bill 2'), findsOneWidget);
    expect(find.text('No items yet'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sell-product-coke')));
    await tester.pumpAndSettle();
    expect(_total('TZS 1,000'), findsOneWidget);
    await screenshot(tester, app.shot, 'desktop_pos_tabs');

    await tester.tap(find.byKey(const ValueKey('bill-tab-0')));
    await tester.pumpAndSettle();
    expect(_total('TZS 2,500'), findsOneWidget);
    expect(find.text('Bill 1'), findsOneWidget);
    expect(find.text('Bill 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bill-tab-1')));
    await tester.pumpAndSettle();
    expect(_total('TZS 1,000'), findsOneWidget);

    // The bill becomes an invoice.
    await tester.tap(find.byKey(const ValueKey('mode-invoice')));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/invoices/new');
  });

  group('bill tab order', () {
    const bread = CartItem(product: Product(
        id: 'b', name: 'Bread', barcode: '1', price: 2500));
    HeldCart held(String id) =>
        HeldCart(id: id, items: const [bread], heldAt: DateTime(2026));

    test('a new bill goes last; picking one keeps the places', () {
      const empty = BillingState();
      const one = BillingState(cartItems: [bread]);
      var tabs = firstTabs(empty);
      expect(tabs, [currentBill]);
      // New bill: the first is held in place.
      final afterNew = BillingState(heldCarts: [held('a')]);
      tabs = nextTabs(tabs, one, afterNew);
      expect(tabs, ['a', currentBill]);
      // Pick the first back while the second has lines.
      final picked = BillingState(
          cartItems: const [bread], heldCarts: [held('b')]);
      tabs = nextTabs(tabs, afterNew.copyWith(cartItems: [bread]), picked);
      expect(tabs, [currentBill, 'b']);
    });

    test('picking from an empty bill drops it; a discarded one goes', () {
      final before = BillingState(heldCarts: [held('a'), held('b')]);
      var tabs = ['a', 'b', currentBill];
      final picked =
          BillingState(cartItems: const [bread], heldCarts: [held('b')]);
      tabs = nextTabs(tabs, before, picked);
      expect(tabs, [currentBill, 'b']);
      tabs = nextTabs(tabs, picked,
          const BillingState(cartItems: [bread]));
      expect(tabs, [currentBill]);
    });
  });
}
