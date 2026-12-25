import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/accounts/account_store.dart';
import 'package:billing_app/features/accounts/money_account.dart';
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
  Product(id: 'rice', name: 'Rice 5kg', barcode: '2', price: 16000),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_accounts_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox(HiveDatabase.dayBookBoxName, bytes: Uint8List(0));
    final [cash, mobile, _] = MoneyAccount.main;
    final morning = DateTime.now().subtract(const Duration(hours: 1));
    await AccountStore.setBalance(cash, 20000, time: morning);
    await AccountStore.moneyIn(mobile, 50000,
        note: 'Owner top-up', time: morning);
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
    testWidgets('cash & bank: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/accounts');

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(
          find.descendant(
              of: _key('accounts-total'), matching: find.text('TZS 70,000')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _key('accounts-kind-mobile'),
              matching: find.text('TZS 50,000')),
          findsOneWidget);
      expect(_key('account-${MoneyAccount.cashId}'), findsOneWidget);
      expectNoOverflow(tester, 'cash & bank');
      await screenshot(tester, app.shot, 'desktop_accounts_$name');

      // Moving money is a window.
      await tester.tap(_key('accounts-move'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expectNoOverflow(tester, 'move money');
      await screenshot(tester, app.shot, 'desktop_accounts_move_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      // An account opens as a page beside the menu.
      await tester.tap(_key('account-${MoneyAccount.cashId}'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/accounts/${MoneyAccount.cashId}');
      expect(_key('account-page'), findsOneWidget);
      expect(_key('phone-window'), findsNothing);
      expect(_key('check-balance'), findsOneWidget);
      expectNoOverflow(tester, 'account page');
      await screenshot(tester, app.shot, 'desktop_account_page_$name');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/accounts');
    });
  }
}
