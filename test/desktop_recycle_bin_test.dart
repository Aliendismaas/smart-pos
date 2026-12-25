import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/safety/recycle_bin.dart';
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
    hiveDir = await Directory.systemTemp.createTemp('desktop_bin_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.safetyBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  setUp(() async {
    onWindows = true;
    StaffSession.instance.reset();
    await RecycleBin.eraseAll();
    await RecycleBin.put(
        collection: 'customers',
        itemId: 'c1',
        data: const {'name': 'Halima Said', 'phone': ''},
        name: 'Halima Said');
    await RecycleBin.put(
        collection: 'expenses',
        itemId: 'e1',
        data: const {'title': 'Boda'},
        name: 'Boda',
        amount: 3000);
  });
  tearDown(() => onWindows = false);

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('recycle bin: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/recycle-bin');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(find.text('Halima Said'), findsOneWidget);
      expect(find.text('Boda'), findsOneWidget);
      expect(_key('bin-empty'), findsOneWidget);
      expectNoOverflow(tester, 'recycle bin');
      await screenshot(tester, app.shot, 'desktop_bin_$name');

      // A row opens as a window with Restore and Delete for good.
      await tester.tap(find.text('Boda'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Delete for good'), findsOneWidget);
      expectNoOverflow(tester, 'bin window');
      await screenshot(tester, app.shot, 'desktop_bin_open_$name');
    });
  }
}
