import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_top_bar_test');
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
  tearDown(() async {
    onWindows = false;
    await L10n.set(AppLanguage.en);
  });

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';

    testWidgets('bell panel: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/dashboard');

      await tester.tap(_key('desktop-bell'));
      await tester.pumpAndSettle();
      expect(find.text('Needs attention'), findsWidgets);
      expect(_key('attention-stock'), findsOneWidget);
      expect(find.text('2 products need restocking'), findsOneWidget);
      expectNoOverflow(tester, 'bell panel');
      await screenshot(tester, app.shot, 'desktop_bell_$name');

      // A row opens the page that deals with it.
      await tester.tap(_key('attention-stock'));
      await tester.pumpAndSettle();
      expect(find.text('Needs attention'), findsNothing);
      expect(find.text('Rice 5kg'), findsWidgets);
    });

    testWidgets('language menu: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/dashboard');

      await tester.tap(_key('desktop-language'));
      await tester.pumpAndSettle();
      expect(_key('language-en'), findsOneWidget);
      expect(_key('language-sw'), findsOneWidget);
      expectNoOverflow(tester, 'language menu');
      await screenshot(tester, app.shot, 'desktop_language_$name');

      await tester.tap(_key('language-sw'));
      await tester.pumpAndSettle();
      expect(L10n.current, AppLanguage.sw);
      expect(_key('language-sw'), findsNothing);
      expectNoOverflow(tester, 'swahili');
    });

    testWidgets('businesses: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/dashboard');

      await tester.tap(_key('sidebar-business'));
      await tester.pumpAndSettle();
      expect(_key('sidebar-businesses'), findsOneWidget);
      expect(_key('sidebar-business-add'), findsOneWidget);
      expectNoOverflow(tester, 'business list');
      await screenshot(tester, app.shot, 'desktop_business_list_$name');

      await tester.tap(_key('sidebar-business-all'));
      await tester.pumpAndSettle();
      expect(_key('sidebar-businesses'), findsNothing);
      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('add-business'), findsOneWidget);
      expect(find.textContaining('Open now'), findsOneWidget);
      expectNoOverflow(tester, 'businesses page');
      await screenshot(tester, app.shot, 'desktop_businesses_$name');

      // Adding one opens a window over the page.
      await tester.tap(_key('add-business'));
      await tester.pumpAndSettle();
      expect(_key('new-business-window'), findsOneWidget);
      expect(_key('create-business'), findsOneWidget);
      await tester.enterText(_key('business-name'), 'Asha Salon');
      await tester.tap(_key('business-type'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choice-Salon & beauty'))
          .evaluate()
          .isNotEmpty
          ? find.byKey(const ValueKey('choice-Salon & beauty'))
          : find.byType(MenuItemButton).first);
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'new business window');
      await screenshot(tester, app.shot, 'desktop_new_business_$name');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_key('new-business-window'), findsNothing);
      expect(_key('add-business'), findsOneWidget);
    });
  }
}
