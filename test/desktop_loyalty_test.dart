import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/loyalty/loyalty.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(id: 'rice', name: 'Rice 5kg', barcode: '2', price: 16000),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_loyalty_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.customersBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.dayBookBoxName, bytes: Uint8List(0));
    final asha = Customer(
        id: 'asha', name: 'Asha Mollel', createdAt: DateTime(2026));
    final juma =
        Customer(id: 'juma', name: 'Juma Ali', createdAt: DateTime(2026));
    final store = CustomerStore();
    await store.saveCustomer(asha);
    await store.saveCustomer(juma);
    await LoyaltyStore.saveRules(
        const LoyaltyRules(on: true, spend: 1000, value: 10));
    await LoyaltyStore.give(asha, 120);
    await LoyaltyStore.give(juma, 30);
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
    testWidgets('loyalty: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/loyalty');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(
          find.descendant(
              of: _key('loyalty-total'), matching: find.text('150')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('loyalty-worth'), matching: find.text('TZS 1,500')),
          findsOneWidget);
      expect(_key('loyalty-asha'), findsOneWidget);
      expect(_key('loyalty-save'), findsNothing);
      expectNoOverflow(tester, 'loyalty');
      await screenshot(tester, app.shot, 'desktop_loyalty_$name');

      // A change shows Save in the header.
      await tester.ensureVisible(_key('loyalty-credit'));
      await tester.pumpAndSettle();
      await tester.tap(_key('loyalty-credit'));
      await tester.pumpAndSettle();
      expect(_key('loyalty-save'), findsOneWidget);
      expectNoOverflow(tester, 'loyalty changed');
    });
  }
}
