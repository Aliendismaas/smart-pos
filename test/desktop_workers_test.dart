import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/desktop/widgets/detail_parts.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/features/workers/work_store.dart';
import 'package:billing_app/features/workers/worker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  late Worker neema;
  late Worker juma;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_workers_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.dayBookBoxName, bytes: Uint8List(0));
    final now = DateTime.now();
    neema = Worker.create(
        name: 'Neema Mushi',
        rate: const PayRate(PayKind.monthly, 310000),
        leaveDays: 2,
        joinedOn: DateTime(2024, 3, 1),
        now: now);
    juma = Worker.create(
        name: 'Juma Said',
        rate: const PayRate(PayKind.daily, 12000),
        leaveDays: 0,
        joinedOn: DateTime(2025, 1, 1),
        now: now);
    await WorkStore.saveWorker(neema);
    await WorkStore.saveWorker(juma);
    await WorkStore.mark(
        neema, DateTime(now.year, now.month, now.day), DayStatus.present);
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
    testWidgets('workers: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/workers');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(
          find.descendant(
              of: _key('workers-here'), matching: find.text('1 of 2')),
          findsOneWidget);
      expect(_key('worker-${neema.id}'), findsOneWidget);
      expect(_key('worker-${juma.id}'), findsOneWidget);
      expectNoOverflow(tester, 'workers');
      await screenshot(tester, app.shot, 'desktop_workers_$name');

      // The day before has nobody marked.
      await tester.tap(_key('workers-prev'));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: _key('workers-here'), matching: find.text('0 of 2')),
          findsOneWidget);
      expectNoOverflow(tester, 'day before');
    });
  }

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('worker page: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/workers');
      await tester.tap(_key('worker-${neema.id}'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/workers/${neema.id}');
      expect(_key('worker-page'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expect(_key('worker-days'), findsOneWidget);
      expect(_key('worker-sums'), findsOneWidget);
      expect(_key('pay-salary'), findsOneWidget);
      expectNoOverflow(tester, 'worker $name');
      await screenshot(tester, app.shot, 'desktop_worker_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/workers');
    });
  }

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1024, 620), true),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('worker window: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/workers/${neema.id}');

      // Changing a worker is a window over their page.
      await tester.tap(_key('worker-edit'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/workers/edit/${neema.id}');
      expect(_key('worker-window'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expect(_key('worker-delete'), findsOneWidget);
      expect(_key('worker-left'), findsOneWidget);
      expectNoOverflow(tester, 'worker window $name');
      await screenshot(tester, app.shot, 'desktop_worker_edit_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/workers/${neema.id}');

      // A new one starts empty, and can't be saved without pay.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/workers');
      await tester.tap(_key('workers-add'));
      await tester.pumpAndSettle();
      expect(_key('worker-window'), findsOneWidget);
      expect(_key('worker-delete'), findsNothing);
      await tester.enterText(_key('worker-name'), 'Juma');
      await tester.pumpAndSettle();
      expect(
          tester.widget<ButtonStyleButton>(_key('worker-save')).onPressed,
          isNull);
      expectNoOverflow(tester, 'new worker $name');
      await screenshot(tester, app.shot, 'desktop_worker_new_$name');
    });
  }

  for (final dark in [false, true]) {
    testWidgets('my attendance on a computer (dark: $dark)', (tester) async {
      setScreen(tester, const Size(1360, 820), 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final kelvin = StaffMember.create(
          name: 'Kelvin', role: StaffRole.cashier, pin: '1234');
      await StaffSession.instance.store.save(StaffMember.create(
          name: 'Asha', role: StaffRole.owner, pin: '4321'));
      await StaffSession.instance.store.save(kelvin);
      StaffSession.instance.signInAs(kelvin);
      final now = DateTime.now();
      final me = Worker.create(
              name: 'Kelvin',
              rate: const PayRate(PayKind.daily, 10000),
              leaveDays: 0,
              joinedOn: DateTime(2025, 1, 1),
              now: now)
          .copyWith(staffId: kelvin.id);
      await WorkStore.saveWorker(me);
      addTearDown(() => WorkStore.deleteWorker(me));

      // The dashboard asks first, with the button at the end of the row.
      final app = await pumpDesktopApp(tester, products: _products);
      final button = tester.getRect(_key('home-clock-in'));
      final row = tester.getRect(find.ancestor(
          of: _key('home-clock-in'), matching: find.byType(SectionCard)));
      expect(row.right - button.right, lessThan(30),
          reason: 'Clock in sits at the right end');

      app.router.push('/my-attendance');
      await tester.pumpAndSettle();
      expect(_key('my-attendance-page'), findsOneWidget);
      expect(find.byType(DetailHeader), findsOneWidget);
      expect(find.text('Not clocked in'), findsWidgets);
      expect(find.text('No times this month yet.'), findsOneWidget);
      await tester.tap(_key('clock-me'));
      await tester.pumpAndSettle();
      expect(find.text('Clock out'), findsOneWidget);
      expect(find.textContaining('In since'), findsWidgets);
      expect(find.textContaining('TZS'), findsNothing, reason: 'no pay here');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'my attendance');
      await screenshot(tester, app.shot,
          'desktop_my_attendance_${dark ? 'dark' : 'light'}');
    });
  }

  testWidgets('lock from the side menu or with Ctrl L', (tester) async {
    setScreen(tester, const Size(1360, 820), 1);
    await HiveDatabase.settingsBox.put('dark_mode', false);
    // No PIN login: no lock button.
    StaffStore.clearMemory();
    StaffSession.instance.reset();
    final plain = await pumpDesktopApp(tester, products: _products);
    expect(_key('desktop-lock'), findsNothing);
    expect(plain.router.state.uri.path, '/home');
    await tester.pumpWidget(const SizedBox());

    final owner =
        StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '4321');
    await StaffSession.instance.store.save(owner);
    StaffSession.instance.signInAs(owner);
    final app = await pumpDesktopApp(tester, products: _products);
    expect(_key('desktop-lock'), findsOneWidget);
    await tester.tap(_key('desktop-lock'));
    await tester.pumpAndSettle();
    expect(StaffSession.instance.locked, isTrue);
    expect(app.router.state.uri.path, '/lock');
    if (find.text('Enter your PIN').evaluate().isEmpty) {
      // Others from earlier tests are on the list too.
      await tester.tap(_key('lock-person-${owner.id}'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Enter your PIN'), findsOneWidget);

    for (final k in [
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit1,
    ]) {
      await tester.sendKeyEvent(k);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(StaffSession.instance.locked, isFalse);
    expect(app.router.state.uri.path, '/home');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/lock');
  });
}
