import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/catalogue/desktop_inventory_page.dart';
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
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '6200000000035',
      price: 18000,
      costPrice: 16000,
      stock: 0,
      trackStock: true),
];

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Types into the item search and presses Enter, as a scanner does.
Future<void> _scan(WidgetTester tester, String text) async {
  await tester.showKeyboard(_key('receive-search'));
  await tester.enterText(_key('receive-search'), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

String _field(WidgetTester tester, String k) =>
    tester.widget<TextField>(_key(k)).controller!.text;

/// Lets the saving (store, activity log) finish.
Future<void> _settleSave(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
  }
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_receive_test');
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
    testWidgets('receive stock window: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/inventory');
      await _tap(tester, _key('inventory-receive'));

      // A window over the inventory page.
      expect(_key('receive-window'), findsOneWidget);
      expect(find.byType(DesktopInventoryPage), findsOneWidget);
      expect(_key('receive-empty'), findsOneWidget);
      expect(
          tester
              .widget<ButtonStyleButton>(_key('receive-save'))
              .onPressed,
          isNull);
      expectNoOverflow(tester, 'empty');
      await screenshot(tester, app.shot, 'desktop_receive_empty_$name');

      // Search by name, pick from the list: its cost is filled in.
      await tester.enterText(_key('receive-search'), 'juice');
      await tester.pumpAndSettle();
      expect(_key('receive-result-juice'), findsOneWidget);
      expect(_key('receive-result-coke'), findsNothing);
      await _tap(tester, _key('receive-result-juice'));
      expect(_key('receive-results'), findsNothing);
      expect(_field(tester, 'receive-qty-0'), '1');
      expect(_field(tester, 'receive-cost-0'), '1,200');

      // A scanned code adds its product; the same code again adds one more.
      await _scan(tester, '90338052');
      await _scan(tester, '90338052');
      expect(_key('receive-line-2'), findsNothing);
      expect(_field(tester, 'receive-qty-1'), '2');

      await tester.enterText(_key('receive-qty-0'), '12');
      await tester.pumpAndSettle();
      expect(find.text('TZS 14,400'), findsOneWidget);
      // 12 × 1,200 + 2 × 800
      expect(
          find.descendant(
              of: _key('receive-summary'),
              matching: find.textContaining('16,000', findRichText: true)),
          findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'filled');
      await screenshot(tester, app.shot, 'desktop_receive_filled_$name');

      // Ctrl+S receives it and goes back to the inventory.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settleSave(tester);
      expect(_key('receive-window'), findsNothing);
      expect(app.router.state.uri.path, '/inventory');
      final stock = {for (final p in app.repos.products) p.id: p.stock};
      expect(stock['juice'], 14);
      expect(stock['coke'], 26);
      expect(stock['rice'], 0);
    });
  }

  testWidgets('receive from a row, remove a line, Esc closes', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/inventory');

    // The row menu starts with enough to get back above the alert level.
    await _tap(tester, _key('inv-more-juice'));
    await _tap(tester, _key('action-receive'));
    expect(_key('receive-window'), findsOneWidget);
    expect(_field(tester, 'receive-qty-0'), '8');

    // Nothing found.
    await tester.enterText(_key('receive-search'), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);

    await _tap(tester, _key('receive-remove-0'));
    expect(_key('receive-empty'), findsOneWidget);

    // Paid from the drawer switches on.
    await _tap(tester, _key('receive-drawer'));
    expect(tester.widget<Switch>(find.byType(Switch).last).value, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('receive-window'), findsNothing);
    expect(app.router.state.uri.path, '/inventory');
    expect(app.repos.products.firstWhere((p) => p.id == 'juice').stock, 2);
  });
}
