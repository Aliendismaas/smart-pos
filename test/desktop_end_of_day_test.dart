import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(id: 'rice', name: 'Rice 5kg', barcode: '2', price: 16000),
];

SaleTransaction _sale(String id, double total, DateTime at, String pay) =>
    SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
            productId: 'rice',
            productName: 'Rice 5kg',
            price: total,
            quantity: 1,
            total: total,
            costPrice: total * 0.75),
      ],
      totalAmount: total,
      discountAmount: 0,
      paymentMethod: pay,
    );

List<SaleTransaction> _sales() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 9);
  return [
    _sale('a', 8000, today, 'Cash'),
    _sale('b', 4000, today.add(const Duration(hours: 1)), 'Cash'),
    _sale('c', 20000, today.add(const Duration(hours: 2)), 'Mobile Money'),
  ];
}

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 150,
      scrollable: find
          .descendant(of: _key('eod-page'), matching: find.byType(Scrollable))
          .first);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_eod_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.dayBookBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  setUp(() async {
    onWindows = true;
    StaffSession.instance.reset();
    await HiveDatabase.box(HiveDatabase.dayBookBoxName).clear();
  });
  tearDown(() => onWindows = false);

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('end of day: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, sales: _sales(), initialLocation: '/end-of-day');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(
          find.descendant(
              of: _key('eod-net'), matching: find.text('TZS 32,000')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('eod-profit'), matching: find.text('TZS 8,000')),
          findsOneWidget);
      // No float yet: the cash sales are what should be in the drawer.
      expect(
          find.descendant(
              of: _key('eod-expected'), matching: find.text('TZS 12,000')),
          findsOneWidget);
      expectNoOverflow(tester, 'eod');
      await screenshot(tester, app.shot, 'desktop_eod_$name');

      // Cash out opens as a window in the middle.
      await tester.tap(_key('eod-cash-out'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expectNoOverflow(tester, 'cash out window');
      await screenshot(tester, app.shot, 'desktop_eod_cash_out_$name');
      await tester.enterText(
          find.ancestor(
              of: find.text('Amount'), matching: find.byType(TextField)),
          '2000');
      await tester.tap(find.text('Paid a supplier'));
      await tester.pump();
      await tester.tap(find.text('Take cash out'));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: _key('eod-expected'), matching: find.text('TZS 10,000')),
          findsOneWidget);

      // Count: one 10,000 note balances it.
      await _tap(tester, find.byTooltip('One more 10,000 note'));
      expect(
          find.descendant(of: _key('eod-counted'), matching: find.text('Balanced')),
          findsOneWidget);

      // Close the day.
      await tester.ensureVisible(_key('eod-close'));
      await tester.pumpAndSettle();
      await tester.tap(_key('eod-close'));
      await tester.pumpAndSettle();
      expect(find.text('Close the day?'), findsOneWidget);
      await tester.tap(find.text('Close day').last);
      await tester.pumpAndSettle();
      final now = DateTime.now();
      final saved =
          DayBookStore().load(DateTime(now.year, now.month, now.day));
      expect(saved.isClosed, isTrue);
      expect(saved.close!.counted, 10000);
      expect(_key('eod-close'), findsNothing);
      expectNoOverflow(tester, 'closed');
      await screenshot(tester, app.shot, 'desktop_eod_closed_$name');
    });
  }
}
