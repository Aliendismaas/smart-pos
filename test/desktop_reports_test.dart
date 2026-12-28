import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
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

SaleTransaction _sale(String id, double total, DateTime at) => SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
          productId: 'rice',
          productName: 'Rice 5kg',
          price: total,
          quantity: 1,
          total: total,
          costPrice: total * 0.75,
        ),
      ],
      totalAmount: total,
      discountAmount: 0,
      paymentMethod: 'Cash',
    );

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;
  final now = DateTime.now();
  final thisMonth = DateTime(now.year, now.month, 1, 10);
  final lastMonth = DateTime(now.year, now.month - 1, 3, 10);

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_reports_test');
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
    testWidgets('reports: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products,
          sales: [
            _sale('s1', 100000, thisMonth),
            _sale('s2', 40000, lastMonth),
          ],
          expenses: [
            Expense(
              id: 'e1',
              title: 'Shop rent',
              description: '',
              amount: 50000,
              dateTime: thisMonth,
              category: 'Rent',
              type: 'unplanned',
              frequency: 'none',
            ),
          ],
          initialLocation: '/dashboard');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(
          find.descendant(
              of: _key('reports-sales'),
              matching: find.text('TZS 100,000')),
          findsOneWidget);
      // Same as Profit & loss: 100,000 sales − 75,000 cost of the goods
      // − 50,000 expenses.
      expect(
          find.descendant(
              of: _key('reports-net'), matching: find.text('−TZS 25,000')),
          findsOneWidget);
      expect(_key('reports-next'), findsOneWidget);
      expectNoOverflow(tester, 'reports');
      await screenshot(tester, app.shot, 'desktop_reports_$name');

      // A month back.
      await tester.tap(_key('reports-prev'));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: _key('reports-sales'), matching: find.text('TZS 40,000')),
          findsOneWidget);
      expectNoOverflow(tester, 'last month');

      // The month picker is a window.
      await tester.tap(_key('reports-month'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expectNoOverflow(tester, 'month picker');
      await screenshot(tester, app.shot, 'desktop_reports_month_$name');
    });
  }
}
