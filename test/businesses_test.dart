import 'dart:convert';
import 'dart:io';

import 'package:billing_app/core/data/businesses.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/service_locator.dart' as di;
import 'package:billing_app/core/services/google_auth.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/sync/photo_sync.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/features/backup/backup_service.dart';
import 'package:billing_app/features/backup/drive_backup.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/businesses/business_scope.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/reminders/reminder_service.dart';
import 'package:billing_app/features/reminders/reminders.dart';
import 'package:billing_app/features/safety/phone_wipe.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/features/subscription/access_gate.dart';
import 'package:billing_app/features/subscription/subscription.dart';
import 'package:billing_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/sync_harness.dart';
import 'support/ui_harness.dart';

const _url = 'http://shop.test';
const _email = 'asha@example.com';

Product _product(String id, String name, {double stock = 10}) =>
    Product(id: id, name: name, barcode: id, price: 1000, stock: stock);

void main() {
  late FakeSyncServer server;
  final phones = <TestPhone>[];
  final products = ProductRepositoryImpl();

  Future<TestPhone> newPhone(String name) async {
    final p = await TestPhone.create(name);
    phones.add(p);
    await p.open();
    return p;
  }

  setUpAll(loadAppFonts);

  setUp(() {
    SyncService.autoSync = false;
    server = FakeSyncServer()
      ..subscription = FakeSyncServer.subscriptionJson(now: DateTime.now());
    SyncService.client = server.client;
  });

  tearDown(() async {
    Businesses.hideApp = null;
    Businesses.showApp = null;
    StaffSession.instance.reset();
    for (final p in phones) {
      await p.destroy();
    }
    phones.clear();
  });

  Future<SyncResult> register({String shop = 'Duka la Asha'}) =>
      SyncService.register(
          serverUrl: _url,
          businessName: shop,
          name: 'Asha',
          email: _email,
          password: 'secret12');

  Future<SyncResult> addSalon({Future<void> Function()? prepare}) =>
      SyncService.addBusiness(
          name: 'Asha Salon', phone: '0754', prepare: prepare);

  List<String> names() =>
      [for (final p in HiveDatabase.productBox.values) p.name]..sort();

  Future<void> switchTo(String name) async {
    final b = Businesses.others.firstWhere((b) => b.name == name);
    expect(await Businesses.open(b.key, name: b.name), isTrue);
  }

  group('on one phone', () {
    test('a new business is empty, signed in and separate', () async {
      await newPhone('one');
      await register();
      await HiveDatabase.settingsBox.putAll({
        'dark_mode': true,
        L10n.settingsKey: 'sw',
        'printer_mac': 'AA:1',
        'tips_left': ['cart'],
      });
      await products.addProduct(_product('p1', 'Sukari'));
      expect(SyncService.pendingCount, greaterThan(0));

      final r = await addSalon(prepare: () async {
        await ShopRepositoryImpl().updateShop(
            const Shop(name: 'Asha Salon', businessType: 'Salon'));
      });
      expect(r.success, isTrue, reason: r.message);
      expect(r.moved, isTrue);

      // Sent before leaving.
      expect(server.row(_email, 'products', 'p1'), isNotNull);
      expect(names(), isEmpty);
      expect(SyncService.businessName, 'Asha Salon');
      expect(SyncService.isConnected, isTrue);
      expect(SubscriptionStore.current.value, isNotNull);
      expect(Onboarding.needed, isFalse);
      expect(server.rowsOf('t2')['shop:main']!['data']['business_type'],
          'Salon');
      expect(server.rowsOf('t2').containsKey('products:p1'), isFalse);

      // The phone's own settings came along; the shop's didn't.
      final settings = HiveDatabase.settingsBox;
      expect(settings.get('dark_mode'), isTrue);
      expect(settings.get(L10n.settingsKey), 'sw');
      expect(settings.get('printer_mac'), 'AA:1');
      expect(settings.get('tips_left'), isNull);
      expect(SyncService.serverUrl, _url);

      expect([for (final b in Businesses.all) b.name],
          ['Asha Salon', 'Duka la Asha']);
      expect(Businesses.others.single.signedIn, isTrue);
      expect(Businesses.others.single.waiting, 0);
    });

    test('switching works offline and nothing crosses over', () async {
      final phone = await newPhone('two');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      await addSalon();
      await products.addProduct(_product('p1', 'Shampoo'));
      await SyncService.performSync();

      server.offline = true;
      await products.addProduct(_product('p2', 'Rangi'));
      final waiting = SyncService.unsentChanges;
      expect(waiting, greaterThan(0));
      await switchTo('Duka la Asha');
      expect(names(), ['Sukari']);
      expect(SyncService.pendingCount, 0);
      expect(Businesses.others.single.waiting, waiting);
      await products.addProduct(_product('p3', 'Chumvi'));

      // Closing and starting the app opens the same one.
      await phone.open();
      expect(names(), ['Chumvi', 'Sukari']);
      await switchTo('Asha Salon');
      expect(names(), ['Rangi', 'Shampoo']);
      expect(SyncService.unsentChanges, waiting);

      server.offline = false;
      await SyncService.performSync();
      expect(server.rowsOf('t2').keys.where((k) => k.startsWith('products')),
          unorderedEquals(['products:p1', 'products:p2']));
      expect(server.rowsOf('t1').containsKey('products:p3'), isFalse);
      await switchTo('Duka la Asha');
      await SyncService.performSync();
      expect(server.rowsOf('t1').containsKey('products:p3'), isTrue);
      expect(server.rowsOf('t1').containsKey('products:p2'), isFalse);
    });

    test('photos and restore points are kept per business', () async {
      final phone = await newPhone('photos');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      final first = await PhotoSync.directory();
      BackupService.documents = HiveDatabase.businessDirectory;
      BackupService.heavy = <R>(task) async => await task();
      await BackupService.saveRestorePoint();
      expect((await BackupService.restorePoints()).length, 1);

      await addSalon();
      final second = await PhotoSync.directory();
      expect(second.path, isNot(first.path));
      expect(second.path, startsWith('${phone.dir.path}/businesses/'));
      expect(await BackupService.restorePoints(), isEmpty);
    });

    test('whoever was at the till signs in again', () async {
      await newPhone('pins');
      await register();
      await StaffSession.instance.store.save(StaffMember.create(
          name: 'Asha', role: StaffRole.owner, pin: '1234'));
      final owner = StaffSession.instance.members.single;
      StaffSession.instance.signInAs(owner);
      await addSalon();
      expect(StaffSession.instance.enabled, isFalse,
          reason: 'staff are not shared');
      await switchTo('Duka la Asha');
      expect(StaffSession.instance.locked, isTrue);
    });

    test('a late answer is not saved in another business', () async {
      await newPhone('late');
      await register();
      await addSalon();
      final salon = SyncService.token;
      await switchTo('Duka la Asha');
      // The answer arrives after the switch, saying "signed out".
      var asked = false;
      SyncService.client = MockClient((request) async {
        if (request.url.path == '/api/devices' && !asked) {
          asked = true;
          await switchTo('Asha Salon');
          return http.Response('{}', 401);
        }
        return http.Response('{}', 500);
      });
      await SyncService.phones();
      expect(asked, isTrue);
      expect(SyncService.token, salon);
    });

    test('what cannot be sent in time does not hold up the switch', () async {
      await newPhone('stop');
      await register();
      await addSalon();
      await products.addProduct(_product('p1', 'Shampoo'));
      var pulls = 0;
      final real = server.client;
      SyncService.client = MockClient((request) async {
        if (request.url.path == '/api/sync/pull') pulls++;
        return http.Response.fromStream(await real.send(http.Request(
            request.method, request.url)
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes));
      });
      final running = SyncService.performSync();
      await SyncService.stop();
      final result = await running;
      expect(result.success, isFalse);
      expect(pulls, 0);
      expect(names(), ['Shampoo']);
    });

    test('a place that cannot be opened leaves the old one open', () async {
      final phone = await newPhone('broken');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      // A file where the folder should be.
      Directory('${phone.dir.path}/businesses').createSync();
      File('${phone.dir.path}/businesses/bad').writeAsStringSync('x');
      String? said;
      Businesses.showApp =
          ({required bool ok, String? message}) => said = '$ok $message';
      expect(await Businesses.open('bad', name: 'Bad'), isFalse);
      expect(said, 'false That business could not be opened. Try again.');
      expect(names(), ['Sukari']);
      expect(Businesses.currentKey, Businesses.mainKey);
    });
  });

  group('signing in', () {
    test('a second phone is asked which business it is for', () async {
      await newPhone('a');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      await addSalon();
      await products.addProduct(_product('p1', 'Shampoo'));
      await SyncService.performSync();

      await newPhone('b');
      final ask = await SyncService.connect(
          serverUrl: _url, email: _email, password: 'secret12');
      expect(ask.success, isFalse);
      expect([for (final b in ask.choices) b.name],
          ['Duka la Asha', 'Asha Salon']);
      expect(SyncService.isConnected, isFalse);
      final r = await SyncService.connect(
          serverUrl: _url,
          email: _email,
          password: 'secret12',
          businessId: ask.choices.last.id);
      expect(r.success, isTrue, reason: r.message);
      expect(r.moved, isFalse, reason: 'a fresh phone uses the first place');
      expect(names(), ['Shampoo']);

      // The other one is downloaded next to it.
      final opened = await SyncService.openBusiness('t1');
      expect(opened.success, isTrue, reason: opened.message);
      expect(names(), ['Sukari']);
      expect(Businesses.all.length, 2);
      // Opening it again doesn't make a third place.
      await switchTo('Asha Salon');
      await SyncService.openBusiness('t1');
      expect(Businesses.all.length, 2);
    });

    test('signing back in returns to the same business without asking',
        () async {
      await newPhone('back');
      await register();
      await addSalon();
      await products.addProduct(_product('p1', 'Shampoo'));
      await SyncService.performSync();
      await SyncService.disconnect();
      expect(SyncService.shopId, 't2', reason: 'whose data this is');
      final r = await SyncService.connect(
          serverUrl: _url, email: _email, password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      expect(SyncService.businessName, 'Asha Salon');
      expect(Businesses.all.length, 2);
    });

    test("choosing another shop doesn't mix it into this one", () async {
      await newPhone('mix');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      await SyncService.performSync();
      server.accounts['juma@example.com'] = {
        'tenant': 't9',
        'name': 'Juma',
        'business': 'Juma Hardware',
        'password': 'secret12',
      };
      await SyncService.disconnect();
      final r = await SyncService.connect(
          serverUrl: _url, email: 'juma@example.com', password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      expect(names(), isEmpty);
      expect(server.rowsOf('t9').containsKey('products:p1'), isFalse);
      await switchTo('Duka la Asha');
      expect(names(), ['Sukari']);
      expect(SyncService.isConnected, isFalse);
    });

    test('a new account after the old one was erased keeps the data',
        () async {
      await newPhone('again');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      await SyncService.disconnect();
      server.accounts.clear();
      server.accounts['x@example.com'] = {
        'tenant': 't1',
        'name': 'x',
        'business': 'x',
        'password': 'x',
      };
      final r = await register(shop: 'Duka Jipya');
      expect(r.success, isTrue, reason: r.message);
      expect(Businesses.all.length, 1);
      expect(server.rowsOf('t2').containsKey('products:p1'), isTrue);
    });

    test('unsent changes survive signing in from another business', () async {
      await newPhone('kept');
      await register();
      await addSalon();
      server.offline = true;
      await products.addProduct(_product('p1', 'Shampoo'));
      await switchTo('Duka la Asha');
      server.offline = false;
      final r = await SyncService.openBusiness('t2');
      expect(r.success, isTrue, reason: r.message);
      expect(server.rowsOf('t2').containsKey('products:p1'), isTrue);
      // Its old sign-in was ended: one phone, one line in the list.
      await pumpEventQueue();
      final phones = await SyncService.phones();
      expect(phones.phones.length, 1);
    });
  });

  group('deleting', () {
    test('erasing one business leaves the other one open', () async {
      final phone = await newPhone('wipe');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      await addSalon();
      await products.addProduct(_product('p1', 'Shampoo'));
      await SyncService.performSync();
      final folder = await HiveDatabase.businessDirectory();
      await HiveDatabase.settingsBox.put('printer_mac', 'AA:1');

      final closed = await SyncService.closeAccount(password: 'secret12');
      expect(closed.success, isTrue, reason: closed.message);
      await wipePhone();
      final next = Businesses.others.single;
      await Businesses.open(next.key, name: next.name, forget: true);

      expect(names(), ['Sukari']);
      expect(SyncService.isConnected, isTrue);
      expect(Businesses.all.length, 1);
      expect(folder.existsSync(), isFalse);
      expect(HiveDatabase.settingsBox.get('printer_mac'), 'AA:1');
      expect((await SyncService.performSync()).success, isTrue);
      expect(phone.dir.existsSync(), isTrue);
    });

    test('erasing the first one frees its place', () async {
      await newPhone('wipe_first');
      await register();
      await products.addProduct(_product('p1', 'Sukari'));
      await addSalon();
      await switchTo('Duka la Asha');
      await SyncService.closeAccount(password: 'secret12');
      await wipePhone();
      await Businesses.open(Businesses.others.single.key,
          name: 'Asha Salon', forget: true);
      expect([for (final b in Businesses.all) b.name], ['Asha Salon']);
      expect(Businesses.newKey(), Businesses.mainKey);

      // The deleted one can still be brought back within the 30 days.
      final (:result, :list) = await SyncService.businesses();
      expect(result.success, isTrue);
      expect(list.first.deleteAfter, isNotNull);
      final r = await SyncService.openBusiness('t1');
      expect(r.deletionCancelled, isTrue);
      expect(names(), ['Sukari'], reason: 'downloaded again');
      expect(Businesses.currentKey, Businesses.mainKey);
    });
  });

  test('Drive backups of other businesses are not tidied away', () async {
    await newPhone('drive');
    await register();
    await ShopRepositoryImpl().updateShop(const Shop(name: 'Duka la Asha'));
    await addSalon(
        prepare: () =>
            ShopRepositoryImpl().updateShop(const Shop(name: 'Asha Salon')));
    final files = <Map<String, Object?>>[
      for (var i = 0; i < 7; i++)
        {
          'id': 'duka$i',
          'name': 'Trezora-Duka-la-Asha-2026-12-0${i + 1}-0900.trezora',
          if (i > 3) 'appProperties': {'shop': 't1'},
        },
      for (var i = 0; i < 4; i++)
        {
          'id': 'salon-old$i',
          'name': 'Smart-POS-Asha-Salon-2026-11-0${i + 1}-0900.smartpos',
        },
      for (var i = 0; i < 3; i++)
        {
          'id': 'salon$i',
          'name': 'Trezora-Jina-Jipya-2026-12-0${i + 1}-0900.trezora',
          'appProperties': {'shop': 't2'},
        },
    ];
    final deleted = <String>[];
    Map? sent;
    DriveBackup.accessToken = ({required bool prompt}) async => 'token';
    DriveBackup.client = MockClient((request) async {
      http.Response json(Object body) => http.Response(jsonEncode(body), 200,
          headers: {'location': 'https://www.googleapis.com/put-here'});
      if (request.method == 'DELETE') {
        deleted.add(request.url.pathSegments.last);
        return http.Response('', 204);
      }
      if (request.method == 'POST') sent = jsonDecode(request.body) as Map;
      if (request.url.path.endsWith('/files') && request.method == 'GET') {
        return json({'files': files});
      }
      return json({});
    });
    addTearDown(DriveBackup.reset);
    await DriveBackup.upload(
        Uint8List.fromList([1]), BackupService.fileName());
    expect(sent!['appProperties'], {'shop': 't2'});
    // Seven are this shop's (4 old by name, 3 marked); five are kept.
    expect(deleted, ['salon1', 'salon2']);
  });

  group('screens', () {
    late GlobalKey shot;
    late TestPhone phone;

    Finder key(String k) => find.byKey(ValueKey(k));

    /// Files are written outside the test's clock, so wait in both.
    Future<void> settle(WidgetTester tester, {int rounds = 30}) async {
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> waitFor(WidgetTester tester, Finder f) async {
      for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        await settle(tester, rounds: 5);
      }
      expect(f, findsWidgets);
    }

    /// Waits for [f], scrolling to it when it's off a small screen.
    Future<void> see(WidgetTester tester, Finder f) async {
      await settle(tester, rounds: 5);
      for (var i = 0; i < 16 && f.evaluate().isEmpty; i++) {
        final lists = find
            .byWidgetPredicate((w) =>
                w is Scrollable && w.axisDirection == AxisDirection.down)
            .hitTestable();
        if (lists.evaluate().isNotEmpty) {
          await tester.drag(
              lists.last, Offset(0, i == 8 ? 3000 : -200));
        }
        await settle(tester, rounds: 5);
      }
      await waitFor(tester, f);
      await tester.ensureVisible(f.first);
      await settle(tester, rounds: 5);
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await see(tester, f);
      await tester.tap(f.first);
      await settle(tester, rounds: 12);
    }

    Future<void> start(WidgetTester tester, {String at = '/manage'}) async {
      AccessGate.requireAccount = true;
      addTearDown(() => AccessGate.requireAccount = false);
      ReminderService.notifier = _Quiet();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('groons.web.app/print'), (_) async => false);
      await di.sl.reset();
      await di.init();
      shot = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: shot,
        child: BusinessScope(
          location: at,
          makeRouter: (location) => buildAppRouter(
              initialLocation: location,
              navigatorKey: GlobalKey<NavigatorState>()),
          builder: (context, router) => MyApp(router: router),
        ),
      ));
      await settle(tester);
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester, rounds: 5);
      await tester.pump(const Duration(seconds: 10));
      // Writes may still wait on the test's clock: keep it going meanwhile.
      var done = false;
      phone.destroy().whenComplete(() => done = true);
      for (var i = 0; i < 100 && !done; i++) {
        await settle(tester, rounds: 1);
      }
      expect(done, isTrue, reason: 'files closed');
      phones.clear();
    }

    for (final c in layoutCases) {
      testWidgets('add a business and switch back: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        await tester.runAsync(() async {
          phone = await newPhone('ui_${c.name}');
          await register();
          await ShopRepositoryImpl().updateShop(
              const Shop(name: 'Duka la Asha', phoneNumber: '0712 345 678'));
          await HiveDatabase.settingsBox.putAll(
              {'dark_mode': c.dark, Onboarding.doneKey: true});
          await products.addProduct(_product('p1', 'Sukari 1kg'));
        });
        await start(tester);
        await waitFor(tester, key('manage-shop-pill'));
        // Dark icons on the light theme, also after Scan drew its own.
        expect(SystemChrome.latestStyle?.statusBarIconBrightness,
            c.dark ? Brightness.light : Brightness.dark);
        expectNoOverflow(tester, 'manage');
        await screenshot(tester, shot, 'biz_manage_${c.name}');

        await tap(tester, key('manage-businesses'));
        await waitFor(tester, find.text('Open now'));
        expectNoOverflow(tester, 'list of one');
        await tap(tester, key('add-business'));
        await waitFor(tester, key('business-name'));
        expect(find.text('0712 345 678'), findsOneWidget,
            reason: 'the same phone number to start with');

        // The same name would be impossible to tell apart.
        await tester.enterText(key('business-name'), 'duka la asha');
        await settle(tester, rounds: 5);
        await tap(tester, key('create-business'));
        await waitFor(
            tester, find.textContaining('already have a business with this'));
        expectNoOverflow(tester, 'error');
        await tester.enterText(key('business-name'), 'Asha Salon');
        await tap(tester, key('business-type'));
        await tester.enterText(
            find.descendant(
                of: find.byType(BottomSheet), matching: find.byType(TextField)),
            'salon');
        await settle(tester, rounds: 5);
        await tap(
            tester,
            find.descendant(
                of: find.byType(BottomSheet), matching: find.text('Salon')));
        expectNoOverflow(tester, 'form');
        await screenshot(tester, shot, 'biz_new_${c.name}');

        await tap(tester, key('create-business'));
        await waitFor(tester, find.text('Business added'));
        expectNoOverflow(tester, 'opened');
        await screenshot(tester, shot, 'biz_home_${c.name}');
        expect(SyncService.businessName, 'Asha Salon');
        expect(names(), isEmpty);
        expect(find.text('Sukari 1kg'), findsNothing);
        expect(
            server.rowsOf('t2')['settings:product_categories']!['data']
                ['values'],
            contains('Hair products'));
        expect(HiveDatabase.settingsBox.get('dark_mode'), c.dark);

        // A third one the phone doesn't have, and one being deleted.
        server.added['t3'] = {'email': _email, 'name': 'Asha Pharmacy'};
        server.added['t4'] = {'email': _email, 'name': 'Old kiosk'};
        server.closing.add('t4');
        await tap(tester, find.text('Manage').last);
        await tap(tester, key('manage-shop-pill'));
        await waitFor(tester, find.text('Open now'));
        await settle(tester);
        await screenshot(tester, shot, 'biz_list_${c.name}');
        await see(tester, find.text('Asha Pharmacy'));
        expect(find.text('Not on this phone'), findsWidgets);
        expectNoOverflow(tester, 'list');
        await screenshot(tester, shot, 'biz_list_end_${c.name}');

        await tap(tester, key('business-Duka la Asha'));
        await waitFor(tester, find.text('is open now'));
        expect(names(), ['Sukari 1kg']);
        expectNoOverflow(tester, 'back');
        await finish(tester);
      });
    }

    testWidgets('the opening screen, a cart in the way and a signed-out shop',
        (tester) async {
      setScreen(tester, layoutCases[1].size, 1);
      await tester.runAsync(() async {
        phone = await newPhone('ui_more');
        await register();
        await ShopRepositoryImpl()
            .updateShop(const Shop(name: 'Duka la Asha'));
        await HiveDatabase.settingsBox.put(Onboarding.doneKey, true);
        await addSalon(
            prepare: () => ShopRepositoryImpl()
                .updateShop(const Shop(name: 'Asha Salon')));
      });
      await start(tester, at: '/businesses');
      tester
          .element(find.byType(Scaffold).first)
          .read<BillingBloc>()
          .add(AddProductToCartEvent(_product('p9', 'Wanja')));
      await settle(tester, rounds: 5);
      await tap(tester, key('business-Duka la Asha'));
      await waitFor(tester, find.text('Leave the sale you started?'));
      expectNoOverflow(tester, 'cart');
      await screenshot(tester, shot, 'biz_cart');
      await tester.tap(find.text('Switch anyway'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      for (var i = 0;
          i < 20 && find.byType(OpeningBusiness).evaluate().isEmpty;
          i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.byType(OpeningBusiness), findsOneWidget);
      await waitFor(tester, find.text('is open now'));
      expect(
          tester
              .element(find.byType(Scaffold).first)
              .read<BillingBloc>()
              .state
              .cartItems,
          isEmpty);

      // Signed out here: the other business is one tap away.
      SyncService.disconnect();
      await settle(tester, rounds: 10);
      StaffSession.instance.refresh();
      await waitFor(tester, key('switch-business'));
      await tap(tester, key('switch-business'));
      await tap(
          tester,
          find.descendant(
              of: find.byType(BottomSheet), matching: find.text('Asha Salon')));
      await waitFor(tester, find.text('is open now'));
      expect(SyncService.businessName, 'Asha Salon');
      await finish(tester);
    });

    testWidgets('signing in with Google asks which business', (tester) async {
      setScreen(tester, layoutCases[1].size, 1);
      GoogleAuth.getIdToken = () async => 'google|g1|$_email|Asha';
      addTearDown(GoogleAuth.reset);
      server.accounts[_email] = {
        'tenant': 't1',
        'name': 'Asha',
        'business': 'Duka la Asha',
        'password': '',
      };
      server.added['t2'] = {'email': _email, 'name': 'Asha Salon'};
      await tester.runAsync(() async {
        phone = await newPhone('ui_google');
        await HiveDatabase.settingsBox.put(Onboarding.doneKey, true);
      });
      await start(tester, at: '/home');
      await tap(tester, find.text('Continue with Google'));
      await waitFor(tester, find.text('Which business is this phone for?'));
      expectNoOverflow(tester, 'choose');
      await screenshot(tester, shot, 'biz_choose');
      await tap(tester, find.text('Asha Salon'));
      for (var i = 0; i < 20 && !SyncService.isConnected; i++) {
        await settle(tester, rounds: 5);
      }
      expect(SyncService.businessName, 'Asha Salon');
      await finish(tester);
    });

    testWidgets('opening screen looks', (tester) async {
      setScreen(tester, layoutCases[1].size, 1);
      final look = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: look,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          home: const OpeningBusiness(name: 'Asha Salon'),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await screenshot(tester, look, 'biz_opening');
    });
  });
}

class _Quiet implements ReminderNotifier {
  @override
  Future<bool> allowed() async => true;
  @override
  Future<bool> ask() async => true;
  @override
  Future<void> plan(List<ReminderNote> notes) async {}
  @override
  Future<void> showNow(ReminderNote note) async {}
  @override
  Future<bool> start(VoidCallback onTap) async => false;
}
