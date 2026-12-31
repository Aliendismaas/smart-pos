import 'dart:io';

import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/qty.dart';
import 'package:billing_app/features/billing/domain/entities/cart_item.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/sale_return_service.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';

import 'support/memory_products.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Sales implements SalesRepository, ShopRepository {
  final sales = <SaleTransaction>[];

  @override
  Future<void> saveSale(SaleTransaction transaction) async =>
      sales.add(transaction);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Duka la Asha'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

// Rice by the kilo, with a wholesale price.
const _rice = Product(
  id: 'rice',
  name: 'Rice',
  barcode: '1',
  price: 3000,
  costPrice: 2500,
  stock: 20,
  trackStock: true,
  unit: 'Kg',
  wholesalePrice: 2700,
);

// Soda by the bottle or by the crate of 24.
const _soda = Product(
  id: 'soda',
  name: 'Soda',
  barcode: '2',
  price: 1000,
  costPrice: 700,
  stock: 100,
  trackStock: true,
  unit: 'Bottle',
  wholesalePrice: 900,
  packName: 'Carton',
  packSize: 24,
  packPrice: 22000,
);

// No wholesale price: stays at retail when the cart switches.
const _soap = Product(
    id: 'soap', name: 'Soap', barcode: '3', price: 1500, costPrice: 1000);

