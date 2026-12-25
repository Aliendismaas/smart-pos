import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/catalogue/desktop_products_page.dart';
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
      id: 'sugar',
      name: 'Sugar',
      barcode: '6200000000028',
      price: 3200,
      costPrice: 2900,
      stock: 40,
      trackStock: true,
      unit: 'Kg',
      category: 'Groceries'),
  const Product(
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '6200000000035',
      price: 18000,
      costPrice: 16000,
      stock: 0,
      trackStock: true,
      category: 'Groceries'),
  const Product(
      id: 'bread',
      name: 'Bread',
      barcode: '6001234500017',
      price: 2500),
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

Finder _row(String id) => find.byKey(ValueKey('product-row-$id'));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_products_test');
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

  test('totals and filters', () {
    // 24×800 + 2×1,200 + 40×2,900; rice has none, bread and soap aren't
    // counted.
    expect(stockValue(_products), 19200 + 2400 + 116000);
    expect(_products.where((p) => matchesStock(p, StockFilter.low)).length, 1);
    expect(_products.where((p) => matchesStock(p, StockFilter.out)).length, 1);
    expect(
        _products.where((p) => matchesStock(p, StockFilter.inStock)).length, 4);
    expect(marginOf(_products.first), closeTo(0.2, 0.001));
    expect(marginOf(_products[4]), isNull);
  });

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('products table: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/products');
      expectNoOverflow(tester, 'products');
      await screenshot(tester, app.shot, 'desktop_products_$name');
      expect(find.text('Add product'), findsOneWidget);
      expect(find.text('Stock value'), findsOneWidget);
      expect(find.text('TZS 137,600'), findsOneWidget);
      expect(find.text('Out of stock'), findsWidgets);
      expect(find.text('Low · 2 left'), findsOneWidget);
      if (size.width > 1300) {
        // Cost and margin show on a wide window.
        expect(find.text('20%'), findsWidgets);
      }
      // Rows are built as they scroll in: the table's own list on a tall
      // window, the whole page on a short one.
      final scrollable = find.ancestor(
          of: _row('coke'),
          matching: find.byType(Scrollable));
      for (final p in _products) {
        await tester.scrollUntilVisible(_row(p.id), 120,
            scrollable: size.height < 700 ? scrollable.last : scrollable.first);
        expect(_row(p.id), findsOneWidget, reason: p.name);
      }
      expect(find.text('Box of 12'), findsOneWidget);

      // The red card shows only what ran out.
      await _tap(tester, find.byKey(const ValueKey('total-out')));
      expect(_row('rice'), findsOneWidget);
      expect(_row('coke'), findsNothing);
      // Low stock chip.
      await _tap(tester, find.byKey(const ValueKey('filter-low')));
      expect(_row('juice'), findsOneWidget);
      expect(_row('rice'), findsNothing);
      // In stock: the rest.
      await _tap(tester, find.byKey(const ValueKey('filter-inStock')));
      expect(_row('coke'), findsOneWidget);
      expect(_row('juice'), findsNothing);
      await _tap(tester, find.byKey(const ValueKey('filter-all')));

      // Search by name or barcode.
      await tester.enterText(
          find.byKey(const ValueKey('products-search')), '6001234');
      await tester.pumpAndSettle();
      expect(_row('bread'), findsOneWidget);
      expect(_row('coke'), findsNothing);
      await tester.enterText(
          find.byKey(const ValueKey('products-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Nothing matches'), findsOneWidget);
      expectNoOverflow(tester, 'nothing matches');
      await _tap(tester, find.byKey(const ValueKey('products-show-all')));
      expect(_row('coke'), findsOneWidget);

      // Category menu.
      await _tap(tester, find.byKey(const ValueKey('filter-category')));
      await tester.tap(find.text('Groceries').last);
      await tester.pumpAndSettle();
      expect(_row('sugar'), findsOneWidget);
      expect(_row('rice'), findsOneWidget);
      expect(_row('coke'), findsNothing);

      // A row opens the product's page.
      await _tap(tester, _row('sugar'));
      expect(app.router.state.uri.path, '/products/view/sugar');
    });
  }

  testWidgets('row menu: edit; restock link shows what to buy',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/products?filter=restock');
    expect(find.text('Needs restock'), findsOneWidget);
    expect(_row('juice'), findsOneWidget);
    expect(_row('rice'), findsOneWidget);
    expect(_row('coke'), findsNothing);

    await _tap(tester, find.byKey(const ValueKey('product-more-juice')));
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('action-edit')));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/products/edit/juice');
  });

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('product page: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/products');
      await _tap(tester, _row('juice'));
      expect(app.router.state.uri.path, '/products/view/juice');
      expectNoOverflow(tester, 'product page');
      expect(find.text('Azam Juice'), findsOneWidget);
      expect(find.text('Drinks · 6200000000011'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Low stock'), findsOneWidget);
      // Price, margin on one (1,500 − 1,200), and the stock's worth.
      expect(find.text('TZS 1,500'), findsOneWidget);
      expect(find.text('TZS 300'), findsOneWidget);
      expect(find.text('TZS 2,400'), findsOneWidget);
      await screenshot(tester, app.shot, 'desktop_product_$name');
      final page = find
          .descendant(
              of: find.byKey(const ValueKey('product-page')),
              matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(find.text('History'), 200,
          scrollable: page);
      expect(find.text('Units sold'), findsOneWidget);

      // Edit opens the form.
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('product-edit')), -200,
          scrollable: page);
      await _tap(tester, find.byKey(const ValueKey('product-edit')));
      expect(app.router.state.uri.path, '/products/edit/juice');
    });
  }

  testWidgets('product page: delete asks first; add to cart', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/products/view/bread');
    expect(find.text('Bread'), findsOneWidget);
    // Not counted: no stock, no stock value.
    expect(find.text('Not counted'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('product-delete')));
    expect(find.text('Delete product?'), findsOneWidget);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(app.repos.products.any((p) => p.id == 'bread'), isTrue);
    await _tap(tester, find.byKey(const ValueKey('product-cart')));
    expect(tester.takeException(), isNull);
  });

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('new product window: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/products');
      await _tap(tester, find.byKey(const ValueKey('products-add')));
      expect(app.router.state.uri.path, '/products/add');
      // A window over the list, which stays behind it.
      expect(find.byKey(const ValueKey('product-form')), findsOneWidget);
      expect(find.text('New product'), findsOneWidget);
      expect(find.byKey(_rowKey('coke'), skipOffstage: false), findsOneWidget);
      expectNoOverflow(tester, 'new product');
      await screenshot(tester, app.shot, 'desktop_product_form_$name');

      // Nothing typed: the name is asked for and the window stays.
      await _tap(tester, find.byKey(const ValueKey('form-save')));
      expect(find.text('Enter a product name'), findsOneWidget);
      expect(app.router.state.uri.path, '/products/add');

      await tester.enterText(
          find.byKey(const ValueKey('name-field')), 'Maziwa 500ml');
      await tester.pumpAndSettle();
      expect(find.text('Enter a product name'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('price-field')), '1800');
      await tester.enterText(find.byKey(const ValueKey('cost-field')), '1500');
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('form-profit')),
              matching: find.textContaining('TZS 300', findRichText: true)),
          findsOneWidget);

      // Category from the drop-down.
      await _tap(tester, find.byKey(const ValueKey('form-category')));
      expectNoOverflow(tester, 'category menu');
      await screenshot(tester, app.shot, 'desktop_product_form_menu_$name');
      await _tap(tester, find.byKey(const ValueKey('choice-Drinks')));
      expect(find.text('Drinks'), findsWidgets);

      // Count it, and skip the label.
      await _tap(tester, find.byKey(const ValueKey('track-stock')));
      await tester.enterText(find.byKey(const ValueKey('stock-field')), '30');
      // A focused field keeps itself on screen; a mouse user just clicks.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const ValueKey('form-print-after')));
      expectNoOverflow(tester, 'new product filled');
      await screenshot(tester, app.shot, 'desktop_product_form_filled_$name');
      await _tap(tester, find.byKey(const ValueKey('form-save')));

      expect(app.router.state.uri.path, '/products');
      final added =
          app.repos.products.singleWhere((p) => p.name == 'Maziwa 500ml');
      expect(added.price, 1800);
      expect(added.costPrice, 1500);
      expect(added.category, 'Drinks');
      expect(added.trackStock, isTrue);
      expect(added.stock, 30);
      // No barcode typed: an in-store one is made.
      expect(added.barcode, isNotEmpty);
    });
  }

  testWidgets('edit window: change the price; new category; Esc closes',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/products/view/juice');
    await _tap(tester, find.byKey(const ValueKey('product-edit')));
    expect(app.router.state.uri.path, '/products/edit/juice');
    expect(find.text('Edit product'), findsOneWidget);
    expect(find.byKey(const ValueKey('form-delete')), findsOneWidget);
    expect(find.byKey(const ValueKey('form-save-new')), findsNothing);
    final price = find.byKey(const ValueKey('price-field'));
    expect(tester.widget<EditableText>(
        find.descendant(of: price, matching: find.byType(EditableText)))
        .controller.text, '1500');

    // A new category, typed in its own small window.
    await _tap(tester, find.byKey(const ValueKey('form-category')));
    await _tap(tester, find.byKey(const ValueKey('choice-new')));
    await tester.enterText(find.byKey(const ValueKey('new-name')), 'Juices');
    await _tap(tester, find.byKey(const ValueKey('new-name-done')));
    expect(find.text('Juices'), findsOneWidget);

    await tester.enterText(price, '1700');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/products/view/juice');
    final juice = app.repos.products.singleWhere((p) => p.id == 'juice');
    expect(juice.price, 1700);
    expect(juice.category, 'Juices');

    // Esc leaves without saving.
    await _tap(tester, find.byKey(const ValueKey('product-edit')));
    await tester.enterText(price, '9999');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/products/view/juice');
    expect(
        app.repos.products.singleWhere((p) => p.id == 'juice').price, 1700);
  });
}

ValueKey<String> _rowKey(String id) => ValueKey('product-row-$id');
