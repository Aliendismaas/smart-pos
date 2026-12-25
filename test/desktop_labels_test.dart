import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/label_service.dart';
import 'package:billing_app/core/utils/barcode_generator.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

String _code(String twelve) =>
    '$twelve${BarcodeGenerator.checkDigit(twelve)}';

final _milk = _code('200000000017');
final _bread = _code('200000000024');

List<Product> get _products => [
      Product(id: 'milk', name: 'Fresh Milk 1L', barcode: _milk, price: 2500),
      Product(id: 'bread', name: 'Bread loaf', barcode: _bread, price: 1800),
      const Product(
          id: 'coke',
          name: 'Coca-Cola 500ml',
          barcode: '90338052',
          price: 1000),
    ];

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// The PDF is built off the test clock.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory hiveDir;
  final sent = <bool>[];

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_labels_test');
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
    sent.clear();
    LabelService.output = (bytes, print) async {
      expect(bytes.length, greaterThan(500));
      sent.add(print);
      return true;
    };
  });
  tearDown(() {
    onWindows = false;
    LabelService.output = null;
  });

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('labels: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/products/labels');

      // In-store codes first: Coca-Cola has its own barcode.
      expect(_key('labels-milk'), findsOneWidget);
      expect(_key('labels-coke'), findsNothing);
      expect(find.text('Tick the products to print.'), findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(_key('labels-print'))
              .onPressed,
          isNull);

      await _tap(tester, _key('labels-milk'));
      await _tap(tester, _key('labels-bread'));
      final plus = find.descendant(
          of: _key('labels-copies-milk'), matching: find.byType(InkWell));
      await _tap(tester, plus.last);
      await _tap(tester, plus.last);
      expect(find.text('4 labels · 1 page'), findsOneWidget);
      expectNoOverflow(tester, 'labels');
      await screenshot(tester, app.shot, 'desktop_labels_$name');

      // Counter sheets show prices on the sample.
      await _tap(tester, _key('labels-layout-counter'));
      expect(
          find.descendant(
              of: _key('labels-sample'), matching: find.text('TZS 2,500')),
          findsOneWidget);
      await _tap(tester, _key('labels-print'));
      await _settle(tester);
      expect(sent, [true]);

      await _tap(tester, _key('labels-pdf'));
      await _settle(tester);
      expect(sent, [true, false]);
      expectNoOverflow(tester, 'labels after');
    });
  }

  testWidgets('labels: all products, search, select all, Ctrl+P',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    await pumpDesktopApp(tester,
        products: _products, initialLocation: '/products/labels');

    await _tap(tester, _key('labels-filter-all'));
    expect(_key('labels-coke'), findsOneWidget);
    await tester.enterText(
        find.descendant(
            of: _key('labels-search'), matching: find.byType(TextField)),
        'coca');
    await tester.pumpAndSettle();
    expect(_key('labels-milk'), findsNothing);
    await _tap(tester, _key('labels-select-all'));
    expect(find.text('1 label · 1 page'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);

    // Nothing matches.
    await tester.enterText(
        find.descendant(
            of: _key('labels-search'), matching: find.byType(TextField)),
        'zzz');
    await tester.pumpAndSettle();
    expect(_key('labels-list'), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(tester);
    expect(sent, [true]);
  });
}
