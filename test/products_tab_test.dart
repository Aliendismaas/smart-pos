import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/pages/product_form_page.dart';
import 'package:billing_app/features/product/presentation/pages/product_list_page.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import 'support/ui_harness.dart';

/// In-memory catalog that behaves like the real repository.
class _Catalog implements ProductRepository, SalesRepository {
  final List<Product> products;

  _Catalog(List<Product> initial) : products = [...initial];

  Product byName(String name) => products.singleWhere((p) => p.name == name);

  @override
  Future<Either<Failure, List<Product>>> getProducts() async =>
      Right([...products]);

  @override
  Future<Either<Failure, void>> addProduct(Product product) async {
    products.add(product);
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> updateProduct(Product product) async {
    products[products.indexWhere((p) => p.id == product.id)] = product;
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> deleteProduct(String id) async {
    products.removeWhere((p) => p.id == id);
    return const Right(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

const _catalog = [
  Product(id: '1', name: 'Nivea Men', barcode: '6001087357005', price: 5000),
  Product(
      id: '2',
      name: 'Afya Drinking Water 250 ml',
      barcode: '6203003251491',
      price: 300,
      category: 'Drinks',
      unit: 'Bottle'),
  Product(
      id: '3',
      name: 'Mchele Kilo 1',
      barcode: '2012345678903',
      price: 3000,
      unit: 'Kg',
      category: 'Food'),
  Product(id: '4', name: 'Cosmo', barcode: '6294015113075', price: 5000000000),
  Product(
      id: '5',
      name: 'Sprite',
      barcode: '5449000000996',
      price: 1000,
      stock: 9,
      trackStock: true,
      category: 'Drinks'),
  Product(
      id: '6',
      name: 'Cocacola',
      barcode: '90338052',
      price: 700,
      stock: 0,
      trackStock: true,
      category: 'Drinks'),
  Product(
      id: '7',
      name: 'Azam Premium Wheat Flour Extra Fine Baking Grade 2kg',
      barcode: '2098765432103',
      price: 125000,
      stock: 3,
      trackStock: true,
      category: 'Food'),
];

/// Scrolls the page's list until [finder] is built and visible, then taps.
/// A tap opens the product's page; holding it offers the form at once.
Future<void> _holdAndEdit(WidgetTester tester, String name) async {
  await tester.scrollUntilVisible(find.text(name), 120,
      scrollable: find.byType(Scrollable).last);
  await tester.pumpAndSettle();
  await tester.longPress(find.text(name));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Edit'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The form field whose label is [label].
Finder _field(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(TextField),
    );

void main() {
  setUpAll(loadAppFonts);

  for (final c in layoutCases) {
    testWidgets('products tab and product form work and fit: ${c.name}',
        (tester) async {
      setScreen(tester, c.size, c.scale);

      final repo = _Catalog(_catalog);
      final products = ProductBloc(
        getProductsUseCase: GetProductsUseCase(repo),
        addProductUseCase: AddProductUseCase(repo),
        updateProductUseCase: UpdateProductUseCase(repo),
        deleteProductUseCase: DeleteProductUseCase(repo),
      )..add(LoadProducts());
      final billing = BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repo),
        saveSaleUseCase: SaveSaleUseCase(repo),
        adjustStockUseCase: AdjustStockUseCase(repo),
      );

      final router = GoRouter(
        initialLocation: '/products',
        routes: [
          GoRoute(
              path: '/products', builder: (_, __) => const ProductListPage()),
          GoRoute(
            path: '/products/add',
            builder: (_, state) =>
                ProductFormPage(initialBarcode: state.extra as String?),
          ),
          GoRoute(
            path: '/products/edit/:id',
            builder: (_, state) =>
                ProductFormPage(product: state.extra as Product),
          ),
          GoRoute(
            path: '/products/labels',
            builder: (_, state) =>
                Scaffold(body: Text('Labels for ${state.extra}')),
          ),
          GoRoute(
            path: '/checkout',
            builder: (_, __) => const Scaffold(body: Text('Cart page')),
          ),
        ],
      );
      final shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: products),
          BlocProvider.value(value: billing),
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
      expectNoOverflow(tester, 'list');

      // ── List ──
      expect(find.text('Products'), findsOneWidget);
      expect(find.text('TZS 300'), findsOneWidget);
      expect(find.text('per bottle'), findsOneWidget);
      expect(find.byTooltip('Needs restock'), findsOneWidget);
      await screenshot(tester, shot, 'products_list_${c.name}');

      // Restock: Cocacola (out) and Azam (3 left).
      await tester.tap(find.byTooltip('Needs restock'));
      await tester.pumpAndSettle();
      expect(find.text('Cocacola'), findsOneWidget);
      expect(find.textContaining('Low · 3 left', findRichText: true),
          findsOneWidget);
      expect(find.text('Sprite'), findsNothing);
      await tester.tap(find.byTooltip('Needs restock'));
      await tester.pumpAndSettle();

      // Search.
      await tester.enterText(find.byType(TextField), 'cos');
      await tester.pumpAndSettle();
      expect(find.text('Cosmo'), findsOneWidget);
      expect(find.text('Sprite'), findsNothing);

      // Hold a product to put it in the cart.
      await tester.longPress(find.text('Cosmo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to cart'));
      await tester.pumpAndSettle();
      expect(billing.state.cartItems.single.product.name, 'Cosmo');
      expect(find.text('Added Cosmo to the cart'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      // Category filter.
      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'category sheet');
      await screenshot(tester, shot, 'products_categories_${c.name}');
      // The sheet is on top, so its row comes last.
      await tester.tap(find.text('Drinks').last);
      await tester.pumpAndSettle();
      expect(find.text('Sprite'), findsOneWidget);
      expect(find.text('Cosmo'), findsNothing);

      // Grid view.
      await tester.tap(find.byTooltip('Grid view'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'grid');
      expect(find.text('Out'), findsOneWidget);
      await screenshot(tester, shot, 'products_grid_${c.name}');
      await tester.tap(find.byTooltip('List view'));
      await tester.pumpAndSettle();

      // Long press: more actions.
      await tester.longPress(find.text('Sprite'));
      await tester.pumpAndSettle();
      expect(find.text('Print label'), findsOneWidget);
      expectNoOverflow(tester, 'actions sheet');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(AppIcons.down));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();

      // ── Edit: price and cost show the profit ──
      await _holdAndEdit(tester, 'Nivea Men');
      expect(find.text('Edit product'), findsOneWidget);
      expectNoOverflow(tester, 'edit form');
      await tester.enterText(_field('Selling price / Piece'), '5,500');
      await tester.enterText(_field('Cost price'), '4000');
      await tester.pumpAndSettle();
      expect(find.text('TZS 1,500'), findsOneWidget);
      expect(find.text('27% of price'), findsOneWidget);
      await screenshot(tester, shot, 'product_edit_${c.name}');

      // More details: wholesale price, sold by the carton of 12, shelf.
      // The form's own list (text fields have scrollables of their own).
      final formList = find
          .descendant(
              of: find.byType(Scaffold).last,
              matching: find.byWidgetPredicate((w) =>
                  w is Scrollable && w.axisDirection == AxisDirection.down))
          .first;
      Future<void> reveal(Finder f) async {
        await tester.scrollUntilVisible(f, 200, scrollable: formList);
        await tester.pumpAndSettle();
      }

      // Earlier messages would cover the small screen's lower half.
      ScaffoldMessenger.of(tester.element(find.text('Edit product')))
          .clearSnackBars();
      await tester.pumpAndSettle();
      // Its own restock level, beside the stock.
      if (find.byKey(const ValueKey('alert-field')).evaluate().isEmpty) {
        await _tap(tester, find.byKey(const ValueKey('track-stock')));
      }
      await reveal(find.byKey(const ValueKey('stock-field')));
      await tester.enterText(find.byKey(const ValueKey('stock-field')), '40');
      await tester.enterText(find.byKey(const ValueKey('alert-field')), '15');
      await reveal(find.byKey(const ValueKey('shelf-field')));
      await tester.enterText(find.byKey(const ValueKey('shelf-field')), 'B2');
      await tester.pumpAndSettle();
      await screenshot(tester, shot, 'product_stock_${c.name}');

      await reveal(find.byKey(const ValueKey('more-prices')));
      await _tap(tester, find.byKey(const ValueKey('more-prices')));
      await reveal(find.byKey(const ValueKey('wholesale-field')));
      await tester.enterText(
          find.byKey(const ValueKey('wholesale-field')), '4,800');
      await reveal(find.byKey(const ValueKey('pack-switch')));
      await _tap(tester, find.byKey(const ValueKey('pack-switch')));
      await reveal(find.byKey(const ValueKey('pack-name-Carton')));
      await _tap(tester, find.byKey(const ValueKey('pack-name-Carton')));
      await reveal(find.byKey(const ValueKey('pack-size-field')));
      await tester.enterText(
          find.byKey(const ValueKey('pack-size-field')), '12');
      await reveal(find.byKey(const ValueKey('more-description')));
      await _tap(tester, find.byKey(const ValueKey('more-description')));
      await reveal(find.byKey(const ValueKey('description-field')));
      await tester.enterText(
          find.byKey(const ValueKey('description-field')), 'Blue tin');
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'more details');
      await screenshot(tester, shot, 'product_more_details_${c.name}');

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(repo.byName('Nivea Men').price, 5500);
      expect(repo.byName('Nivea Men').costPrice, 4000);
      expect(repo.byName('Nivea Men').wholesalePrice, 4800);
      expect(repo.byName('Nivea Men').packName, 'Carton');
      expect(repo.byName('Nivea Men').packSize, 12);
      expect(repo.byName('Nivea Men').packPrice, 0);
      expect(repo.byName('Nivea Men').shelf, 'B2');
      expect(repo.byName('Nivea Men').description, 'Blue tin');
      expect(repo.byName('Nivea Men').stock, 40);
      expect(repo.byName('Nivea Men').reorderLevel, 15);
      expect(find.text('Products'), findsOneWidget);

      // ── Add: validation, unit, new category, in-store code ──
      await tester.tap(find.byTooltip('Add product'));
      await tester.pumpAndSettle();
      expect(find.text('Add product'), findsOneWidget);
      expectNoOverflow(tester, 'add form');
      await screenshot(tester, shot, 'product_add_${c.name}');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a product name'), findsOneWidget);

      ScaffoldMessenger.of(tester.element(find.text('Add product')))
          .clearSnackBars();
      await tester.pumpAndSettle();
      // Saving from the bottom of the form still checks the top, and goes
      // back up to show what is missing.
      await _tap(tester, find.byKey(const ValueKey('more-description')));
      await tester.ensureVisible(
          find.byKey(const ValueKey('description-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Add product'), findsOneWidget);
      final message = tester.getRect(find.text('Enter a product name'));
      expect(message.top,
          greaterThan(tester.getRect(find.text('Add product')).bottom));
      expect(message.bottom, lessThan(tester.getRect(find.text('Save')).top));

      await tester.enterText(find.byType(TextField).first, 'Mchele Super');
      await tester.enterText(_field('Selling price / Piece'), '3,200');
      await _tap(tester, find.bySemanticsLabel('Sold by: Piece'));
      expectNoOverflow(tester, 'units sheet');
      await screenshot(tester, shot, 'product_units_${c.name}');
      await _tap(tester, find.text('Kg'));
      expect(find.text('Selling price / Kg'), findsOneWidget);

      await _tap(tester, find.bySemanticsLabel('Category: None'));
      await tester.tap(find.text('New category'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Rice');
      await tester.pump();
      await tester.tap(find.text('Add category'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Category: Rice'), findsOneWidget);

      await _tap(tester, find.text('Save'));
      final rice = repo.byName('Mchele Super');
      expect(rice.price, 3200);
      expect(rice.unit, 'Kg');
      expect(rice.category, 'Rice');
      expect(rice.barcode, startsWith('20'));
      // Generated code: straight to label printing.
      expect(find.text('Labels for [${rice.id}]'), findsOneWidget);
      router.go('/products');
      await tester.pumpAndSettle();

      // Save & new keeps the form open and empty.
      await tester.tap(find.byTooltip('Add product'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Soda');
      await tester.enterText(_field('Selling price / Piece'), '800');
      await _tap(tester, find.text('Save & new'));
      expect(repo.byName('Soda').price, 800);
      expect(find.text('Add product'), findsOneWidget);
      expect(find.text('Soda'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      // ── Delete from the form ──
      await tester.enterText(find.byType(TextField), 'soda');
      await tester.pumpAndSettle();
      await _holdAndEdit(tester, 'Soda');
      // Earlier messages are still queued (test time stands still); clear
      // them so they don't cover the button.
      ScaffoldMessenger.of(tester.element(find.text('Edit product')))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Delete product'));
      expect(find.text('Delete product?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(repo.products.where((p) => p.name == 'Soda'), isEmpty);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await products.close();
        await billing.close();
      });
    });
  }
}
