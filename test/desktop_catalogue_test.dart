import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/catalogue/catalogue.dart';
import 'package:billing_app/features/desktop/catalogue/desktop_catalogue_page.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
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
      wholesalePrice: 900,
      stock: 24,
      trackStock: true,
      category: 'Drinks'),
  const Product(
      id: 'juice',
      name: 'Azam Juice',
      barcode: '6200000000011',
      price: 1500,
      stock: 2,
      trackStock: true,
      category: 'Drinks'),
  const Product(
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '6200000000035',
      price: 18000,
      stock: 0,
      trackStock: true,
      category: 'Food'),
  const Product(
      id: 'soap', name: 'Soap bar', barcode: '6200000000042', price: 1000),
];

Finder _key(String k) => find.byKey(ValueKey(k));

/// On a small window the page is one scroll, built as it is seen.
Future<void> _show(WidgetTester tester, Finder target) async {
  final page = _key('catalogue-page');
  if (page.evaluate().isEmpty || target.evaluate().isNotEmpty) return;
  final scroll =
      find.descendant(of: page, matching: find.byType(Scrollable)).first;
  // What is not built yet is further down, unless it scrolled away above.
  final position = tester.state<ScrollableState>(scroll).position;
  final below = position.pixels < position.maxScrollExtent;
  await tester.scrollUntilVisible(target, below ? 150 : -150,
      scrollable: scroll, maxScrolls: 100);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await _show(tester, target);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

bool _ticked(WidgetTester tester, String id) => tester
    .widget<Checkbox>(find.descendant(
        of: _key('catalogue-$id'), matching: find.byType(Checkbox)))
    .value!;

void main() {
  late Directory hiveDir;
  String? copied;
  String? pdfName;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_catalogue_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  setUp(() async {
    onWindows = true;
    StaffSession.instance.reset();
    copied = null;
    pdfName = null;
    CatalogueShare.copy = (text) async => copied = text;
    CatalogueShare.pdf = (bytes, name) async => pdfName = name;
  });
  tearDown(() {
    onWindows = false;
    CatalogueShare.reset();
  });

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('catalogue: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      // The last test's choices may still be on their way to the box.
      await const CatalogueOptions().save();
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/catalogue');
      expect(find.byType(DesktopCataloguePage), findsOneWidget);

      // Rice has run out, so it is left out at first.
      expect(_key('catalogue-rice'), findsNothing);
      await _show(tester, _key('catalogue-count'));
      expect(find.text('3 products to send'), findsOneWidget);
      await _show(tester, _key('catalogue-soap'));
      expect(find.text('TZS 1,000'), findsWidgets);
      expectNoOverflow(tester, 'catalogue');
      await screenshot(tester, app.shot, 'desktop_catalogue_$name');

      // Wholesale prices, and the products that ran out too.
      await _tap(tester, _key('catalogue-prices-wholesale'));
      await _show(tester, _key('catalogue-coke'));
      expect(
          find.descendant(
              of: _key('catalogue-coke'), matching: find.text('TZS 900')),
          findsOneWidget);
      await _tap(tester, _key('catalogue-hide-out'));
      await _show(tester, _key('catalogue-rice'));
      expect(_key('catalogue-rice'), findsOneWidget);
      expect(find.text('4 products to send'), findsOneWidget);

      // One category only.
      await _tap(tester, _key('catalogue-cat-Drinks'));
      expect(_key('catalogue-soap'), findsNothing);
      expect(find.text('2 products to send'), findsOneWidget);

      // Untick one by clicking its row.
      await _tap(tester, _key('catalogue-juice'));
      expect(_ticked(tester, 'juice'), isFalse);
      expect(find.text('1 product to send'), findsOneWidget);
      expectNoOverflow(tester, 'catalogue chosen');

      await _tap(tester, _key('catalogue-text'));
      expect(copied, contains('Coca-Cola 500ml'));
      expect(copied, contains('TZS 900'));
      expect(copied, isNot(contains('Azam Juice')));
      expect(find.textContaining('Price list copied'), findsOneWidget);

      await _tap(tester, _key('catalogue-pdf'));
      await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(pdfName, 'PSN_Corner_Store.pdf');
    });
  }

  testWidgets('tick all, search, and the choices are remembered',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    // The last test's choices may still be on their way to the box.
    await const CatalogueOptions().save();
    await pumpDesktopApp(tester,
        products: _products, initialLocation: '/catalogue');

    await _tap(tester, _key('catalogue-tick-all'));
    expect(find.text('0 products to send'), findsOneWidget);
    expect(
        tester
            .widget<ButtonStyleButton>(_key('catalogue-pdf'))
            .onPressed,
        isNull);
    await _tap(tester, _key('catalogue-tick-all'));
    expect(find.text('3 products to send'), findsOneWidget);

    await tester.enterText(
        find.descendant(
            of: _key('catalogue-search'), matching: find.byType(TextField)),
        'soap');
    await tester.pumpAndSettle();
    expect(_key('catalogue-coke'), findsNothing);
    expect(_key('catalogue-soap'), findsOneWidget);

    await _tap(tester, _key('catalogue-photos'));
    await tester.enterText(_key('catalogue-note'), 'Free delivery');
    await tester.pumpAndSettle();
    final saved = CatalogueOptions.load();
    expect(saved.photos, isFalse);
    expect(saved.note, 'Free delivery');
  });
}
