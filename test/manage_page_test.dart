import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/backup/backup_service.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/manage/presentation/pages/manage_page.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/settings/domain/repositories/printer_repository.dart';
import 'package:billing_app/features/settings/presentation/bloc/printer_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/features/subscription/subscription.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Repos
    implements
        ProductRepository,
        SalesRepository,
        ShopRepository,
        PrinterRepository {
  @override
  SalesQueries get queries => ListSales.empty;

  @override
  Future<Either<Failure, List<Product>>> getProducts() async => const Right([
        Product(
            id: '1', name: 'Soda', barcode: '1', price: 700, trackStock: true),
      ]);

  @override
  Future<Either<Failure, Shop>> getShop() async => const Right(Shop(
        name: 'PSN Corner Store',
        phoneNumber: '0627 384 328',
        addressLine1: 'Kariakoo, Dar es Salaam',
      ));

  @override
  String? getSavedPrinterMac() => null;

  @override
  String? getSavedPrinterName() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

Subscription _plan({required int daysLeft, bool trial = true}) {
  final now = DateTime.now();
  final end = now.add(Duration(days: daysLeft, hours: 1));
  return Subscription(
    shopCode: 'AB12CD',
    plan: 'Trezora',
    onTrial: trial,
    trialEndsAt: trial ? end : null,
    paidUntil: trial ? null : end,
    endsAt: end,
    graceDays: 3,
    suspended: false,
    serverTime: now,
    currency: 'TZS',
    priceMonth: 20000,
  );
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('manage_test');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  tearDown(() {
    StaffStore.clearMemory();
    StaffSession.instance.reset();
    SubscriptionStore.current.value = null;
  });

  Future<GlobalKey> pump(WidgetTester tester,
      ({String name, Size size, bool dark, double scale}) c) async {
    setScreen(tester, c.size, c.scale);
    final repos = _Repos();
    final shot = GlobalKey();
    Widget stub(GoRouterState state) => Scaffold(body: Text('At ${state.uri}'));
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider(
            create: (_) => ProductBloc(
                  getProductsUseCase: GetProductsUseCase(repos),
                  addProductUseCase: AddProductUseCase(repos),
                  updateProductUseCase: UpdateProductUseCase(repos),
                  deleteProductUseCase: DeleteProductUseCase(repos),
                )..add(LoadProducts())),
        BlocProvider(
            create: (_) => SalesBloc(
                  saveSaleUseCase: SaveSaleUseCase(repos),
                  getAllSalesUseCase: GetAllSalesUseCase(repos),
                )),
        BlocProvider(
            create: (_) => ShopBloc(
                  getShopUseCase: GetShopUseCase(repos),
                  updateShopUseCase: UpdateShopUseCase(repos),
                )..add(LoadShopEvent())),
        BlocProvider(create: (_) => PrinterBloc(repository: repos)),
        BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
      ],
      child: RepaintBoundary(
        key: shot,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          routerConfig: GoRouter(initialLocation: '/manage', routes: [
            GoRoute(path: '/manage', builder: (_, __) => const ManagePage()),
            for (final path in ['/shop', '/backup', '/subscription'])
              GoRoute(path: path, builder: (_, state) => stub(state)),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return shot;
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<StaffMember> signIn(StaffRole role, String name) async {
    final session = StaffSession.instance;
    final owner = StaffMember.create(
        name: 'Elia Mwakalinga', role: StaffRole.owner, pin: '1234');
    await session.store.save(owner);
    if (role == StaffRole.owner) {
      session.signInAs(owner);
      return owner;
    }
    final other = StaffMember.create(name: name, role: role, pin: '2222');
    await session.store.save(other);
    session.signInAs(other);
    return other;
  }

  for (final c in layoutCases) {
    testWidgets('owner: person, shop, plan and one-line rows: ${c.name}',
        (tester) async {
      await signIn(StaffRole.owner, '');
      SubscriptionStore.current.value = _plan(daysLeft: 22);
      HiveDatabase.settingsBox.put(
          BackupService.lastBackupKey,
          DateTime.now()
              .subtract(const Duration(minutes: 57))
              .toIso8601String());
      addTearDown(
          () => HiveDatabase.settingsBox.delete(BackupService.lastBackupKey));

      final shot = await pump(tester, c);
      expectNoOverflow(tester, 'owner');
      expect(find.text('Elia Mwakalinga'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('PSN Corner Store'), findsOneWidget);
      expect(find.text('Backed up 57 min ago'), findsOneWidget);
      expect(find.text('Free trial'), findsOneWidget);
      expect(find.textContaining('days left'), findsOneWidget);
      expect(find.text('Pay now'), findsOneWidget);
      await screenshot(tester, shot, 'manage_owner_${c.name}');

      await tester.tap(key('manage-shop-pill'));
      await tester.pumpAndSettle();
      expect(find.text('At /shop'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(key('manage-backup-line'));
      await tester.pumpAndSettle();
      expect(find.text('At /backup'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay now'));
      await tester.pumpAndSettle();
      expect(find.text('At /subscription'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(key('manage-inventory'), 150,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('1 to restock'), findsOneWidget);
      await screenshot(tester, shot, 'manage_owner_middle_${c.name}');
      await tester.scrollUntilVisible(key('manage-about'), 150,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'owner bottom');

      // A paid plan has nothing to press.
      SubscriptionStore.current.value = _plan(daysLeft: 200, trial: false);
      await tester.pumpAndSettle();
      expect(find.text('Pay now'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('cashier sees only what they may use: ${c.name}',
        (tester) async {
      await signIn(StaffRole.cashier, 'Juma');
      final shot = await pump(tester, c);
      expectNoOverflow(tester, 'cashier');
      expect(find.text('Juma'), findsOneWidget);
      for (final hidden in [
        'subscription-tile',
        'manage-backup-line',
        'manage-edit',
        'manage-day',
        'manage-inventory',
        'manage-shop',
      ]) {
        expect(key(hidden), findsNothing, reason: hidden);
      }
      expect(key('manage-customers'), findsOneWidget);
      await screenshot(tester, shot, 'manage_cashier_${c.name}');

      // Hands the phone over.
      await tester.tap(key('manage-lock'));
      expect(StaffSession.instance.locked, isTrue);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('the clock and battery can be read on both themes', () {
    final light = AppTheme.systemBars(dark: false);
    final dark = AppTheme.systemBars(dark: true);
    expect(light.statusBarIconBrightness, Brightness.dark);
    expect(light.statusBarBrightness, Brightness.light);
    expect(dark.statusBarIconBrightness, Brightness.light);
  });
}
