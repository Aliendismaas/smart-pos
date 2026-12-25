import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/shell/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(id: '1', name: 'Cosmo', barcode: '6294015113075', price: 5000),
  Product(
      id: '2',
      name: 'Cocacola',
      barcode: '90338052',
      price: 700,
      stock: 0,
      trackStock: true),
];

SaleTransaction _sale(String id, DateTime at, int qty, double price,
        {String method = 'Cash'}) =>
    SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
          productId: id,
          productName: 'Item $id',
          price: price,
          quantity: qty.toDouble(),
          total: qty * price,
          costPrice: price * 0.8,
        ),
      ],
      totalAmount: qty * price,
      discountAmount: 0,
      paymentMethod: method,
    );

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  setUp(() => onWindows = true);
  tearDown(() => onWindows = false);

  Future<GoKey> pumpApp(WidgetTester tester) {
    final now = DateTime.now();
    return pumpDesktopApp(tester, products: _products, sales: [
      _sale('aaaa1111-0000', now.subtract(const Duration(seconds: 20)), 2,
          5000),
      _sale('bbbb2222-0000', now.subtract(const Duration(seconds: 10)), 3, 700,
          method: 'Mobile Money'),
      _sale('cccc3333-0000', now.subtract(const Duration(days: 1)), 1, 5000),
    ]);
  }

  for (final dark in [false, true]) {
    for (final size in const [Size(1360, 820), Size(960, 600)]) {
      final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
      testWidgets('menu, top bar and dashboard fit: $name', (tester) async {
        setScreen(tester, size, 1);
        await HiveDatabase.settingsBox.put('dark_mode', dark);
        final app = await pumpApp(tester);
        expectNoOverflow(tester, 'dashboard');

        // No phone bottom bar; the dashboard instead of the phone's home.
        expect(find.byType(AppNavBar), findsNothing);
        expect(find.byKey(const ValueKey('desktop-new-sale')), findsOneWidget);
        expect(find.text('PSN Corner Store'), findsWidgets);
        expect(find.byKey(const ValueKey('stat-net-sales')), findsOneWidget);
        // Today: 2 × 5,000 + 3 × 700.
        expect(find.text('TZS 12,100'), findsWidgets);
        await tester.scrollUntilVisible(find.text('Cash in drawer'), 200,
            scrollable: find
                .descendant(
                    of: find.byType(ListView).last,
                    matching: find.byType(Scrollable))
                .first);
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'dashboard bottom');
        await screenshot(tester, app.shot, 'desktop_dashboard_$name');

        // A group opens, and its page opens with its link lit.
        await tester.tap(find.byKey(const ValueKey('menu-Sell')));
        await tester.pumpAndSettle();
        await screenshot(tester, app.shot, 'desktop_sell_open_$name');
        await tester.tap(find.byKey(const ValueKey('menu-link-/sales')));
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'sales');
        expect(app.router.state.uri.path, '/sales');
        expect(find.byType(AppNavBar), findsNothing);
        await screenshot(tester, app.shot, 'desktop_sales_$name');
      });
    }
  }

  testWidgets('Ctrl+K finds a product; Ctrl+N starts a sale', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpApp(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('desktop-search')), 'coca');
    await tester.pumpAndSettle();
    expect(find.text('Cocacola'), findsOneWidget);
    await screenshot(tester, app.shot, 'desktop_search');
    await tester.tap(find.text('Cocacola'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/products/view/2');
    expectNoOverflow(tester, 'product page');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    // The selling screen, with its search ready for the scanner.
    expect(find.byKey(const ValueKey('sell-search')), findsOneWidget);
    // The top bar's back arrow returns.
    await tester.tap(find.byKey(const ValueKey('desktop-back')));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/products/view/2');
  });

  testWidgets('a phone-sized window keeps the phone layout', (tester) async {
    setScreen(tester, const Size(420, 860), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    await pumpApp(tester);
    expect(find.byType(AppNavBar), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-new-sale')), findsNothing);
  });
}
