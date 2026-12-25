import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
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

Expense _expense(String id, String title, String type, double amount,
        DateTime at,
        {bool monthly = false, bool drawer = false}) =>
    Expense(
      id: id,
      title: title,
      description: '',
      amount: amount,
      dateTime: at,
      category: type,
      type: monthly ? 'recurring' : 'unplanned',
      frequency: monthly ? 'monthly' : 'none',
      fromDrawer: drawer,
    );

List<Expense> _expenses() {
  final now = DateTime.now();
  final month = DateTime(now.year, now.month, 1, 9);
  final last = DateTime(now.year, now.month - 1, 5, 9);
  return [
    _expense('e1', 'Shop rent', 'Rent', 150000, month, monthly: true),
    _expense('e2', 'Boda to market', 'Transport', 3000, month,
        drawer: true),
    _expense('e3', 'Boda back', 'Transport', 2000,
        month.add(const Duration(hours: 2)), drawer: true),
    // Last month's internet, not added yet this month.
    _expense('e4', 'Internet bundle', 'Phone & internet', 30000, last,
        monthly: true),
  ];
}

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_expenses_test');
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
    testWidgets('expenses: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products,
          expenses: _expenses(),
          initialLocation: '/expenses');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(
          find.descendant(
              of: _key('expenses-spent'),
              matching: find.text('TZS 155,000')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('expenses-drawer'), matching: find.text('TZS 5,000')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('expenses-due'), matching: find.text('TZS 30,000')),
          findsOneWidget);
      expect(_key('expense-e1'), findsOneWidget);
      expect(_key('expense-e4'), findsNothing);
      expectNoOverflow(tester, 'expenses');
      await screenshot(tester, app.shot, 'desktop_expenses_$name');

      // Transport only.
      await tester.tap(_key('expenses-type-Transport'));
      await tester.pumpAndSettle();
      expect(_key('expense-e2'), findsOneWidget);
      expect(_key('expense-e1'), findsNothing);
      await tester.tap(_key('expenses-type-all'));
      await tester.pumpAndSettle();

      // An expense opens as a window, not a bottom sheet.
      await tester.tap(_key('expense-e1'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expectNoOverflow(tester, 'expense window');
      await screenshot(tester, app.shot, 'desktop_expense_open_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      // Adding one is a window over the list.
      await tester.tap(_key('expenses-add'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/expenses/add');
      expect(_key('expense-window'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expect(_key('expense-save'), findsOneWidget);
      await tester.enterText(_key('expense-amount'), '25000');
      await tester.pumpAndSettle();
      expect(find.text('TZS 25,000'), findsWidgets);
      expectNoOverflow(tester, 'add expense');
      await screenshot(tester, app.shot, 'desktop_expense_add_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/expenses');
    });
  }
}
