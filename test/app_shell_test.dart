import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/features/invoices/presentation/invoices_cubit.dart';
import 'package:billing_app/features/invoices/data/invoice_service.dart';
import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/settings/domain/repositories/printer_repository.dart';
import 'package:billing_app/features/settings/presentation/bloc/printer_bloc.dart';
import 'package:billing_app/features/shell/presentation/app_shell.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_expenses.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Repos
    implements
        ProductRepository,
        SalesRepository,
        ShopRepository,
        PrinterRepository {
  final List<Product> products;
  final List<SaleTransaction> sales;

  _Repos(this.products, this.sales);

  @override
  Future<Either<Failure, List<Product>>> getProducts() async => Right(products);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  Future<Either<Failure, Shop>> getShop() async => const Right(Shop(
        name: 'PSN Corner Store',
        phoneNumber: '0627 384 328',
        addressLine1: 'Kariakoo, Dar es Salaam',
      ));

  @override
  String? getSavedPrinterName() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

const _products = [
  Product(id: '1', name: 'Cosmo', barcode: '6294015113075', price: 5000000000),
  Product(
      id: '2',
      name: 'Cocacola',
      barcode: '90338052',
      price: 700,
      stock: 0,
      trackStock: true),
  Product(
      id: '3',
      name: 'Azam Premium Wheat Flour Extra Fine Baking Grade 2kg',
      barcode: '2098765432103',
      price: 125000,
      stock: 3,
      trackStock: true),
];

SaleTransaction _sale(String id, DateTime at, int qty, double price,
        {String method = 'Cash'}) =>
    SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
          productId: id,
          productName: 'Item $id',
          price: price,
          quantity: qty.toDouble(),
          total: qty * price,
        ),
      ],
      totalAmount: qty * price,
      discountAmount: 0,
      paymentMethod: method,
    );

