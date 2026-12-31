import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/features/invoices/presentation/invoices_cubit.dart';
import 'package:billing_app/features/invoices/data/invoice_service.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/services/google_auth.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/home/presentation/pages/home_tab_page.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/onboarding/pages/onboarding_page.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/product_catalog.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/sales/presentation/pages/receipt_page.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/receipt_extras.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/shop/presentation/pages/shop_details_page.dart';
import 'package:billing_app/features/shop/presentation/widgets/shop_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_products.dart';
import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Shops implements ShopRepository {
  Shop? saved;

  _Shops([this.saved]);

  @override
  Future<Either<Failure, Shop>> getShop() async => Right(saved ??
      const Shop(name: 'My Shop', footerText: 'Thank you for shopping!'));

  @override
  Future<Either<Failure, void>> updateShop(Shop shop) async {
    saved = shop;
    return const Right(null);
  }
}

class _Sales implements SalesRepository {
  final List<SaleTransaction> sales;

  _Sales([this.sales = const []]);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

const _vatShop = Shop(
  name: 'Mama Neema Shop',
  footerText: 'Asante, karibu tena!',
  businessType: 'Grocery',
  paymentMethods: ['Mobile Money', 'Card'],
  lipaNumbers: {'M-Pesa': '5123456', 'Airtel Money': ''},
  vatRegistered: true,
  tin: '123-456-789',
  vrn: '40-012345-A',
);

class _LegacyShop {}

/// Writes the shop the way the app did before onboarding (6 fields).
class _LegacyShopAdapter extends TypeAdapter<_LegacyShop> {
  @override
  final int typeId = 1;

  @override
  _LegacyShop read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, _LegacyShop obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write('Old Shop')
      ..writeByte(1)
      ..write('Singida')
      ..writeByte(2)
      ..write('')
      ..writeByte(3)
      ..write('0767')
      ..writeByte(4)
      ..write('')
      ..writeByte(5)
      ..write('Karibu');
  }
}

Future<void> _see(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 200,
        scrollable: find
            .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
            .last);
  }
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _see(tester, finder);
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

AppButton _button(WidgetTester tester, String label) =>
    tester.widget<AppButton>(find.widgetWithText(AppButton, label));

/// Every box signing in and the first sync touch, in memory. Returns the
/// settings box.
Future<Box?> _openSyncBoxes(WidgetTester tester) => tester.runAsync(() async {
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      Hive.registerAdapter(ShopModelAdapter(), override: true);
      Hive.registerAdapter(SaleItemModelAdapter(), override: true);
      Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
      Hive.registerAdapter(ExpenseModelAdapter(), override: true);
      final empty = Uint8List(0);
      await Hive.openBox<ProductModel>(HiveDatabase.productBoxName,
          bytes: empty);
      await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName, bytes: empty);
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
      return Hive.openBox(HiveDatabase.settingsBoxName, bytes: empty);
    });