BillingBloc _bloc(MemoryProductRepository products, _Sales sales) =>
    BillingBloc(
      getProductByBarcodeUseCase: GetProductByBarcodeUseCase(products),
      saveSaleUseCase: SaveSaleUseCase(sales),
      adjustStockUseCase: AdjustStockUseCase(products),
    );

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  group('quantities', () {
    test('parse, round and read back the way people write them', () {
      expect(parseQty('1.5'), 1.5);
      expect(parseQty('1,5'), 1.5);
      expect(parseQty('1,200'), 1200);
      expect(parseQty(''), isNull);
      expect(roundQty(0.1 + 0.2), 0.3);
      expect(formatQty(1.5), '1.5');
      expect(formatQty(2), '2');
      expect(qtyWithUnit(1.25, 'Kg'), '1.25 Kg');
      expect(qtyWithUnit(3, 'Piece'), '3');
      expect(unitAllowsDecimals('Kg'), isTrue);
      expect(unitAllowsDecimals('Bottle'), isFalse);
    });
  });

  group('selling', () {
    test('1.5 kg takes 1.5 from stock and keeps the unit on the sale',
        () async {
      final products = MemoryProductRepository([_rice]);
      final sales = _Sales();
      final bloc = _bloc(products, sales)
        ..add(const AddProductToCartEvent(_rice))
        ..add(const UpdateQuantityEvent('rice', 1.5))
        ..add(const CompleteSaleEvent());
      await bloc.stream.firstWhere((s) => s.saleCompleted);

      final line = sales.sales.single.items.single;
      expect(line.quantity, 1.5);
      expect(line.unit, 'Kg');
      expect(line.total, 4500);
      expect(line.count, 1);
      expect(products.items['rice']!.stock, 18.5);
      await bloc.close();
    });

    test('selling by amount charges exactly the money typed', () async {
      final products = MemoryProductRepository([_rice]);
      final sales = _Sales();
      final bloc = _bloc(products, sales)
        ..add(const AddProductToCartEvent(_rice))
        // TZS 2,000 of rice at 3,000 a kilo.
        ..add(UpdateQuantityEvent('rice', roundQty(2000 / 3000), amount: 2000));
      await _settle();
      expect(bloc.state.cartItems.single.total, 2000);
      expect(bloc.state.subtotalAmount, 2000);

      bloc.add(const CompleteSaleEvent());
      await bloc.stream.firstWhere((s) => s.saleCompleted);
      expect(sales.sales.single.totalAmount, 2000);
      expect(products.items['rice']!.stock, 19.333);
      await bloc.close();
    });

    test('a carton line takes 24 bottles per carton from stock', () async {
      final products = MemoryProductRepository([_soda]);
      final sales = _Sales();
      final bloc = _bloc(products, sales)
        ..add(const AddProductToCartEvent(_soda))
        ..add(const AddProductToCartEvent(_soda, asPack: true))
        ..add(const AddProductToCartEvent(_soda, asPack: true));
      await _settle();

      final keys = bloc.state.cartItems.map((i) => i.key).toList();
      expect(keys, ['soda', 'soda#pack']);
      final pack = bloc.state.cartItems.last;
      expect(pack.quantity, 2);
      expect(pack.unitName, 'Carton');
      expect(pack.total, 44000);
      expect(bloc.state.subtotalAmount, 45000);

      bloc.add(const CompleteSaleEvent());
      await bloc.stream.firstWhere((s) => s.saleCompleted);
      final items = sales.sales.single.items;
      expect(items.last.perUnit, 24);
      expect(items.last.stockUnits, 48);
      expect(items.last.costPrice, 700 * 24);
      expect(products.items['soda']!.stock, 100 - 1 - 48);
      await bloc.close();
    });

    test('switching a line to cartons merges with an existing carton line',
        () async {
      final bloc = _bloc(MemoryProductRepository([_soda]), _Sales())
        ..add(const AddProductToCartEvent(_soda, asPack: true))
        ..add(const AddProductToCartEvent(_soda))
        ..add(const SetLinePackEvent('soda', true));
      await _settle();
      expect(bloc.state.cartItems, hasLength(1));
      expect(bloc.state.cartItems.single.key, 'soda#pack');
      expect(bloc.state.cartItems.single.quantity, 2);

      bloc.add(const SetLinePackEvent('soda#pack', false));
      await _settle();
      expect(bloc.state.cartItems.single.key, 'soda');
      expect(bloc.state.cartItems.single.quantity, 2);
      await bloc.close();
    });

    test('wholesale prices apply where a product has one', () async {
      final bloc =
          _bloc(MemoryProductRepository([_rice, _soda, _soap]), _Sales())
            ..add(const AddProductToCartEvent(_rice, quantity: 2))
            ..add(const AddProductToCartEvent(_soda, asPack: true))
            ..add(const AddProductToCartEvent(_soap))
            ..add(const SetWholesaleEvent(true));
      await _settle();

      final byKey = {for (final i in bloc.state.cartItems) i.key: i};
      expect(byKey['rice']!.total, 5400);
      expect(byKey['soda#pack']!.total, 900 * 24);
      expect(byKey['soap']!.total, 1500);
      expect(bloc.state.subtotalAmount, 5400 + 21600 + 1500);

      // A product added later follows the cart's mode.
      bloc.add(const AddProductToCartEvent(_soda));
      await _settle();
      expect(bloc.state.cartItems.singleWhere((i) => i.key == 'soda').unitPrice,
          900);

      bloc.add(const SetWholesaleEvent(false));
      await _settle();
      expect(bloc.state.subtotalAmount, 6000 + 22000 + 1500 + 1000);
      await bloc.close();
    });

    test('a line sold by amount keeps its money when the cart turns wholesale',
        () async {
      final bloc = _bloc(MemoryProductRepository([_rice]), _Sales())
        ..add(const AddProductToCartEvent(_rice))
        ..add(UpdateQuantityEvent('rice', roundQty(5400 / 3000), amount: 5400))
        ..add(const SetWholesaleEvent(true));
      await _settle();
      final line = bloc.state.cartItems.single;
      expect(line.total, 5400);
      expect(line.quantity, 2);
      await bloc.close();
    });
  });

  group('returns and storage', () {
    late Directory dir;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('units_packs');
      Hive.init(dir.path);
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      Hive.registerAdapter(SaleItemModelAdapter(), override: true);
    });

    tearDownAll(() async {
      await Hive.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('returning one carton puts 24 bottles back', () async {
      final sale = SaleTransaction(
        id: 'sale-1',
        dateTime: DateTime(2026, 12, 17, 9),
        items: const [
          SaleItem(
              productId: 'soda',
              productName: 'Soda',
              price: 22000,
              quantity: 2,
              total: 44000,
              costPrice: 16800,
              unit: 'Carton',
              perUnit: 24),
        ],
        totalAmount: 44000,
      );
      final products = MemoryProductRepository([_soda.copyWith(stock: 10)]);
      final sales = _Sales()..sales.add(sale);
      final service = SaleReturnService(
          sales: sales, products: products, inventory: InventoryStore());

      final r = await service.record(
          sale: sale,
          quantities: {0: 1},
          refundMethod: 'Cash',
          backInStock: true);
      expect(r.totalAmount, -22000);
      expect(r.items.single.unit, 'Carton');
      expect(products.items['soda']!.stock, 34);
    });

    test('products keep their packs, wholesale and shelf in storage', () async {
      final box = await Hive.openBox<ProductModel>('products_units');
      final soda = _soda.copyWith(
          stock: 12.5, shelf: 'B2', mrp: 1200, description: 'Glass bottle');
      await box.put('soda', ProductModel.fromEntity(soda));
      await box.close();

      final back =
          (await Hive.openBox<ProductModel>('products_units')).get('soda')!;
      expect(back.stock, 12.5);
      expect(back.wholesalePrice, 900);
      expect(back.packName, 'Carton');
      expect(back.packSize, 24);
      expect(back.packPrice, 22000);
      expect(back.shelf, 'B2');
      expect(back.mrp, 1200);
      expect(back.description, 'Glass bottle');
      expect(back.hasPack, isTrue);
    });

    test('sale lines keep decimal quantities and units in storage', () async {
      final box = await Hive.openBox<SaleItemModel>('items_units');
      await box.put(
          'a',
          SaleItemModel.fromEntity(const SaleItem(
              productId: 'rice',
              productName: 'Rice',
              price: 3000,
              quantity: 1.25,
              total: 3750,
              unit: 'Kg')));
      await box.close();
      final back = (await Hive.openBox<SaleItemModel>('items_units')).get('a')!;
      expect(back.quantity, 1.25);
      expect(back.unit, 'Kg');
      expect(back.perUnit, 1);
    });

    test('the sync payload carries the new fields', () {
      final data = productToSync(_soda.copyWith(shelf: 'B2'), stockDelta: -1.5);
      expect(data['stock_delta'], -1.5);
      expect(data['wholesale_price'], 900);
      expect(data['pack_name'], 'Carton');
      expect(data['pack_size'], 24);
      expect(data['pack_price'], 22000);
      expect(data['shelf'], 'B2');
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);

    for (final c in layoutCases) {
      testWidgets('cart sells by carton, wholesale and amount: ${c.name}',
          (tester) async {
        setScreen(tester, c.size, c.scale);
        final products = MemoryProductRepository([_rice, _soda, _soap]);
        final sales = _Sales();
        final billing = _bloc(products, sales)
          ..add(const AddProductToCartEvent(_soda, asPack: true))
          ..add(const AddProductToCartEvent(_rice))
          ..add(const AddProductToCartEvent(_soap));
        final router = GoRouter(
          initialLocation: '/checkout',
          routes: [
            GoRoute(
                path: '/checkout', builder: (_, __) => const CheckoutPage()),
          ],
        );
        final shot = GlobalKey();
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(
                value: ShopBloc(
              getShopUseCase: GetShopUseCase(sales),
              updateShopUseCase: UpdateShopUseCase(sales),
            )..add(LoadShopEvent())),
            BlocProvider.value(
                value: ProductBloc(
              getProductsUseCase: GetProductsUseCase(products),
              addProductUseCase: AddProductUseCase(products),
              updateProductUseCase: UpdateProductUseCase(products),
              deleteProductUseCase: DeleteProductUseCase(products),
            )..add(LoadProducts())),
            BlocProvider.value(
                value: SalesBloc(
              saveSaleUseCase: SaveSaleUseCase(sales),
              getAllSalesUseCase: GetAllSalesUseCase(sales),
            )),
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
        expectNoOverflow(tester, 'cart');

        expect(find.byKey(const ValueKey('price-mode-0')), findsOneWidget);
        expect(find.text('TZS 22,000 / Carton'), findsOneWidget);
        expect(find.text('TZS 3,000 / Kg'), findsOneWidget);
        await screenshot(tester, shot, 'units_cart_${c.name}');

        // Wholesale: the carton becomes 24 × 900, soap stays at retail.
        await tester.tap(find.byKey(const ValueKey('price-mode-1')));
        await tester.pumpAndSettle();
        expect(find.text('TZS 21,600 / Carton · Wholesale'), findsOneWidget);
        expect(find.text('TZS 2,700 / Kg · Wholesale'), findsOneWidget);
        expectNoOverflow(tester, 'wholesale');
        await screenshot(tester, shot, 'units_cart_wholesale_${c.name}');
        await tester.tap(find.byKey(const ValueKey('price-mode-0')));
        await tester.pumpAndSettle();

        // Carton back to bottles.
        await tester.ensureVisible(find.byKey(const ValueKey('pack-soda-0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('pack-soda-0')));
        await tester.pumpAndSettle();
        expect(billing.state.cartItems.first.key, 'soda');

        // TZS 2,000 of rice.
        final riceEdit = find.descendant(
            of: find.byKey(const ValueKey('cart-line-rice')),
            matching: find.byTooltip('Change quantity'));
        await tester.ensureVisible(riceEdit);
        await tester.pumpAndSettle();
        await tester.tap(riceEdit);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('qty-mode-amount')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('qty-field')), '2000');
        await tester.pumpAndSettle();
        expect(find.text('= 0.667 Kg for TZS 2,000'), findsOneWidget);
        expectNoOverflow(tester, 'quantity sheet');
        await screenshot(tester, shot, 'units_amount_sheet_${c.name}');
        await tester.tap(find.text('Update quantity'));
        await tester.pumpAndSettle();

        final rice = billing.state.cartItems
            .singleWhere((CartItem i) => i.key == 'rice');
        expect(rice.quantity, 0.667);
        expect(rice.total, 2000);
        expectNoOverflow(tester, 'after amount');
      });
    }
  });
}
