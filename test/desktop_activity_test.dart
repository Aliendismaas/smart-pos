import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/safety/activity_log.dart';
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
    hiveDir = await Directory.systemTemp.createTemp('desktop_activity_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.safetyBoxName, bytes: Uint8List(0));
    await ActivityLog.add(ActivityKind.productChanged,
        subject: 'Rice 5kg',
        changes: const [(field: 'Price', from: 15000, to: 16000)],
        byName: 'Asha');
    await ActivityLog.add(ActivityKind.cashOut,
        subject: 'Cash drawer', amount: 5000, note: 'Boda', byName: 'Neema');
    await ActivityLog.add(ActivityKind.staffAdded,
        subject: 'Juma', byName: 'Asha');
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
    testWidgets('activity log: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/activity');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(find.text('Rice 5kg'), findsOneWidget);
      expect(find.text('Price: TZS 15,000 → TZS 16,000'), findsOneWidget);
      expectNoOverflow(tester, 'activity');
      await screenshot(tester, app.shot, 'desktop_activity_$name');

      // Money only.
      await tester.tap(_key('activity-group-money'));
      await tester.pumpAndSettle();
      expect(find.text('Rice 5kg'), findsNothing);
      expect(find.text('Boda'), findsOneWidget);

      // Search across all.
      await tester.tap(_key('activity-group-all'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.descendant(
              of: _key('activity-search'), matching: find.byType(TextField)),
          'juma');
      await tester.pumpAndSettle();
      expect(find.text('Juma'), findsOneWidget);
      expect(find.text('Rice 5kg'), findsNothing);
      expectNoOverflow(tester, 'activity search');
    });
  }
}
