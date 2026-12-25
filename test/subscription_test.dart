import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/services/google_auth.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/subscription/access_gate.dart';
import 'package:billing_app/features/subscription/connect_page.dart';
import 'package:billing_app/features/subscription/subscription.dart';
import 'package:billing_app/features/subscription/subscription_banner.dart';
import 'package:billing_app/features/subscription/subscription_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/sync_harness.dart';
import 'support/ui_harness.dart';

final _now = DateTime(2026, 12, 18, 10);

Map<String, dynamic> _json({
  int days = 30,
  bool paid = false,
  bool suspended = false,
  DateTime? now,
}) =>
    FakeSyncServer.subscriptionJson(
        now: now ?? _now, days: days, paid: paid, suspended: suspended);

Subscription _sub({int days = 30, bool paid = false, bool suspended = false}) =>
    Subscription.fromJson(_json(days: days, paid: paid, suspended: suspended))!;

class _Shops implements ShopRepository {
  Shop shop;

  _Shops(this.shop);

  @override
  Future<Either<Failure, Shop>> getShop() async => Right(shop);

  @override
  Future<Either<Failure, void>> updateShop(Shop shop) async {
    this.shop = shop;
    return const Right(null);
  }
}

/// Every box signing in and syncing touch, in memory.
Future<void> _openBoxes() async {
  Hive.registerAdapter(ProductModelAdapter(), override: true);
  Hive.registerAdapter(ShopModelAdapter(), override: true);
  Hive.registerAdapter(SaleItemModelAdapter(), override: true);
  Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
  Hive.registerAdapter(ExpenseModelAdapter(), override: true);
  final empty = Uint8List(0);
  await Hive.openBox<ProductModel>(HiveDatabase.productBoxName, bytes: empty);
  await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName, bytes: empty);
  await Hive.openBox<SaleTransactionModel>(HiveDatabase.salesBoxName,
      bytes: empty);
  await Hive.openBox<ExpenseModel>(HiveDatabase.expensesBoxName, bytes: empty);
  for (final name in [
    HiveDatabase.settingsBoxName,
    HiveDatabase.syncQueueBoxName,
    HiveDatabase.dayBookBoxName,
    HiveDatabase.customersBoxName,
    HiveDatabase.inventoryBoxName,
    HiveDatabase.staffBoxName,
    HiveDatabase.invoicesBoxName,
    HiveDatabase.safetyBoxName,
  ]) {
    await Hive.openBox(name, bytes: empty);
  }
}