Finder _navLabel(String label) =>
    find.descendant(of: find.byType(AppNavBar), matching: find.text(label));

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('shell_test');
    Hive.init(hiveDir.path);
    // In memory: writes made while the test clock is faked still finish.
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  for (final c in layoutCases) {
    testWidgets('shell, home and manage fit: ${c.name}', (tester) async {
      setScreen(tester, c.size, c.scale);
      await HiveDatabase.settingsBox.put('dark_mode', c.dark);

      final now = DateTime.now();
      final repos = _Repos(_products, [
        _sale('aaaa1111-0000', now.subtract(const Duration(seconds: 20)), 1,
            5000000000),
        _sale(
            'bbbb2222-0000', now.subtract(const Duration(seconds: 10)), 3, 1500,
            method: 'Mobile Money'),
        _sale('cccc3333-0000', now.subtract(const Duration(days: 2)), 2, 700),
      ]);
      final productBloc = ProductBloc(
        getProductsUseCase: GetProductsUseCase(repos),
        addProductUseCase: AddProductUseCase(repos),
        updateProductUseCase: UpdateProductUseCase(repos),
        deleteProductUseCase: DeleteProductUseCase(repos),
      )..add(LoadProducts());
      final salesBloc = SalesBloc(
        saveSaleUseCase: SaveSaleUseCase(repos),
        getAllSalesUseCase: GetAllSalesUseCase(repos),
      )..add(LoadDashboardEvent());
      final shopBloc = ShopBloc(
        getShopUseCase: GetShopUseCase(repos),
        updateShopUseCase: UpdateShopUseCase(repos),
      )..add(LoadShopEvent());
      final printerBloc = PrinterBloc(repository: repos);
      final billingBloc = BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repos),
        saveSaleUseCase: SaveSaleUseCase(repos),
        adjustStockUseCase: AdjustStockUseCase(repos),
      );

      final shot = GlobalKey();
      final appRouter = buildAppRouter(
        initialLocation: '/home',
        navigatorKey: GlobalKey<NavigatorState>(),
      );
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: productBloc),
          BlocProvider.value(value: salesBloc),
          BlocProvider.value(value: shopBloc),
          BlocProvider.value(value: printerBloc),
          BlocProvider.value(value: billingBloc),
          BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
          BlocProvider(create: (_) => memoryExpenseBloc()),
          // Home's Invoices card, as in main.dart.
          BlocProvider(
              create: (_) => InvoicesCubit(
                  InvoiceService(sales: repos, products: repos))),
        ],
        child: RepaintBoundary(
          key: shot,
          // Same theme switching as main.dart.
          child: ValueListenableBuilder(
            valueListenable:
                HiveDatabase.settingsBox.listenable(keys: ['dark_mode']),
            builder: (context, box, _) => MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: box.get('dark_mode', defaultValue: false) as bool
                  ? ThemeMode.dark
                  : ThemeMode.light,
              routerConfig: appRouter,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'home');

      // Home: shop, alerts, today and shortcuts.
      expect(find.text('PSN Corner Store'), findsOneWidget);
      expect(find.text('2 products need restocking'), findsOneWidget);
      expect(find.text('TZS 5,000,004,500'), findsOneWidget);
      expect(find.text('Quick actions'), findsOneWidget);

      // End of day shortcut.
      await tester.ensureVisible(find.text('End of day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('End of day'));
      await tester.pumpAndSettle();
      expect(find.text('Net sales today'), findsOneWidget);
      expectNoOverflow(tester, 'end of day');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      // Back on Home, where it was scrolled to.
      expect(find.text('End of day'), findsOneWidget);
      await screenshot(tester, shot, 'shell_home_${c.name}');

      final homeList = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Recent sales'), 200,
          scrollable: homeList);
      await tester.drag(homeList, const Offset(0, -600));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'home bottom');
      expect(find.text('#BBBB2222'), findsOneWidget);
      expect(find.text('Mobile money'), findsOneWidget);
      await screenshot(tester, shot, 'shell_home_bottom_${c.name}');

      // A recent sale opens its receipt.
      await tester.tap(find.text('#BBBB2222'));
      await tester.pumpAndSettle();
      expect(find.text('Receipt'), findsOneWidget);
      expect(find.text('Reprint'), findsOneWidget);
      expectNoOverflow(tester, 'receipt from home');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('#BBBB2222'), findsOneWidget);

      // Manage tab.
      await tester.tap(_navLabel('Manage'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'manage');
      expect(find.byTooltip('Edit shop details'), findsOneWidget);
      await screenshot(tester, shot, 'shell_manage_${c.name}');

      final manageList = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Theme'), 200,
          scrollable: manageList);
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'manage bottom');
      await screenshot(tester, shot, 'shell_manage_bottom_${c.name}');

      // The Theme row flips light/dark straight away.
      expect(find.text(c.dark ? 'Dark' : 'Light'), findsOneWidget);
      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'theme switch');
      expect(find.text(c.dark ? 'Light' : 'Dark'), findsOneWidget);
      await screenshot(tester, shot, 'shell_theme_switched_${c.name}');
      final brightness =
          Theme.of(tester.element(find.text('Theme'))).brightness;
      expect(brightness, c.dark ? Brightness.light : Brightness.dark);
      HiveDatabase.settingsBox.put('dark_mode', c.dark);
      await tester.pumpAndSettle();

      // Products and Sales tabs have no back button.
      await tester.tap(_navLabel('Products'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'products tab');
      expect(find.text('Cosmo'), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      // Adding a product is in the header, clear of the floating bar.
      final barTop =
          tester.getRect(find.byType(AppNavBar)).top + AppNavBar.scanRise;
      expect(tester.getRect(find.byTooltip('Add product')).bottom,
          lessThanOrEqualTo(barTop));
      await screenshot(tester, shot, 'shell_products_${c.name}');

      await tester.tap(_navLabel('Sales'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'sales tab');
      expect(find.byTooltip('Back'), findsNothing);

      // Android back on a tab returns to Home instead of closing the app.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/home');
      expect(find.text('Recent sales'), findsOneWidget);

      await tester.runAsync(() async {
        await productBloc.close();
        await salesBloc.close();
        await shopBloc.close();
        await printerBloc.close();
        await billingBloc.close();
      });
    });
  }
}
