import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_printer_test');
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
    (Size(1024, 620), true),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('printer: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app =
          await pumpDesktopApp(tester,
          products: const [], initialLocation: '/settings');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('printer-how'), findsOneWidget);
      expect(find.text('58 mm paper'), findsOneWidget);
      expectNoOverflow(tester, 'printer');
      await screenshot(tester, app.shot, 'desktop_printer_$name');

      await tester.tap(_key('printer-look'));
      await tester.pumpAndSettle();
      expect(_key('receipt-preview'), findsOneWidget);
    });
  }
}
