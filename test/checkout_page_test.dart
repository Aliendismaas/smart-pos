import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/billing/presentation/widgets/cart_sheets.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Repos implements ProductRepository, SalesRepository, ShopRepository {
  final sales = <SaleTransaction>[];

  @override
  Future<Either<Failure, List<Product>>> getProducts() async =>
      const Right(_products);

  @override
  Future<void> saveSale(SaleTransaction transaction) async =>
      sales.add(transaction);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'PSN Coner Store'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

// No stock tracking, so completing a sale doesn't touch stock.
const _cosmo = Product(id: '1', name: 'Cosmo', barcode: '1', price: 5000000000);
const _nivea = Product(id: '2', name: 'Nivea Men', barcode: '2', price: 5000);
const _flour = Product(
    id: '3',
    name: 'Azam Premium Wheat Flour Extra Fine Baking Grade 2kg',
    barcode: '3',
    price: 3500);
const _products = [_cosmo, _nivea, _flour];

/// Stands in for the scan screen: opens the cart and the held sales.
class _ScanStub extends StatelessWidget {
  const _ScanStub();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Scan stub'),
            TextButton(
              onPressed: () => context.push('/checkout'),
              child: const Text('Open cart'),
            ),
            TextButton(
              onPressed: () async {
                if (await showHeldSalesSheet(context) && context.mounted) {
                  await context.push('/checkout');
                }
              },
              child: const Text('Open held'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _scrollTo(WidgetTester tester, Finder finder,
    {bool up = false}) async {
  await tester.scrollUntilVisible(finder, up ? -200 : 200,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Future<void> _toTop(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, 4000));
  await tester.pumpAndSettle();
}

/// [finder] inside the cart line of the product called [name].
Finder _inLine(String name, Finder finder) => find.descendant(
      of: find
          .ancestor(of: find.text(name), matching: find.byType(SectionCard))
          .first,
      matching: finder,
    );

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  for (final c in layoutCases) {
    testWidgets('cart works and fits: ${c.name}', (tester) async {
      setScreen(tester, c.size, c.scale);

      final repos = _Repos();
      final shopBloc = ShopBloc(
        getShopUseCase: GetShopUseCase(repos),
        updateShopUseCase: UpdateShopUseCase(repos),
      )..add(LoadShopEvent());
      final productBloc = ProductBloc(
        getProductsUseCase: GetProductsUseCase(repos),
        addProductUseCase: AddProductUseCase(repos),
        updateProductUseCase: UpdateProductUseCase(repos),
        deleteProductUseCase: DeleteProductUseCase(repos),
      )..add(LoadProducts());
      final salesBloc = SalesBloc(
        saveSaleUseCase: SaveSaleUseCase(repos),
        getAllSalesUseCase: GetAllSalesUseCase(repos),
      );
      final billing = BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repos),
        saveSaleUseCase: SaveSaleUseCase(repos),
        adjustStockUseCase: AdjustStockUseCase(repos),
      );
      for (final (product, qty) in const [
        (_cosmo, 1),
        (_nivea, 19),
        (_flour, 2),
      ]) {
        billing
          ..add(AddProductToCartEvent(product))
          ..add(UpdateQuantityEvent(product.id, qty.toDouble()));
      }
      billing.add(const ApplyDiscountEvent(10));

      final appRouter = GoRouter(
        initialLocation: '/scan',
        routes: [
          GoRoute(path: '/scan', builder: (_, __) => const _ScanStub()),
          GoRoute(path: '/checkout', builder: (_, __) => const CheckoutPage()),
        ],
      );
      final shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: shopBloc),
          BlocProvider.value(value: productBloc),
          BlocProvider.value(value: salesBloc),
          BlocProvider.value(value: billing),
        ],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            routerConfig: appRouter,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open cart'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'cart top');

      // 5,000,000,000 + 19 × 5,000 + 2 × 3,500 = 5,000,102,000; −10%.
      expect(find.text('Cart'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('TZS 95,000'), findsOneWidget);
      expect(find.text('TZS 5,000 each'), findsOneWidget);
      await screenshot(tester, shot, 'cart_top_${c.name}');
      await _scrollTo(tester, find.text('Subtotal'));
      expect(find.text('TZS 5,000,102,000'), findsOneWidget);
      expect(find.text('−TZS 500,010,200'), findsOneWidget);
      await _scrollTo(tester, find.text('3 lines'));
      expect(find.text('TZS 4,500,091,800'), findsOneWidget);
      expect(find.text('Cash TZS 4,500,091,800 · Save'), findsOneWidget);
      await _toTop(tester);

      // Steppers: Cosmo is at 1, so its minus is disabled.
      await _tap(tester, _inLine('Nivea Men', find.byTooltip('One less')));
      expect(find.text('TZS 90,000'), findsOneWidget);
      await _tap(tester, _inLine('Nivea Men', find.byTooltip('One more')));
      expect(find.text('TZS 95,000'), findsOneWidget);

      // Typing a quantity: flour 2 → 4.
      await _tap(
          tester, _inLine(_flour.name, find.byTooltip('Change quantity')));
      expectNoOverflow(tester, 'quantity sheet');
      await tester.enterText(find.byType(TextField).last, '4');
      await tester.pump();
      await tester.tap(find.text('Update quantity'));
      await tester.pumpAndSettle();
      expect(find.text('TZS 14,000'), findsOneWidget);
      await _scrollTo(tester, find.text('Subtotal'));
      expect(find.text('TZS 5,000,109,000'), findsOneWidget);

      // Discount sheet: remove it.
      await _tap(tester, find.text('Edit discount'));
      expectNoOverflow(tester, 'discount sheet');
      await screenshot(tester, shot, 'cart_discount_${c.name}');
      await tester.tap(find.text('Remove discount'));
      await tester.pumpAndSettle();
      expect(find.text('Add discount'), findsOneWidget);
      expect(find.text('Cash TZS 5,000,109,000 · Save'), findsOneWidget);

      // Cash helper.
      await _tap(tester, find.text('Exact'));
      expect(find.text('Change to give'), findsOneWidget);
      expect(find.text('TZS 0'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '5000100000');
      await tester.pumpAndSettle();
      expect(find.text('Still to pay'), findsOneWidget);
      expect(find.text('TZS 9,000'), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'cart bottom');
      await screenshot(tester, shot, 'cart_bottom_${c.name}');

      // Invoice QR opens in a sheet.
      await tester.tap(find.byTooltip('Invoice QR'));
      await tester.pumpAndSettle();
      expect(find.text('Invoice QR code'), findsOneWidget);
      expectNoOverflow(tester, 'qr sheet');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // Other payment methods hide the cash helper.
      await _tap(tester, find.text('Mobile money'));
      expect(find.text('Cash received'), findsNothing);
      expect(find.text('Mobile money TZS 5,000,109,000 · Save'),
          findsOneWidget);
      await _tap(tester, find.text('Cash'));

      // Remove the flour line with its bin.
      await _toTop(tester);
      await _tap(tester, _inLine(_flour.name, find.byTooltip('Remove item')));
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Cash TZS 5,000,095,000 · Save'), findsOneWidget);

      // Hold: back to scanning with an empty cart.
      await _scrollTo(tester, find.text('Hold'));
      await tester.tap(find.text('Hold'));
      await tester.pumpAndSettle();
      expect(find.text('Scan stub'), findsOneWidget);
      expect(billing.state.cartItems, isEmpty);
      expect(billing.state.heldCarts, hasLength(1));

      // Resume it from the held sales sheet.
      await tester.tap(find.text('Open held'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'held sheet');
      expect(find.text('TZS 5,000,095,000'), findsOneWidget);
      await screenshot(tester, shot, 'cart_held_${c.name}');
      await tester.tap(find.text('Resume sale'));
      await tester.pumpAndSettle();
      expect(find.text('Cart'), findsOneWidget);
      expect(billing.state.heldCarts, isEmpty);

      // Collect records the sale and returns to scanning.
      await tester.tap(find.text('Cash TZS 5,000,095,000 · Save'));
      await tester.pumpAndSettle();
      expect(find.text('Scan stub'), findsOneWidget);
      expect(repos.sales.single.totalAmount, 5000095000);
      expect(repos.sales.single.paymentMethod, 'Cash');
      expect(billing.state.cartItems, isEmpty);

      // Clear cart asks first.
      billing.add(const AddProductToCartEvent(_nivea));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open cart'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Clear cart'));
      await tester.tap(find.text('Clear cart'));
      await tester.pumpAndSettle();
      expect(find.text('Clear the cart?'), findsOneWidget);
      expectNoOverflow(tester, 'clear sheet');
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Scan stub'), findsOneWidget);
      expect(billing.state.cartItems, isEmpty);

      // Let the snack bars time out before tearing down.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await shopBloc.close();
        await productBloc.close();
        await salesBloc.close();
        await billing.close();
      });
    });
  }
}