void main() {
  group('status rules (same as the server)', () {
    test('trial, expiring, active, grace, expired, suspended', () {
      final trial = _sub(days: 30);
      expect(trial.statusAt(_now), SubStatus.trial);
      expect(trial.daysLeftAt(_now), 30);
      expect(trial.needsAttentionAt(_now), isFalse);
      // The last week of the trial: a reminder, still a trial.
      expect(
          trial.statusAt(_now.add(const Duration(days: 24))), SubStatus.trial);
      expect(
          trial.needsAttentionAt(_now.add(const Duration(days: 24))), isTrue);
      // A day after the end: grace, can still sell.
      final after = _now.add(const Duration(days: 31));
      expect(trial.statusAt(after), SubStatus.grace);
      expect(trial.statusAt(after).canSell, isTrue);
      expect(trial.graceDaysLeftAt(after), 2);
      expect(trial.daysLeftAt(after), -1);
      // Past the 3 grace days: no new sales.
      final later = _now.add(const Duration(days: 33, seconds: 1));
      expect(trial.statusAt(later), SubStatus.expired);
      expect(trial.statusAt(later).canSell, isFalse);

      final paid = _sub(days: 60, paid: true);
      expect(paid.statusAt(_now), SubStatus.active);
      expect(paid.needsAttentionAt(_now), isFalse);
      expect(paid.statusAt(_now.add(const Duration(days: 54))),
          SubStatus.expiring);
      expect(paid.payments.single.reference, 'QK12AB34');
      expect(paid.priceForYear, 200000);

      final stopped = _sub(suspended: true);
      expect(stopped.statusAt(_now), SubStatus.suspended);
      expect(stopped.statusAt(_now).canSell, isFalse);
      expect(stopped.suspendedReason, 'Payment reversed');
    });

    test('reads the server answer and rejects junk', () {
      final s = _sub();
      expect(s.shopCode, 'SP-0042');
      expect(s.payTo.single.number, '5123456');
      expect(s.whatsapp, '255712000000');
      expect(s.priceMonth, 20000);
      expect(Subscription.fromJson(null), isNull);
      expect(Subscription.fromJson({'shop_code': 'SP-1'}), isNull);
      final noYear = _json()..['price'] = {'currency': 'TZS', 'month': 15000};
      expect(Subscription.fromJson(noYear)!.priceForYear, 180000);
    });
  });

  group('stored on the phone', () {
    setUp(() async {
      await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    });
    tearDown(() async {
      SubscriptionStore.clock = DateTime.now;
      await SubscriptionStore.clear();
      await Hive.close();
    });

    test('saves, loads, and selling is allowed before the first answer',
        () async {
      expect(SubscriptionStore.current.value, isNull);
      expect(SubscriptionStore.canSell, isTrue);

      SubscriptionStore.clock = () => _now;
      await SubscriptionStore.save(_json(days: 5));
      SubscriptionStore.current.value = null;
      SubscriptionStore.load();
      expect(SubscriptionStore.current.value!.shopCode, 'SP-0042');
      expect(SubscriptionStore.status, SubStatus.trial);
      expect(SubscriptionStore.checkedAt, _now);

      SubscriptionStore.clock = () => _now.add(const Duration(days: 20));
      expect(SubscriptionStore.status, SubStatus.expired);
      expect(SubscriptionStore.canSell, isFalse);
    });

    test("winding the phone's clock back doesn't add days", () async {
      // The server last said it was 40 days after the trial started.
      SubscriptionStore.clock = () => _now.add(const Duration(days: 40));
      await SubscriptionStore.save(_json(days: 30, now: _now)
        ..['server_time'] =
            _now.add(const Duration(days: 40)).toUtc().toIso8601String());
      expect(SubscriptionStore.status, SubStatus.expired);

      SubscriptionStore.clock = () => _now;
      expect(SubscriptionStore.clockWoundBack, isTrue);
      expect(SubscriptionStore.status, SubStatus.expired,
          reason: 'now is never before the last server time');
      expect(SubscriptionStore.canSell, isFalse);
    });
  });

  group('where people may go', () {
    late FakeSyncServer server;

    setUp(() async {
      await _openBoxes();
      server = FakeSyncServer()..subscription = _json(now: DateTime.now());
      SyncService.client = server.client;
      SyncService.autoSync = false;
      AccessGate.requireAccount = true;
      await Onboarding.markDone();
    });

    tearDown(() async {
      AccessGate.requireAccount = false;
      await SyncService.disconnect();
      await Hive.close();
    });

    test('no account: everything but set-up and sign-in goes to /connect',
        () async {
      expect(AccessGate.redirect(Uri.parse('/home')), '/connect');
      expect(AccessGate.redirect(Uri.parse('/sales/receipt/x')), '/connect');
      for (final open in ['/splash', '/welcome', '/account', '/connect']) {
        expect(AccessGate.redirect(Uri.parse(open)), isNull, reason: open);
      }
      // A brand-new install does set-up first.
      await HiveDatabase.settingsBox.delete(Onboarding.doneKey);
      expect(AccessGate.redirect(Uri.parse('/home')), isNull);
    });

    test('in a browser any page may be opened first', () async {
      onWeb = true;
      addTearDown(() => onWeb = false);
      await HiveDatabase.settingsBox.delete(Onboarding.doneKey);
      expect(AccessGate.redirect(Uri.parse('/products')), '/welcome');
      expect(AccessGate.redirect(Uri.parse('/account')), isNull);

      // Signed in, with no products yet: no more welcome page.
      server.accounts['asha@example.com'] = {
        'tenant': 't1',
        'name': 'Asha',
        'business': 'Duka la Asha',
        'password': 'secret12',
      };
      await SyncService.connect(
          serverUrl: 'http://pos.test',
          email: 'asha@example.com',
          password: 'secret12');
      await HiveDatabase.settingsBox.delete(Onboarding.doneKey);
      expect(AccessGate.redirect(Uri.parse('/products')), isNull);
    });

    test('signed in: selling stops only after the grace days', () async {
      server.accounts['asha@example.com'] = {
        'tenant': 't1',
        'name': 'Asha',
        'business': 'Duka la Asha',
        'password': 'secret12',
      };
      final result = await SyncService.connect(
          serverUrl: 'http://pos.test',
          email: 'asha@example.com',
          password: 'secret12');
      expect(result.success, isTrue);
      // Sign-in brings the subscription along.
      expect(SubscriptionStore.status, SubStatus.trial);
      expect(AccessGate.redirect(Uri.parse('/home')), isNull);
      expect(AccessGate.redirect(Uri.parse('/connect')), '/home');
      expect(AccessGate.redirect(Uri.parse('/checkout')), isNull);

      // Two days past the end: grace, still selling.
      server.subscription = _json(days: -2, now: DateTime.now());
      expect((await SyncService.performSync()).success, isTrue);
      expect(SubscriptionStore.status, SubStatus.grace);
      expect(AccessGate.redirect(Uri.parse('/checkout')), isNull);

      // Past the grace days: the screens that sell are closed...
      server.subscription = _json(days: -4, now: DateTime.now());
      expect((await SyncService.refreshSubscription()).success, isTrue);
      expect(SubscriptionStore.status, SubStatus.expired);
      for (final path in AccessGate.sellingPaths) {
        expect(AccessGate.redirect(Uri.parse(path)), '/subscription?blocked=1',
            reason: path);
      }
      // ...the rest stays open.
      for (final path in ['/home', '/sales', '/backup', '/profit-loss']) {
        expect(AccessGate.redirect(Uri.parse(path)), isNull, reason: path);
      }

      // A payment recorded in the dashboard opens them again.
      server.subscription = _json(days: 30, paid: true, now: DateTime.now());
      await SyncService.refreshSubscription();
      expect(SubscriptionStore.status, SubStatus.active);
      expect(AccessGate.redirect(Uri.parse('/checkout')), isNull);

      // Signing out forgets it.
      await SyncService.disconnect();
      expect(SubscriptionStore.current.value, isNull);
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);

    tearDown(() async {
      SubscriptionPage.openLink = (uri) async => true;
      GoogleAuth.reset();
      AccessGate.requireAccount = false;
      await _cleanup();
    });

    Future<GlobalKey> pump(
      WidgetTester tester,
      ({String name, Size size, bool dark, double scale}) c, {
      required String start,
      ShopBloc? shopBloc,
    }) async {
      final router = GoRouter(
        initialLocation: start,
        redirect: (_, state) => AccessGate.redirect(state.uri),
        routes: [
          GoRoute(
              path: '/subscription',
              builder: (_, state) => SubscriptionPage(
                  blocked: state.uri.queryParameters['blocked'] == '1')),
          GoRoute(
              path: '/connect', builder: (_, __) => const ConnectAccountPage()),
          GoRoute(
              path: '/home',
              builder: (_, __) => const Scaffold(
                  body: SafeArea(
                      child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Column(children: [
                            SubscriptionBanner(),
                            Text('Home stub'),
                          ]))))),
          GoRoute(
              path: '/checkout',
              builder: (_, __) => const Scaffold(body: Text('Checkout stub'))),
          GoRoute(
              path: '/account',
              builder: (_, __) => const Scaffold(body: Text('Account stub'))),
        ],
      );
      final shot = GlobalKey();
      Widget app = RepaintBoundary(
        key: shot,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          locale: L10n.current.locale,
          supportedLocales: [for (final l in AppLanguage.values) l.locale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      );
      if (shopBloc != null) {
        app = BlocProvider.value(value: shopBloc, child: app);
      }
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      return shot;
    }

    for (final lang in AppLanguage.values) {
      for (final c in layoutCases) {
        testWidgets('subscription page fits: ${lang.code} ${c.name}',
            (tester) async {
          setScreen(tester, c.size, c.scale);
          await tester.runAsync(() async {
            await _openBoxes();
            await L10n.use(lang);
          });
          L10n.missing.clear();
          addTearDown(() => L10n.use(AppLanguage.en));
          final states = {
            'trial': _json(days: 20, now: DateTime.now()),
            'paid': _json(days: 40, paid: true, now: DateTime.now()),
            'grace': _json(days: -1, now: DateTime.now()),
            'expired': _json(days: -10, now: DateTime.now()),
            'suspended': _json(suspended: true, now: DateTime.now()),
          };
          for (final MapEntry(key: name, value: json) in states.entries) {
            await tester.runAsync(() => SubscriptionStore.save(json));
            final blocked = name == 'expired';
            final shot = await pump(tester, c,
                start: blocked ? '/subscription?blocked=1' : '/subscription');
            await tester.scrollUntilVisible(find.text('SP-0042'), 200,
                scrollable: find.byType(Scrollable).first);
            await tester.pumpAndSettle();
            expect(find.text('SP-0042'), findsOneWidget);
            await tester.drag(
                find.byType(Scrollable).first, const Offset(0, 3000));
            await tester.pumpAndSettle();
            if (blocked) {
              expect(
                  find.textContaining(lang == AppLanguage.sw
                      ? 'Mauzo yamesimamishwa hadi'
                      : 'Selling is paused until'),
                  findsOneWidget);
            }
            expectNoOverflow(tester, '$name top');
            await screenshot(
                tester, shot, 'sub_${name}_${lang.code}_${c.name}');
            await tester.drag(
                find.byType(Scrollable).first, const Offset(0, -3000));
            await tester.pumpAndSettle();
            expectNoOverflow(tester, '$name bottom');
            await screenshot(
                tester, shot, 'sub_${name}_end_${lang.code}_${c.name}');
          }
          expect(L10n.missing, isEmpty);
          await tester.runAsync(() => L10n.use(AppLanguage.en));
        });
      }
    }

    testWidgets('pay buttons: copy the code, WhatsApp with the shop code',
        (tester) async {
      setScreen(tester, layoutCases.first.size, 1);
      await tester.runAsync(() async {
        await _openBoxes();
        await SubscriptionStore.save(_json(days: 3, now: DateTime.now()));
      });
      final opened = <Uri>[];
      SubscriptionPage.openLink = (uri) async {
        opened.add(uri);
        return true;
      };
      await pump(tester, layoutCases.first, start: '/subscription');
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('subscription-code')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('subscription-code')));
      await tester.pumpAndSettle();
      expect(find.text('Shop code copied'), findsOneWidget);

      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('subscription-whatsapp')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('subscription-whatsapp')));
      await tester.pumpAndSettle();
      expect(opened.single.host, 'wa.me');
      expect(opened.single.path, '/255712000000');
      expect(opened.single.queryParameters['text'], contains('SP-0042'));
    });

    testWidgets('home reminder in the last days, and a sale sends to pay',
        (tester) async {
      final c = layoutCases.first;
      setScreen(tester, c.size, c.scale);
      await tester.runAsync(() async {
        await _openBoxes();
        await SubscriptionStore.save(_json(days: 30, now: DateTime.now()));
      });
      final shot = await pump(tester, c, start: '/home');
      expect(find.byKey(const ValueKey('subscription-banner')), findsNothing,
          reason: 'no reminder with weeks left');

      await tester.runAsync(
          () => SubscriptionStore.save(_json(days: 2, now: DateTime.now())));
      await tester.pumpAndSettle();
      expect(find.text('Free trial: 2 days left'), findsOneWidget);
      expectNoOverflow(tester, 'banner');
      await screenshot(tester, shot, 'sub_banner_${c.name}');

      await tester.runAsync(
          () => SubscriptionStore.save(_json(days: -10, now: DateTime.now())));
      await tester.pumpAndSettle();
      expect(find.text('Selling is paused'), findsOneWidget);
      GoRouter.of(tester.element(find.text('Home stub'))).go('/checkout');
      await tester.pumpAndSettle();
      expect(find.text('Checkout stub'), findsNothing);
      expect(find.byType(SubscriptionPage), findsOneWidget);
    });

    for (final c in layoutCases) {
      testWidgets('connect page signs in with Google: ${c.name}',
          (tester) async {
        setScreen(tester, c.size, c.scale);
        final server = FakeSyncServer()
          ..subscription = _json(now: DateTime.now());
        SyncService.client = server.client;
        SyncService.autoSync = false;
        await tester.runAsync(() async {
          await _openBoxes();
          await Onboarding.markDone();
        });
        AccessGate.requireAccount = true;
        final shopBloc = ShopBloc(
          getShopUseCase: GetShopUseCase(_Shops(
              const Shop(name: 'Duka la Neema', phoneNumber: '0712345678'))),
          updateShopUseCase: UpdateShopUseCase(_Shops(const Shop())),
        )..add(LoadShopEvent());
        GoogleAuth.getIdToken =
            () async => 'google|g5|neema@gmail.com|Neema Mushi';

        // Not signed in: Home sends here.
        final shot = await pump(tester, c, start: '/home', shopBloc: shopBloc);
        expect(find.byType(ConnectAccountPage), findsOneWidget);
        expectNoOverflow(tester, 'connect');
        await screenshot(tester, shot, 'connect_${c.name}');

        await tester.ensureVisible(find.byKey(const ValueKey('google-button')));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('google-button')));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await tester.pumpAndSettle(const Duration(seconds: 3));

        expect(find.text('Home stub'), findsOneWidget);
        expect(SyncService.isConnected, isTrue);
        // The new account takes the shop's name; the trial arrives with it.
        expect(
            server.accounts['neema@gmail.com']!['business'], 'Duka la Neema');
        expect(SubscriptionStore.status, SubStatus.trial);

        await tester.runAsync(SyncService.disconnect);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}

/// Clears what a screen test left behind.
Future<void> _cleanup() async {
  if (Hive.isBoxOpen(HiveDatabase.settingsBoxName)) {
    await SubscriptionStore.clear();
  }
  await Hive.close();
}
