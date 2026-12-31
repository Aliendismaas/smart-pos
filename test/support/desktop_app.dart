import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/desktop/desktop_frame.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/invoices/data/invoice_service.dart';
import 'package:billing_app/features/invoices/presentation/invoices_cubit.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/settings/domain/repositories/printer_repository.dart';
import 'package:billing_app/features/settings/presentation/bloc/printer_bloc.dart';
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

import 'package:billing_app/features/expenses/domain/entities/expense.dart';

import 'memory_expenses.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

/// Products, sales, the shop and the printer, kept in memory.
class DesktopRepos
    implements
        ProductRepository,
        SalesRepository,
        ShopRepository,
        PrinterRepository {
  final List<Product> products;
  final List<SaleTransaction> sales;

  DesktopRepos(List<Product> products, List<SaleTransaction> sales)
      : products = [...products],
        sales = [...sales];

  @override
  Future<Either<Failure, List<Product>>> getProducts() async =>
      Right([...products]);

  @override
  Future<Either<Failure, Product>> getProductByBarcode(String barcode) async {
    final p = products.where((p) => p.barcode == barcode).firstOrNull;
    return p == null ? const Left(CacheFailure('none')) : Right(p);
  }

  @override
  Future<Either<Failure, void>> addProduct(Product product) async {
    products.add(product);
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> updateProduct(Product product) async {
    final i = products.indexWhere((p) => p.id == product.id);
    if (i >= 0) products[i] = product;
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> deleteProduct(String id) async {
    products.removeWhere((p) => p.id == id);
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> adjustStock(
      String productId, double delta) async {
    final i = products.indexWhere((p) => p.id == productId);
    if (i >= 0) {
      products[i] = products[i].copyWith(stock: products[i].stock + delta);
    }
    return const Right(null);
  }

  @override
  Future<void> saveSale(SaleTransaction transaction) async =>
      sales.add(transaction);

  @override
  Future<List<SaleTransaction>> getAllSales() async => [...sales];

  @override

  SalesQueries get queries => ListSales(() => [...sales]);

  Shop shop = const Shop(
    name: 'PSN Corner Store',
    phoneNumber: '0627 384 328',
    addressLine1: 'Kariakoo, Dar es Salaam',
  );

  @override
  Future<Either<Failure, Shop>> getShop() async => Right(shop);

  @override
  Future<Either<Failure, void>> updateShop(Shop shop) async {
    this.shop = shop;
    return const Right(null);
  }

  @override
  String? getSavedPrinterName() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class GoKey {
  final GoRouter router;
  final GlobalKey shot;
  final DesktopRepos repos;

  GoKey(this.router, this.shot, this.repos);
}

/// The whole app in the computer's frame, as main.dart builds it.
Future<GoKey> pumpDesktopApp(
  WidgetTester tester, {
  required List<Product> products,
  List<SaleTransaction> sales = const [],
  List<Expense> expenses = const [],
  String initialLocation = '/home',
}) async {
  final repos = DesktopRepos(products, sales);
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
  final shot = GlobalKey();
  final appRouter = buildAppRouter(
    initialLocation: initialLocation,
    navigatorKey: GlobalKey<NavigatorState>(),
  );
  await tester.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: productBloc),
      BlocProvider.value(value: salesBloc),
      BlocProvider.value(value: shopBloc),
      BlocProvider.value(value: PrinterBloc(repository: repos)),
      BlocProvider.value(
          value: BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repos),
        saveSaleUseCase: SaveSaleUseCase(repos),
        adjustStockUseCase: AdjustStockUseCase(repos),
      )),
      BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
      BlocProvider(
          create: (_) =>
              memoryExpenseBloc(MemoryExpenseRepository(expenses))),
      BlocProvider(create: (_) => InventoryCubit(products: repos)),
      BlocProvider(
          create: (_) =>
              InvoicesCubit(InvoiceService(sales: repos, products: repos))),
    ],
    child: RepaintBoundary(
      key: shot,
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
          // Same frame as main.dart.
          builder: (context, child) =>
              DesktopFrame(router: appRouter, child: child!),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return GoKey(appRouter, shot, repos);
}