void main() {
  group('shop settings', () {
    test('payment methods, VAT and receipt lines', () {
      const legacy = Shop(name: 'Old');
      for (final m in ['Cash', 'Mobile Money', 'Card', 'Pay later']) {
        expect(legacy.accepts(m), isTrue);
      }
      expect(_vatShop.accepts('Cash'), isTrue);
      expect(_vatShop.accepts('Card'), isTrue);
      expect(_vatShop.accepts('Bank transfer'), isFalse);
      expect(_vatShop.accepts(SaleTransaction.payLater), isFalse);

      expect(legacy.vatIn(11800), 0);
      expect(_vatShop.vatIn(11800), closeTo(1800, 0.001));

      expect(ReceiptExtras.taxIds(_vatShop),
          ['TIN: 123-456-789', 'VRN: 40-012345-A']);
      expect(ReceiptExtras.taxIds(_vatShop.copyWith(vatRegistered: false)),
          isEmpty);
      expect(ReceiptExtras.lipaLines(_vatShop), ['Lipa M-Pesa: 5123456']);
    });

    test('payment choices round trip', () {
      final legacy = PaymentChoices.of(const Shop());
      expect(legacy.networks, isEmpty);
      expect(legacy.methods, {'Card', 'Bank transfer', 'Pay later'});
      expect(legacy.paymentMethods, ['Card', 'Bank transfer', 'Pay later']);

      final chosen = PaymentChoices.of(_vatShop);
      expect(chosen.lipaNumbers, {'M-Pesa': '5123456', 'Airtel Money': ''});
      expect(chosen.paymentMethods, ['Mobile Money', 'Card']);
      chosen.dispose();
      legacy.dispose();

      expect(validTin('123-456-789'), isTrue);
      expect(validTin('12345678'), isFalse);
    });

    test('business types have unique names', () {
      final names = BusinessTypes.all.map((t) => t.name).toSet();
      expect(names, hasLength(BusinessTypes.all.length));
      expect(
          BusinessTypes.byName('Pharmacy')!.categories, contains('Medicines'));
      expect(BusinessTypes.byName('Nope'), isNull);
    });

    test('a shop saved before onboarding still loads', () async {
      final dir = await Directory.systemTemp.createTemp('shop_hive');
      Hive.init(dir.path);
      Hive.registerAdapter(_LegacyShopAdapter(), override: true);
      final old = await Hive.openBox('shop');
      await old.put('shop_details', _LegacyShop());
      await Hive.close();

      Hive.registerAdapter(ShopModelAdapter(), override: true);
      var box = await Hive.openBox<ShopModel>('shop');
      final s = box.get('shop_details')!;
      expect(s.name, 'Old Shop');
      expect(s.footerText, 'Karibu');
      expect(s.businessType, '');
      expect(s.paymentMethods, isNull);
      expect(s.lipaNumbers, isEmpty);
      expect(s.vatRegistered, isFalse);
      expect(s.accepts('Bank transfer'), isTrue);

      await box.put('shop_details', ShopModel.fromEntity(_vatShop));
      await Hive.close();
      box = await Hive.openBox<ShopModel>('shop');
      expect(box.get('shop_details')!.props, _vatShop.props);
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('only brand-new installs get onboarding', () async {
      Hive.registerAdapter(ShopModelAdapter(), override: true);
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      final settings =
          await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
      final shops = await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName,
          bytes: Uint8List(0));
      final products = await Hive.openBox<ProductModel>(
          HiveDatabase.productBoxName,
          bytes: Uint8List(0));

      expect(Onboarding.needed, isTrue);
      await Onboarding.markDone();
      expect(Onboarding.needed, isFalse);

      // Shops from before onboarding go straight in.
      await settings.clear();
      await products.put(
          'p',
          ProductModel.fromEntity(
              const Product(id: 'p', name: 'Soap', barcode: '1', price: 1)));
      expect(Onboarding.needed, isFalse);
      await products.clear();
      await shops.put('shop_details', ShopModel.fromEntity(_vatShop));
      expect(Onboarding.needed, isFalse);

      expect(Onboarding.checklistHidden, isFalse);
      await Onboarding.hideChecklist();
      expect(Onboarding.checklistHidden, isTrue);
      await Hive.close();
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);

    for (final c in layoutCases) {
      testWidgets('onboarding works and fits: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        final server = FakeSyncServer();
        SyncService.client = server.client;
        SyncService.autoSync = false;
        addTearDown(GoogleAuth.reset);
        final shops = _Shops();
        final shopBloc = ShopBloc(
          getShopUseCase: GetShopUseCase(shops),
          updateShopUseCase: UpdateShopUseCase(shops),
        )..add(LoadShopEvent());
        final settings = await _openSyncBoxes(tester);

        final router = GoRouter(
          initialLocation: '/welcome',
          routes: [
            GoRoute(
                path: '/welcome', builder: (_, __) => const OnboardingPage()),
            GoRoute(
              path: '/home',
              builder: (_, __) => const Scaffold(body: Text('Home stub')),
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

        // Welcome.
        expect(find.text('Trezora'), findsOneWidget);
        expectNoOverflow(tester, 'welcome');
        await screenshot(tester, shot, 'onb_welcome_${c.name}');
        await _tap(tester, find.text('Get started'));

        // Shop: a name is needed.
        expect(find.text('About your shop'), findsOneWidget);
        expect(_button(tester, 'Continue').onPressed, isNull);
        await tester.enterText(
            find.widgetWithText(TextField, 'Shop name'), 'Mama Neema Shop');
        await tester.enterText(
            find.widgetWithText(TextField, 'Phone (optional)'), '0712345678');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'shop');
        await screenshot(tester, shot, 'onb_shop_${c.name}');
        await _tap(tester, find.text('Continue'));

        // What do you sell.
        expect(find.text('What do you sell?'), findsOneWidget);
        expect(_button(tester, 'Continue').onPressed, isNull);
        await _tap(tester, find.text('Grocery'));
        expectNoOverflow(tester, 'sell');
        await screenshot(tester, shot, 'onb_sell_${c.name}');
        await _tap(tester, find.text('Continue'));

        // Ways to pay: M-Pesa with a Lipa number, and cards.
        expect(find.text('How do customers pay?'), findsOneWidget);
        await _tap(tester, find.text('M-Pesa'));
        await tester.enterText(
            find.widgetWithText(TextField, 'M-Pesa Lipa number'), '5123456');
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Card'));
        expectNoOverflow(tester, 'pay');
        await screenshot(tester, shot, 'onb_pay_${c.name}');
        await _tap(tester, find.text('Continue'));

        // VAT: registered needs a 9-digit TIN.
        expect(find.text('Are you registered for VAT?'), findsOneWidget);
        expect(_button(tester, 'Continue').onPressed, isNull);
        await _tap(tester, find.text('Yes, registered'));
        await tester.enterText(find.widgetWithText(TextField, 'TIN'), '1234');
        await tester.pumpAndSettle();
        expect(find.text('A TIN has 9 digits'), findsOneWidget);
        expect(_button(tester, 'Continue').onPressed, isNull);
        await tester.enterText(
            find.widgetWithText(TextField, 'TIN'), '123-456-789');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'vat');
        await screenshot(tester, shot, 'onb_vat_${c.name}');

        // Back keeps what was typed.
        await _tap(tester, find.byTooltip('Back'));
        expect(find.text('5123456'), findsOneWidget);
        await _tap(tester, find.text('Continue'));
        await _tap(tester, find.text('Continue'));

        // The online account: Continue with Google starts the free trial.
        expect(find.text('Create your free account'), findsOneWidget);
        expect(find.text('Free trial'), findsOneWidget);
        expectNoOverflow(tester, 'account');
        await screenshot(tester, shot, 'onb_account_${c.name}');

        // Google says no: the error shows and nothing is finished.
        GoogleAuth.getIdToken = () async => throw const GoogleAuthError(
            "Google sign-in isn't set up for this version of the app yet.");
        await _tap(tester, find.byKey(const ValueKey('google-button')));
        expect(find.byKey(const ValueKey('onboarding-account-error')),
            findsOneWidget);
        expect(settings!.get(Onboarding.doneKey), isNull);
        expectNoOverflow(tester, 'account error');

        GoogleAuth.getIdToken =
            () async => 'google|g7|neema@gmail.com|Neema Mushi';
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('google-button')));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await tester.pumpAndSettle();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle(const Duration(seconds: 3));

        expect(find.text('Home stub'), findsOneWidget);
        expect(SyncService.isConnected, isTrue);
        // The account is made with the shop's name and phone.
        expect(server.accounts['neema@gmail.com']!['business'],
            'Mama Neema Shop');
        final s = shops.saved!;
        expect(s.name, 'Mama Neema Shop');
        expect(s.phoneNumber, '0712345678');
        expect(s.footerText, 'Thank you for shopping!');
        expect(s.businessType, 'Grocery');
        expect(s.paymentMethods, ['Mobile Money', 'Card', 'Pay later']);
        expect(s.lipaNumbers, {'M-Pesa': '5123456'});
        expect(s.vatRegistered, isTrue);
        expect(s.tin, '123-456-789');
        expect(settings.get(Onboarding.doneKey), isTrue);
        expect(ProductCatalogPrefs.categories(const []),
            containsAll(['Cooking oil', 'Soap & cleaning']));

        await tester.runAsync(SyncService.disconnect);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await shopBloc.close();
          await Hive.close();
        });
      });
    }

    for (final c in layoutCases) {
      testWidgets('home shows the set-up steps: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        final repo = MemoryProductRepository();
        final shopBloc = ShopBloc(
          getShopUseCase: GetShopUseCase(_Shops(const Shop(name: 'Duka'))),
          updateShopUseCase: UpdateShopUseCase(_Shops()),
        )..add(LoadShopEvent());
        final products = ProductBloc(
          getProductsUseCase: GetProductsUseCase(repo),
          addProductUseCase: AddProductUseCase(repo),
          updateProductUseCase: UpdateProductUseCase(repo),
          deleteProductUseCase: DeleteProductUseCase(repo),
        )..add(LoadProducts());
        final sales = SalesBloc(
          saveSaleUseCase: SaveSaleUseCase(_Sales()),
          getAllSalesUseCase: GetAllSalesUseCase(_Sales()),
        )..add(LoadDashboardEvent());
        final settings = await tester.runAsync(() =>
            Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0)));
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            GoRoute(
              path: '/home',
              builder: (_, __) => HomeTabPage(now: DateTime(2026, 12, 13)),
            ),
            GoRoute(
              path: '/products/add',
              builder: (_, __) => const Scaffold(body: Text('Add stub')),
            ),
          ],
        );
        final shot = GlobalKey();
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: shopBloc),
            BlocProvider.value(value: products),
            BlocProvider.value(value: sales),
            BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
            // Home's Invoices card, as in main.dart.
            BlocProvider(
                create: (_) => InvoicesCubit(
                    InvoiceService(sales: _Sales(), products: repo))),
          ],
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

        expect(find.text('Get set up'), findsOneWidget);
        expect(find.text('1 of 3 done'), findsOneWidget);
        expectNoOverflow(tester, 'home setup');
        await screenshot(tester, shot, 'onb_home_${c.name}');

        await _tap(tester, find.text('Add your first product'));
        expect(find.text('Add stub'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();

        await _tap(tester, find.byTooltip('Hide set-up steps'));
        expect(find.text('Get set up'), findsNothing);
        expect(settings!.get(Onboarding.checklistHiddenKey), isTrue);

        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await shopBloc.close();
          await products.close();
          await sales.close();
          await settings.close();
        });
      });
    }

    testWidgets('shop details edits payments and VAT', (tester) async {
      final c = layoutCases.first;
      setScreen(tester, c.size, c.scale);
      final shops = _Shops(const Shop(
          name: 'Old Shop',
          addressLine2: 'Near the market',
          footerText: 'Karibu'));
      final shopBloc = ShopBloc(
        getShopUseCase: GetShopUseCase(shops),
        updateShopUseCase: UpdateShopUseCase(shops),
      )..add(LoadShopEvent());
      final settings = await tester.runAsync(() =>
          Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0)));
      final router = GoRouter(
        initialLocation: '/manage',
        routes: [
          GoRoute(
            path: '/manage',
            builder: (_, __) => const Scaffold(body: Text('Manage stub')),
            routes: [
              GoRoute(
                  path: 'shop', builder: (_, __) => const ShopDetailsPage()),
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
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      router.push('/manage/shop');
      await tester.pumpAndSettle();

      expect(find.text('Old Shop'), findsOneWidget);
      expect(find.text('Near the market'), findsOneWidget);
      expect(find.textContaining('Checkout shows every way to pay'),
          findsOneWidget);
      expectNoOverflow(tester, 'shop details');
      await screenshot(tester, shot, 'shop_details_small');

      // Saving without touching payments keeps every method.
      await _tap(tester, find.text('Save changes'));
      expect(find.text('Manage stub'), findsOneWidget);
      expect(shops.saved!.paymentMethods, isNull);
      expect(shops.saved!.addressLine2, 'Near the market');

      router.push('/manage/shop');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('What you sell'));
      await _tap(tester, find.text('Pharmacy'));
      await _tap(tester, find.text('Airtel Money'));
      await _tap(tester, find.text('Bank transfer'));
      await _tap(tester, find.text('Yes, registered'));
      expect(_button(tester, 'Save changes').onPressed, isNull);
      await tester.enterText(
          find.widgetWithText(TextField, 'TIN'), '987654321');
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'shop details edited');
      await _tap(tester, find.text('Save changes'));
      final s = shops.saved!;
      expect(s.businessType, 'Pharmacy');
      expect(s.paymentMethods, ['Mobile Money', 'Card', 'Pay later']);
      expect(s.lipaNumbers, {'Airtel Money': ''});
      expect(s.vatRegistered, isTrue);
      expect(s.tin, '987654321');
      expect(ProductCatalogPrefs.categories(const []), contains('Medicines'));

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await shopBloc.close();
        await settings!.close();
      });
    });

    testWidgets('checkout and receipts follow the shop settings',
        (tester) async {
      final c = layoutCases[1];
      setScreen(tester, c.size, c.scale);
      final repo = MemoryProductRepository();
      final shopBloc = ShopBloc(
        getShopUseCase: GetShopUseCase(_Shops(_vatShop)),
        updateShopUseCase: UpdateShopUseCase(_Shops()),
      )..add(LoadShopEvent());
      final sale = SaleTransaction(
        id: 'sale-0042-abcd',
        dateTime: DateTime(2026, 12, 13, 10),
        items: const [
          SaleItem(
              productId: 'x',
              productName: 'Sugar',
              price: 11800,
              quantity: 1,
              total: 11800),
        ],
        totalAmount: 11800,
      );
      final sales = SalesBloc(
        saveSaleUseCase: SaveSaleUseCase(_Sales()),
        getAllSalesUseCase: GetAllSalesUseCase(_Sales([sale])),
      );
      final products = ProductBloc(
        getProductsUseCase: GetProductsUseCase(repo),
        addProductUseCase: AddProductUseCase(repo),
        updateProductUseCase: UpdateProductUseCase(repo),
        deleteProductUseCase: DeleteProductUseCase(repo),
      );
      final billing = BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repo),
        saveSaleUseCase: SaveSaleUseCase(_Sales()),
        adjustStockUseCase: AdjustStockUseCase(repo),
      )..add(const AddProductToCartEvent(
          Product(id: 'x', name: 'Sugar', barcode: '1', price: 11800)));
      final router = GoRouter(
        initialLocation: '/checkout',
        routes: [
          GoRoute(path: '/checkout', builder: (_, __) => const CheckoutPage()),
          GoRoute(
            path: '/receipt',
            builder: (_, __) => ReceiptPage(saleId: sale.id, sale: sale),
          ),
        ],
      );
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: shopBloc),
          BlocProvider.value(value: sales),
          BlocProvider.value(value: products),
          BlocProvider.value(value: billing),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          routerConfig: router,
        ),
      ));
      await tester.pumpAndSettle();

      // Only the ways this shop takes; its one network names the chip.
      expect(find.text('Cash'), findsWidgets);
      expect(find.text('Mobile money'), findsOneWidget);
      final chips = find
          .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.right)
          .last;
      await tester.scrollUntilVisible(find.text('Card'), 100,
          scrollable: chips);
      await tester.drag(chips, const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('Card'), findsOneWidget);
      expect(find.text('Bank'), findsNothing);
      expect(find.text('Pay later'), findsNothing);
      expectNoOverflow(tester, 'checkout');

      router.go('/receipt');
      await tester.pumpAndSettle();
      await _see(tester, find.text('VAT 18% included'));
      expect(find.text('TZS 1,800'), findsOneWidget);
      expectNoOverflow(tester, 'receipt');

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await shopBloc.close();
        await sales.close();
        await products.close();
        await billing.close();
      });
    });
  });
}
