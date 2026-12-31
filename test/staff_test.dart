import 'dart:convert';

import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/services/google_auth.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/account/account_photo.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/sales/data/repositories/sales_repository_impl.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/presentation/sales_overview.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/pages/lock_page.dart';
import 'package:billing_app/features/staff/pages/no_access_page.dart';
import 'package:billing_app/features/staff/pages/staff_edit_page.dart';
import 'package:billing_app/features/staff/pages/staff_page.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:go_router/go_router.dart';

import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/core/db/sale_table.dart';

class _Shops implements ShopRepository {
  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Duka la Asha'));

  @override
  Future<Either<Failure, void>> updateShop(Shop shop) async =>
      const Right(null);
}

StaffSession get session => StaffSession.instance;

Future<(StaffMember, StaffMember, StaffMember)> _team() async {
  final owner =
      StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '2468');
  final manager =
      StaffMember.create(name: 'Baraka', role: StaffRole.manager, pin: '13579');
  final cashier =
      StaffMember.create(name: 'Neema', role: StaffRole.cashier, pin: '1234');
  for (final m in [owner, manager, cashier]) {
    await session.store.save(m);
  }
  session.refresh();
  return (owner, manager, cashier);
}

void main() {
  setUp(() {
    StaffStore.clearMemory();
    session.reset();
  });

  group('roles and PINs', () {
    test('what each role may do', () {
      for (final p in Permission.values) {
        expect(StaffRole.owner.can(p), isTrue);
        expect(StaffRole.cashier.can(p), isFalse);
      }
      expect(StaffRole.manager.can(Permission.manageProducts), isTrue);
      expect(StaffRole.manager.can(Permission.viewReports), isTrue);
      expect(StaffRole.manager.can(Permission.manageStaff), isFalse);
      expect(StaffRole.manager.can(Permission.manageAccount), isFalse);
      expect(StaffRole.manager.can(Permission.manageShop), isFalse);

      expect(permissionFor('/products/edit/p1'), Permission.manageProducts);
      expect(permissionFor('/products'), isNull);
      expect(permissionFor('/inventory/count'), Permission.manageStock);
      expect(permissionFor('/end-of-day'), Permission.viewReports);
      expect(permissionFor('/staff/edit'), Permission.manageStaff);
      expect(permissionFor('/customers/c1'), isNull);
      expect(permissionFor('/settings'), isNull, reason: 'printer');
    });

    test('PINs are stored salted and hashed, never as is', () {
      final m = StaffMember.create(
          name: ' Neema ', role: StaffRole.cashier, pin: '1234');
      expect(m.name, 'Neema');
      expect(m.checkPin('1234'), isTrue);
      expect(m.checkPin('1235'), isFalse);
      expect(m.checkPin('12340'), isFalse);
      expect(m.toMap().values, isNot(contains('1234')));
      expect(m.pinLength, 4);
      final other =
          StaffMember.create(name: 'B', role: StaffRole.cashier, pin: '1234');
      expect(other.pinHash, isNot(m.pinHash), reason: 'own salt');

      final back = StaffMember.fromMap(m.toMap());
      expect(back.checkPin('1234'), isTrue);
      expect(back.role, StaffRole.cashier);
      final changed = back.copyWith(pin: '987654');
      expect(changed.checkPin('987654'), isTrue);
      expect(changed.checkPin('1234'), isFalse);
      expect(changed.pinLength, 6);
      expect(changed.salt, isNot(back.salt));

      expect(StaffMember.validPin('123'), isFalse);
      expect(StaffMember.validPin('1234567'), isFalse);
      expect(StaffMember.validPin('12a4'), isFalse);
      expect(StaffMember.validPin('000000'), isTrue);
    });
  });

  group('session', () {
    test('with no staff everyone can do everything', () {
      expect(session.enabled, isFalse);
      expect(session.locked, isFalse);
      expect(session.can(Permission.manageStaff), isTrue);
      expect(staffRedirect(Uri.parse('/inventory')), isNull);
    });

    test('PIN login locks the till and limits each role', () async {
      final (owner, _, cashier) = await _team();
      expect(session.enabled, isTrue);
      expect(session.locked, isTrue);
      expect(session.can(Permission.manageProducts), isFalse);
      expect(staffRedirect(Uri.parse('/home')), '/lock');
      expect(staffRedirect(Uri.parse('/products?filter=restock')),
          '/lock?from=%2Fproducts%3Ffilter%3Drestock');
      expect(staffRedirect(Uri.parse('/lock')), isNull);

      expect(session.unlock(cashier, '1234').ok, isTrue);
      expect(session.current!.name, 'Neema');
      expect(staffRedirect(Uri.parse('/lock?from=%2Fsales')), '/sales');
      expect(staffRedirect(Uri.parse('/lock')), '/home');
      expect(staffRedirect(Uri.parse('/inventory')),
          '/no-access?from=%2Finventory');
      // Signing in as someone else from there goes back to it.
      session.lock();
      expect(staffRedirect(Uri.parse('/no-access?from=%2Finventory')),
          '/lock?from=%2Finventory');
      session.unlock(cashier, '1234');
      expect(staffRedirect(Uri.parse('/customers')), isNull);
      expect(staffRedirect(Uri.parse('/checkout')), isNull);

      session.lock();
      session.unlock(owner, '2468');
      expect(staffRedirect(Uri.parse('/staff')), isNull);
      expect(session.can(Permission.manageAccount), isTrue);
    });

    test('wrong PINs make you wait, longer each time', () async {
      final (_, _, cashier) = await _team();
      var t = DateTime(2026, 12, 14, 9);
      session.now = () => t;
      for (var left = 4; left >= 1; left--) {
        final r = session.unlock(cashier, '0000');
        expect(r.ok, isFalse);
        expect(r.triesLeft, left);
      }
      var r = session.unlock(cashier, '0000');
      expect(r.waitUntil, t.add(const Duration(seconds: 30)));
      // Even the right PIN waits.
      expect(session.unlock(cashier, '1234').ok, isFalse);

      t = t.add(const Duration(seconds: 31));
      for (var i = 0; i < 5; i++) {
        r = session.unlock(cashier, '0000');
      }
      expect(r.waitUntil, t.add(const Duration(seconds: 60)));
      t = t.add(const Duration(seconds: 61));
      expect(session.unlock(cashier, '1234').ok, isTrue);
      // Tries start over after a good PIN.
      session.lock();
      expect(session.unlock(cashier, '0000').triesLeft, 4);
    });

    test('locks after 5 minutes in the background', () async {
      final (_, _, cashier) = await _team();
      var t = DateTime(2026, 12, 14, 9);
      session.now = () => t;
      session.unlock(cashier, '1234');

      session.wentToBackground();
      t = t.add(const Duration(minutes: 4));
      session.cameBack();
      expect(session.locked, isFalse);

      session.wentToBackground();
      t = t.add(const Duration(minutes: 5));
      session.cameBack();
      expect(session.locked, isTrue);
    });

    test('someone switched off or removed is signed out', () async {
      final (_, _, cashier) = await _team();
      session.unlock(cashier, '1234');
      await session.store.save(cashier.copyWith(active: false));
      expect(session.locked, isTrue);
      expect(session.activeMembers.map((m) => m.name), ['Asha', 'Baraka']);
      expect(
          session.unlock(cashier.copyWith(active: false), '1234').ok, isFalse);

      await session.turnOff();
      expect(session.enabled, isFalse);
      expect(session.members, isEmpty);
    });
  });

  group('sync', () {
    late FakeSyncServer server;
    late TestPhone a;
    late TestPhone b;

    setUp(() async {
      server = FakeSyncServer();
      SyncService.client = server.client;
      SyncService.autoSync = false;
      a = await TestPhone.create('staff_a');
      b = await TestPhone.create('staff_b');
      await a.open();
    });

    tearDown(() async {
      await a.destroy();
      await b.destroy();
    });

    test('staff and who served each sale reach the other phone', () async {
      final r = await SyncService.register(
          serverUrl: 'http://pos.test',
          businessName: 'Duka',
          name: 'Asha',
          email: 'asha@example.com',
          password: 'secret12');
      expect(r.success, isTrue);
      final (_, _, cashier) = await _team();
      session.unlock(cashier, '1234');
      await SalesRepositoryImpl().saveSale(SaleTransaction(
        id: 's1',
        dateTime: DateTime(2026, 12, 14, 10),
        items: const [
          SaleItem(
              productId: 'p1',
              productName: 'Soda',
              price: 1000,
              quantity: 1,
              total: 1000),
        ],
        totalAmount: 1000,
        servedById: session.current!.id,
        servedByName: session.current!.name,
      ));
      expect(SaleTable.byId('s1')!.servedByName, 'Neema',
          reason: 'stored by the Hive adapter');
      await SyncService.performSync();
      final row = server.row('asha@example.com', 'staff', cashier.id)!;
      expect(row['role'], 'cashier');
      expect(row.values, isNot(contains('1234')));
      expect(server.row('asha@example.com', 'sales', 's1')!['served_by_name'],
          'Neema');

      await b.open();
      session.reset();
      final login = await SyncService.connect(
          serverUrl: 'http://pos.test',
          email: 'asha@example.com',
          password: 'secret12');
      expect(login.success, isTrue);
      expect(session.enabled, isTrue);
      final there = session.members.firstWhere((m) => m.name == 'Neema');
      expect(session.unlock(there, '1234').ok, isTrue,
          reason: 'the same PIN works on every phone');
      final sale = SaleTable.byId('s1')!;
      expect(sale.servedByName, 'Neema');
      expect(SalesOverview.matches(sale, 'nee'), isTrue);
      expect(saleToSync(sale)['served_by_id'], there.id);
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);

    Future<GlobalKey> pump(WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c,
        {String start = '/home'}) async {
      final shopBloc = ShopBloc(
        getShopUseCase: GetShopUseCase(_Shops()),
        updateShopUseCase: UpdateShopUseCase(_Shops()),
      )..add(LoadShopEvent());
      final router = GoRouter(
        initialLocation: start,
        refreshListenable: session,
        redirect: (_, state) => staffRedirect(state.uri),
        routes: [
          GoRoute(path: '/lock', builder: (_, __) => const LockPage()),
          GoRoute(path: '/no-access', builder: (_, __) => const NoAccessPage()),
          GoRoute(
              path: '/home',
              builder: (_, __) => const Scaffold(body: Text('Home stub'))),
          GoRoute(
              path: '/manage',
              builder: (_, __) => const Scaffold(body: Text('Manage stub'))),
          GoRoute(
              path: '/inventory',
              builder: (_, __) => const Scaffold(body: Text('Inventory stub'))),
          GoRoute(
            path: '/staff',
            builder: (_, __) => const StaffPage(),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) =>
                    StaffEditPage(setup: s.uri.queryParameters['setup'] == '1'),
              ),
              GoRoute(
                path: 'edit/:id',
                builder: (_, s) => StaffEditPage(
                  id: s.pathParameters['id'],
                  reset: s.uri.queryParameters['reset'] == '1',
                ),
              ),
            ],
          ),
        ],
      );
      final shot = GlobalKey();
      await tester.pumpWidget(BlocProvider.value(
        value: shopBloc,
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return shot;
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      if (f.evaluate().isEmpty) {
        // Lazy lists build rows only once they scroll into view.
        await tester.scrollUntilVisible(f, 150,
            scrollable: find.byType(Scrollable).first);
      }
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String key, String text) async {
      final f = find.byKey(ValueKey(key));
      await tester.scrollUntilVisible(f, 120,
          scrollable: find.byType(Scrollable).first);
      await tester.enterText(f, text);
      await tester.pumpAndSettle();
    }

    Future<void> pin(WidgetTester tester, String digits) async {
      for (final d in digits.split('')) {
        await tester.tap(find.byKey(ValueKey('pin-key-$d')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    for (final c in layoutCases) {
      testWidgets('set up staff: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        final shot = await pump(tester, c, start: '/staff');

        expect(find.text('Give everyone their own PIN'), findsOneWidget);
        expectNoOverflow(tester, 'intro');
        await screenshot(tester, shot, 'staff_intro_${c.name}');

        await tap(tester, find.widgetWithText(AppButton, 'Set up staff'));
        expect(find.text('Your owner PIN'), findsOneWidget);
        await type(tester, 'staff-name', 'Asha');
        await type(tester, 'staff-pin', '2468');
        await type(tester, 'staff-repeat', '2460');
        expect(find.text("The PINs don't match"), findsOneWidget);
        await type(tester, 'staff-repeat', '2468');
        expectNoOverflow(tester, 'owner form');
        await tap(tester, find.widgetWithText(AppButton, 'Turn on PIN login'));

        // PIN login is on and the owner is signed in.
        expect(session.enabled, isTrue);
        expect(session.current!.name, 'Asha');
        expect(find.text('Owner · You'), findsOneWidget);

        await tap(tester, find.widgetWithText(AppButton, 'Add staff'));
        await type(tester, 'staff-name', 'asha');
        expect(find.text('Someone already has this name'), findsOneWidget);
        await type(tester, 'staff-name', 'Neema');
        await type(tester, 'staff-pin', '12');
        expect(find.text('Use 4 to 6 numbers'), findsOneWidget);
        await type(tester, 'staff-pin', '1234');
        await type(tester, 'staff-repeat', '1234');
        expectNoOverflow(tester, 'add staff');
        await screenshot(tester, shot, 'staff_add_${c.name}');
        await tap(tester, find.widgetWithText(AppButton, 'Add'));

        expect(find.text('Neema'), findsOneWidget);
        expect(find.text('Cashier'), findsWidgets);
        expectNoOverflow(tester, 'list');
        await screenshot(tester, shot, 'staff_list_${c.name}');

        // Make Neema a manager, then switch her off.
        await tap(tester, find.text('Neema'));
        await tap(tester, find.text('Manager'));
        await tap(tester, find.byType(Switch));
        await tap(tester, find.widgetWithText(AppButton, 'Save changes'));
        expect(find.text("Manager · Can't sign in"), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('lock screen and PIN pad: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        await _team();
        final shot = await pump(tester, c);

        // Starts locked.
        expect(find.text("Who's working?"), findsOneWidget);
        expectNoOverflow(tester, 'people');
        await screenshot(tester, shot, 'lock_people_${c.name}');

        await tap(tester, find.text('Neema'));
        expect(find.text('Enter your PIN'), findsOneWidget);
        await pin(tester, '9999');
        expect(find.text('Wrong PIN. 4 tries left'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));
        expectNoOverflow(tester, 'pin');
        await screenshot(tester, shot, 'lock_pin_${c.name}');
        await pin(tester, '1234');
        expect(find.text('Home stub'), findsOneWidget);

        // A cashier can't open inventory.
        GoRouter.of(tester.element(find.text('Home stub'))).go('/inventory');
        await tester.pumpAndSettle();
        expect(find.text('Ask the owner or a manager'), findsOneWidget);
        expect(find.textContaining('Neema is signed in as Cashier'),
            findsOneWidget);
        expectNoOverflow(tester, 'no access');
        await screenshot(tester, shot, 'lock_no_access_${c.name}');

        // Switch to the manager, who can.
        await tap(tester, find.widgetWithText(AppButton, 'Switch person'));
        expect(find.text("Who's working?"), findsOneWidget);
        await tap(tester, find.text('Baraka'));
        await pin(tester, '13579');
        expect(find.text('Inventory stub'), findsOneWidget,
            reason: 'back where the lock came from');

        await tester.pumpWidget(const SizedBox());
      });
    }

    for (final dark in [false, true]) {
      testWidgets('lock screen on a computer, by keyboard (dark: $dark)',
          (tester) async {
        final c = (
          name: 'computer_${dark ? 'dark' : 'light'}',
          size: const Size(1360, 820),
          dark: dark,
          scale: 1.0,
        );
        setScreen(tester, c.size, c.scale);
        onWindows = true;
        addTearDown(() => onWindows = false);
        await _team();
        final shot = await pump(tester, c);

        expect(find.byKey(const ValueKey('lock-desktop')), findsOneWidget);
        // The shop picture beside it, drawn before the screenshot.
        final banner = find.byKey(const ValueKey('lock-banner'));
        expect(banner, findsOneWidget);
        await tester.runAsync(() => precacheImage(
            const ResizeImage(
                AssetImage('assets/images/login banner image.png'),
                width: 900),
            tester.element(banner)));
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsWidgets);
        expect(find.text("Who's working?"), findsOneWidget);
        expect(find.text('Use the arrow keys and Enter to choose.'),
            findsOneWidget);
        expectNoOverflow(tester, 'people on a computer');
        await screenshot(tester, shot, 'lock_people_${c.name}');

        Future<void> key(LogicalKeyboardKey k) async {
          await tester.sendKeyEvent(k);
          await tester.pumpAndSettle();
        }

        Future<void> typePin(String digits) async {
          for (final d in digits.split('')) {
            await tester.sendKeyEvent(LogicalKeyboardKey(
                LogicalKeyboardKey.digit0.keyId + int.parse(d)));
            await tester.pump();
          }
          await tester.pumpAndSettle();
        }

        // The first person has focus; Enter opens them, Esc goes back.
        await key(LogicalKeyboardKey.enter);
        expect(find.text('Enter your PIN'), findsOneWidget);
        expect(find.text('Asha'), findsOneWidget);
        await key(LogicalKeyboardKey.escape);
        expect(find.text("Who's working?"), findsOneWidget);

        // Arrows to the third person (Neema, the cashier).
        await key(LogicalKeyboardKey.arrowRight);
        await key(LogicalKeyboardKey.arrowRight);
        await key(LogicalKeyboardKey.enter);
        expect(find.text('Neema'), findsOneWidget);
        expect(find.text('Type your PIN on the keyboard. Esc goes back.'),
            findsOneWidget);

        // Typed digits, Backspace, the number pad, a wrong PIN.
        await typePin('99');
        await key(LogicalKeyboardKey.backspace);
        await key(LogicalKeyboardKey.backspace);
        await typePin('9999');
        expect(find.text('Wrong PIN. 4 tries left'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 500));
        expectNoOverflow(tester, 'pin on a computer');
        await screenshot(tester, shot, 'lock_pin_${c.name}');
        await typePin('12');
        await key(LogicalKeyboardKey.numpad3);
        await key(LogicalKeyboardKey.numpad4);
        expect(find.text('Home stub'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('too many wrong PINs, then a wait', (tester) async {
      final c = layoutCases[1];
      setScreen(tester, c.size, c.scale);
      final (_, _, cashier) = await _team();
      var t = DateTime(2026, 12, 14, 9);
      session.now = () => t;
      await pump(tester, c);
      await tap(tester, find.text(cashier.name));
      for (var i = 0; i < 5; i++) {
        await pin(tester, '0000');
      }
      expect(
          find.text('Too many wrong tries. Try again in 30 s'), findsOneWidget);
      await pin(tester, '1234');
      expect(find.text('Home stub'), findsNothing, reason: 'keys are off');

      t = t.add(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Too many'), findsNothing);
      await pin(tester, '1234');
      expect(find.text('Home stub'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('owner resets a forgotten PIN with the account password',
        (tester) async {
      final c = layoutCases[1];
      setScreen(tester, c.size, c.scale);
      final server = FakeSyncServer()
        ..accounts['asha@example.com'] = {
          'tenant': 't1',
          'name': 'Asha',
          'business': 'Duka',
          'password': 'secret12',
        };
      SyncService.client = server.client;
      SyncService.autoSync = false;
      await tester.runAsync(() async {
        // In memory: file-backed boxes stall inside fake time.
        await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
        await HiveDatabase.settingsBox.putAll({
          'sync_server_url': 'http://pos.test',
          'sync_auth_token': 'token-t1',
          'sync_user_email': 'asha@example.com',
        });
      });
      final (owner, _, _) = await _team();
      await pump(tester, c);

      await tap(tester, find.text('Asha'));
      await tap(tester, find.text('Forgot PIN?'));
      await tester.enterText(
          find.byKey(const ValueKey('reset-password')), 'wrong');
      await tester.pump();
      await tap(tester, find.widgetWithText(AppButton, 'Continue'));
      expect(find.text('Wrong email or password.'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('reset-password')), 'secret12');
      await tester.pump();
      await tap(tester, find.widgetWithText(AppButton, 'Continue'));

      expect(find.text('Choose a new PIN'), findsOneWidget);
      await type(tester, 'staff-pin', '8642');
      await type(tester, 'staff-repeat', '8642');
      await tap(tester, find.widgetWithText(AppButton, 'Save changes'));
      expect(find.text('Home stub'), findsOneWidget);
      expect(session.store.byId(owner.id)!.checkPin('8642'), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(Hive.close);
    });

    testWidgets('a Google-only owner resets the PIN with Google',
        (tester) async {
      final c = layoutCases[1];
      setScreen(tester, c.size, c.scale);
      final server = FakeSyncServer()
        ..accounts['asha@gmail.com'] = {
          'tenant': 't1',
          'name': 'Asha',
          'business': 'Duka',
          'password': '',
        };
      SyncService.client = server.client;
      SyncService.autoSync = false;
      var account = 'google|g2|baraka@gmail.com|Baraka';
      GoogleAuth.getIdToken = () async => account;
      addTearDown(GoogleAuth.reset);
      await tester.runAsync(() async {
        await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
        await HiveDatabase.settingsBox.putAll({
          'sync_server_url': 'http://pos.test',
          'sync_auth_token': 'token-t1',
          'sync_user_email': 'asha@gmail.com',
          'sync_uses_google': true,
          'sync_has_password': false,
        });
      });
      final (owner, _, _) = await _team();
      await pump(tester, c);

      await tap(tester, find.text('Asha'));
      await tap(tester, find.text('Forgot PIN?'));
      expect(find.byKey(const ValueKey('reset-password')), findsNothing,
          reason: 'no password on this account');
      await tap(tester, find.text('Confirm with Google'));
      expect(find.text("That Google account isn't the owner of this shop."),
          findsOneWidget);

      account = 'google|g1|asha@gmail.com|Asha';
      await tap(tester, find.text('Confirm with Google'));
      expect(find.text('Choose a new PIN'), findsOneWidget);
      await type(tester, 'staff-pin', '8642');
      await type(tester, 'staff-repeat', '8642');
      await tap(tester, find.widgetWithText(AppButton, 'Save changes'));
      expect(find.text('Home stub'), findsOneWidget);
      expect(session.store.byId(owner.id)!.checkPin('8642'), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(Hive.close);
    });

    testWidgets('the owner shows the Google photo on the lock screen',
        (tester) async {
      final c = layoutCases[2];
      setScreen(tester, c.size, c.scale);
      await tester.runAsync(() async {
        await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
        await HiveDatabase.settingsBox.put(
            SyncService.photoKey,
            base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUl'
                'EQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='));
      });
      await _team();
      await pump(tester, c);

      expect(find.byType(StaffAvatar), findsNWidgets(3));
      expect(find.byType(Image), findsOneWidget, reason: 'only the owner');
      expect(find.text('B'), findsOneWidget);
      expect(find.text('N'), findsOneWidget);
      expectNoOverflow(tester, 'photo');

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(Hive.close);
    });
  });
}
