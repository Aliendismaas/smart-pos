import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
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
    hiveDir = await Directory.systemTemp.createTemp('desktop_staff_test');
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
    await StaffSession.instance.turnOff();
    StaffSession.instance.reset();
  });

  testWidgets('staff: before PIN login is on', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    final app = await pumpDesktopApp(tester,
        products: _products, initialLocation: '/staff');
    expect(find.byType(DesktopPageHeader), findsOneWidget);
    expect(_key('staff-setup'), findsOneWidget);
    expectNoOverflow(tester, 'staff intro');
    await screenshot(tester, app.shot, 'desktop_staff_intro');
  });

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('staff: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final boss =
          StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '4321');
      final neema = StaffMember.create(
          name: 'Neema', role: StaffRole.cashier, pin: '1234');
      await tester.runAsync(() async {
        await StaffSession.instance.store.save(boss);
        await StaffSession.instance.store.save(neema);
      });
      StaffSession.instance.signInAs(boss);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/staff');

      expect(_key('staff-${boss.id}'), findsOneWidget);
      expect(_key('staff-${neema.id}'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expectNoOverflow(tester, 'staff');
      await screenshot(tester, app.shot, 'desktop_staff_$name');

      // A person opens as a window.
      await tester.tap(_key('staff-${neema.id}'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/staff/edit/${neema.id}');
      expect(_key('staff-window'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expect(_key('staff-remove'), findsOneWidget);
      expectNoOverflow(tester, 'staff window');
      await screenshot(tester, app.shot, 'desktop_staff_edit_$name');
    });
  }
}
