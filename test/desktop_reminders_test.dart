import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/reminders/reminders.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '2',
      price: 16000,
      stock: 0,
      trackStock: true),
  Product(
      id: 'sugar',
      name: 'Sugar 1kg',
      barcode: '3',
      price: 3500,
      stock: 2,
      trackStock: true,
      reorderLevel: 5),
  Product(
      id: 'oil',
      name: 'Cooking oil 1L',
      barcode: '4',
      price: 6000,
      stock: 40,
      trackStock: true),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;
  final now = DateTime.now();

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_reminders_test');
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
    testWidgets('reminders: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products,
          expenses: [
            Expense(
              id: 'e1',
              title: 'Shop rent',
              description: '',
              amount: 150000,
              dateTime: DateTime(now.year, now.month - 1, 3),
              category: 'Rent',
              type: 'recurring',
              frequency: 'monthly',
            ),
          ],
          initialLocation: '/reminders');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(find.text('Rice 5kg'), findsOneWidget);
      expect(find.text('Sugar 1kg'), findsOneWidget);
      expect(find.text('Cooking oil 1L'), findsNothing);
      expect(find.text('Shop rent'), findsOneWidget);
      expectNoOverflow(tester, 'reminders');
      await screenshot(tester, app.shot, 'desktop_reminders_$name');

      // Expenses only.
      await tester.tap(_key('reminders-kind-expenses'));
      await tester.pumpAndSettle();
      expect(find.text('Rice 5kg'), findsNothing);
      expect(find.text('Shop rent'), findsOneWidget);

      // A row opens what it is about.
      await tester.tap(find.text('Shop rent'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/expenses');
    });
    testWidgets('reminder settings: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/reminders/settings');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('reminders-about'), findsOneWidget);
      expect(_key('reminders-when'), findsOneWidget);
      expect(find.text('5 of 5 on'), findsOneWidget);
      expectNoOverflow(tester, 'reminder settings');
      await screenshot(tester, app.shot, 'desktop_reminder_settings_$name');

      // A kind turns off from its row.
      await tester.tap(_key('reminders-orders'));
      await tester.pumpAndSettle();
      expect(ReminderSettings.current.off, contains(ReminderKind.orders));
      expect(find.text('4 of 5 on'), findsOneWidget);

      // Days are picked right on the page.
      await tester.ensureVisible(_key('reminders-debt-days'));
      await tester.tap(find.descendant(
          of: _key('reminders-debt-days'), matching: find.text('14 days')));
      await tester.pumpAndSettle();
      expect(ReminderSettings.current.debtDays, 14);

      await tester.tap(_key('reminders-orders'));
      await tester.pumpAndSettle();
      await ReminderSettings.current.copyWith(debtDays: 7).save();
    });
  }
}
