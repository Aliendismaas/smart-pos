import 'package:billing_app/core/services/google_auth.dart';
import 'package:billing_app/features/account/account_photo.dart';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/account/account_page.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/onboarding/pages/onboarding_page.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/sync_harness.dart';
import 'support/ui_harness.dart';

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

/// Every box sync touches, in memory.
Future<void> _openBoxes(WidgetTester tester) => tester.runAsync(() async {
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      Hive.registerAdapter(ShopModelAdapter(), override: true);
      Hive.registerAdapter(SaleItemModelAdapter(), override: true);
      Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
      Hive.registerAdapter(ExpenseModelAdapter(), override: true);
      final empty = Uint8List(0);
      await Hive.openBox<ProductModel>(HiveDatabase.productBoxName,
          bytes: empty);
      await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName, bytes: empty);
      await Hive.openBox(HiveDatabase.settingsBoxName, bytes: empty);
      await Hive.openBox<SaleTransactionModel>(HiveDatabase.salesBoxName,
          bytes: empty);
      await Hive.openBox<ExpenseModel>(HiveDatabase.expensesBoxName,
          bytes: empty);
      for (final name in [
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
    });

Future<void> _closeBoxes(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(Hive.close);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _field(String key) => find.byKey(ValueKey('account-$key'));

/// Types into a field, scrolling the list to it first (small screens).
Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.scrollUntilVisible(_field(key), 120,
      scrollable: find.byType(Scrollable).first);
  await tester.enterText(_field(key), text);
}

AppButton _button(WidgetTester tester, String label) =>
    tester.widget<AppButton>(find.widgetWithText(AppButton, label));

void main() {
  setUpAll(loadAppFonts);

  late FakeSyncServer server;
  setUp(() {
    server = FakeSyncServer();
    SyncService.client = server.client;
    SyncService.autoSync = false;
  });

  Future<GlobalKey> pumpApp(WidgetTester tester,
      ({String name, Size size, bool dark, double scale}) c,
      {String start = '/account'}) async {
    final shopBloc = ShopBloc(
      getShopUseCase: GetShopUseCase(_Shops(const Shop(name: 'Duka la Asha'))),
      updateShopUseCase:
          UpdateShopUseCase(_Shops(const Shop(name: 'Duka la Asha'))),
    )..add(LoadShopEvent());
    await tester.pump();
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/account',
          builder: (_, state) => AccountPage(
            signIn: state.uri.queryParameters['mode'] == 'signin',
            fromWelcome: state.uri.queryParameters['from'] == 'welcome',
          ),
        ),
        GoRoute(path: '/welcome', builder: (_, __) => const OnboardingPage()),
        GoRoute(
            path: '/home',
            builder: (_, __) => const Scaffold(body: Text('Home stub'))),
        GoRoute(
            path: '/manage',
            builder: (_, __) => const Scaffold(body: Text('Manage stub'))),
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

  for (final c in layoutCases) {
    testWidgets('create account, sync, sign out and in: ${c.name}',
        (tester) async {
      setScreen(tester, c.size, c.scale);
      await _openBoxes(tester);
      final shot = await pumpApp(tester, c);

      expect(find.text('Online account'), findsOneWidget);
      expect(find.text('Keep your shop safe online'), findsOneWidget);
      // The shop name comes from Shop details.
      await tester.scrollUntilVisible(_field('business'), 120,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Duka la Asha'), findsOneWidget);
      expect(_button(tester, 'Create account').onPressed, isNull);

      await _type(tester, 'name', 'Asha');
      await _type(tester, 'email', 'asha@example');
      await _type(tester, 'password', 'secret12');
      await tester.pumpAndSettle();
      expect(_button(tester, 'Create account').onPressed, isNull,
          reason: 'email needs a domain');
      await _type(tester, 'email', 'asha@example.com');
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'create form');
      await screenshot(tester, shot, 'account_create_${c.name}');

      // The server address can be changed.
      await _tap(tester, find.text('Server'));
      await _type(tester, 'server', 'pos.test:8000/');
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'server field');

      await _tap(tester, find.widgetWithText(AppButton, 'Create account'));
      expect(SyncService.isConnected, isTrue);
      expect(SyncService.serverUrl, 'http://pos.test:8000');
      expect(server.accounts['asha@example.com']!['business'], 'Duka la Asha');

      // Signed in.
      expect(find.text('Signed in as asha@example.com'), findsOneWidget);
      expect(find.text('Just now'), findsOneWidget);
      expect(find.text('Nothing'), findsOneWidget);
      expectNoOverflow(tester, 'signed in');
      await screenshot(tester, shot, 'account_signed_in_${c.name}');

      await _tap(tester, find.widgetWithText(AppButton, 'Sync now'));
      expect(find.text('Everything is up to date'), findsOneWidget);

      // Sign out asks first.
      await _tap(tester, find.widgetWithText(AppButton, 'Sign out'));
      expect(find.text('Sign out of Duka la Asha?'), findsOneWidget);
      await _tap(tester, find.text('Sign out').last);
      expect(SyncService.isConnected, isFalse);
      await tester.scrollUntilVisible(_field('email'), 120,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Email or phone'), findsOneWidget);

      // A wrong password says so.
      await _type(tester, 'email', 'asha@example.com');
      await _type(tester, 'password', 'wrong');
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(AppButton, 'Sign in'));
      expect(find.text('Wrong email or password.'), findsOneWidget);
      expectNoOverflow(tester, 'sign in error');
      await screenshot(tester, shot, 'account_error_${c.name}');

      await _type(tester, 'password', 'secret12');
      await tester.pumpAndSettle();
      expect(find.text('Wrong email or password.'), findsNothing);
      await _tap(tester, find.widgetWithText(AppButton, 'Sign in'));
      expect(SyncService.isConnected, isTrue);

      await SyncService.disconnect();
      await _closeBoxes(tester);
    });
  }

  testWidgets('welcome screen can sign in to an existing account',
      (tester) async {
    final c = layoutCases.first;
    setScreen(tester, c.size, c.scale);
    server.accounts['asha@example.com'] = {
      'tenant': 't1',
      'name': 'Asha',
      'business': 'Duka la Asha',
      'password': 'secret12',
    };
    await _openBoxes(tester);
    await pumpApp(tester, c, start: '/welcome');

    await _tap(tester, find.text('I already have an account'));
    await tester.scrollUntilVisible(_field('email'), 120,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Email or phone'), findsOneWidget);
    await _type(tester, 'email', 'asha@example.com');
    await _type(tester, 'password', 'secret12');
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(AppButton, 'Sign in'));

    expect(find.text('Home stub'), findsOneWidget);
    expect(Onboarding.needed, isFalse);
    expect(SyncService.businessName, 'Duka la Asha');

    await SyncService.disconnect();
    await _closeBoxes(tester);
  });

  group('Continue with Google', () {
    tearDown(GoogleAuth.reset);

    for (final c in layoutCases) {
      testWidgets('new shop from sign in: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        var asked = 0;
        GoogleAuth.getIdToken = () async {
          asked++;
          return 'google|g1|asha@gmail.com|Asha Mushi';
        };
        await _openBoxes(tester);
        final shot = await pumpApp(tester, c, start: '/account?mode=signin');

        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.text('or sign in with email'), findsOneWidget);
        expectNoOverflow(tester, 'google button');
        await screenshot(tester, shot, 'account_google_${c.name}');

        await _tap(tester, find.byKey(const ValueKey('google-button')));
        expect(find.text('Name your shop'), findsOneWidget);
        expect(find.textContaining('asha@gmail.com'), findsOneWidget);
        expectNoOverflow(tester, 'name sheet');
        await screenshot(tester, shot, 'account_google_name_${c.name}');
        await tester.enterText(find.byType(TextField).last, 'Duka la Asha');
        await tester.pumpAndSettle();
        await _tap(tester, find.widgetWithText(AppButton, 'Create account'));

        expect(asked, 1, reason: 'one Google sign-in for both steps');
        expect(SyncService.isConnected, isTrue);
        expect(SyncService.usesGoogle, isTrue);
        expect(server.accounts['asha@gmail.com']!['business'],
            'Duka la Asha');
        expect(find.text('Sign out'), findsOneWidget);
        // The Google photo shows next to the email.
        expect(SyncService.userPhoto, isNotNull);
        expect(find.byType(AccountPhoto), findsOneWidget);
        expectNoOverflow(tester, 'signed in with photo');

        await SyncService.disconnect();
        await _closeBoxes(tester);
      });
    }

    testWidgets('closing Google or a Google error changes nothing',
        (tester) async {
      final c = layoutCases[1];
      setScreen(tester, c.size, c.scale);
      await _openBoxes(tester);
      GoogleAuth.getIdToken = () async => null;
      await pumpApp(tester, c);
      await _tap(tester, find.byKey(const ValueKey('google-button')));
      expect(SyncService.isConnected, isFalse);
      expect(server.requests, isEmpty);
      expect(find.text('Continue with Google'), findsOneWidget,
          reason: 'not stuck on "Please wait"');

      GoogleAuth.getIdToken = () async => throw const GoogleAuthError(
          "Google sign-in isn't set up for this version of the app yet.");
      await _tap(tester, find.byKey(const ValueKey('google-button')));
      expect(
          find.text(
              "Google sign-in isn't set up for this version of the app yet."),
          findsOneWidget);
      expect(SyncService.isConnected, isFalse);

      // New account mode uses the shop name already filled in.
      GoogleAuth.getIdToken =
          () async => 'google|g1|asha@gmail.com|Asha Mushi';
      await _tap(tester, find.byKey(const ValueKey('google-button')));
      expect(find.text('Name your shop'), findsNothing);
      expect(SyncService.isConnected, isTrue);
      expect(SyncService.businessName, 'Duka la Asha');

      await SyncService.disconnect();
      await _closeBoxes(tester);
    });
  });
}
