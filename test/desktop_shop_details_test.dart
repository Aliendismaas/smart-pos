import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/manage/presentation/pages/manage_page.dart';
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
    hiveDir = await Directory.systemTemp.createTemp('desktop_shop_details_test');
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
    testWidgets('shop details: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app =
          await pumpDesktopApp(tester,
          products: const [], initialLocation: '/shop');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('shop-main'), findsOneWidget);
      expect(_key('shop-pay'), findsOneWidget);
      expect(_key('shop-save'), findsOneWidget);
      expectNoOverflow(tester, 'shop details');
      await screenshot(tester, app.shot, 'desktop_shop_details_$name');
    });
  }

  testWidgets('saving keeps the page open; the More page goes to the dashboard',
      (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    final app = await pumpDesktopApp(tester,
        products: const [], initialLocation: '/shop');
    await tester.enterText(find.byType(TextField).first, 'Mama Store');
    await tester.tap(_key('shop-save'));
    await tester.pumpAndSettle();
    expect(find.text('Shop details saved'), findsOneWidget);
    expect(_key('shop-page'), findsOneWidget);
    expect(find.byType(ManagePage), findsNothing);
    expect(app.router.routerDelegate.currentConfiguration.uri.path, '/shop');

    app.router.go('/manage');
    await tester.pumpAndSettle();
    expect(find.byType(ManagePage), findsNothing);
    expect(app.router.routerDelegate.currentConfiguration.uri.path, '/home');
  });
}
