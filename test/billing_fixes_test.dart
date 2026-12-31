import 'dart:async';
import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hive/hive.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

// ── Fakes ────────────────────────────────────────────────────────────────────

class FakeSalesRepository implements SalesRepository {
  final saved = <SaleTransaction>[];

  /// When set, saving waits until the test completes it.
  Completer<void>? gate;

  @override
  Future<void> saveSale(SaleTransaction transaction) async {
    if (gate != null) await gate!.future;
    saved.add(transaction);
  }

  @override
  Future<List<SaleTransaction>> getAllSales() async => saved;

  @override

  SalesQueries get queries => ListSales(() => saved);
}

class FakeProductRepository implements ProductRepository {
  final adjustments = <String, double>{};

  @override
  Future<Either<Failure, void>> adjustStock(String productId, double delta) async {
    adjustments[productId] = (adjustments[productId] ?? 0) + delta;
    return const Right(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// How products were stored before `trackStock` existed (5 fields).
class LegacyProduct {
  final String id;
  final int stock;
  LegacyProduct(this.id, this.stock);
}

class LegacyProductAdapter extends TypeAdapter<LegacyProduct> {
  @override
  final int typeId = 0;

  @override
  LegacyProduct read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, LegacyProduct obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write('Legacy ${obj.id}')
      ..writeByte(2)
      ..write('bc-${obj.id}')
      ..writeByte(3)
      ..write(1000.0)
      ..writeByte(4)
      ..write(obj.stock);
  }
}

/// How sale lines were stored before `costPrice` existed (5 fields).
class LegacySaleItem {
  const LegacySaleItem();
}

class LegacySaleItemAdapter extends TypeAdapter<LegacySaleItem> {
  @override
  final int typeId = 3;

  @override
  LegacySaleItem read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, LegacySaleItem obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write('p1')
      ..writeByte(1)
      ..write('Old item')
      ..writeByte(2)
      ..write(900.0)
      ..writeByte(3)
      ..write(2)
      ..writeByte(4)
      ..write(1800.0);
  }
}

/// How sales were stored before `discountAmount` existed (5 fields).
class LegacySale {
  final String id;
  LegacySale(this.id);
}

class LegacySaleAdapter extends TypeAdapter<LegacySale> {
  @override
  final int typeId = 2;

  @override
  LegacySale read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, LegacySale obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(DateTime(2026, 1, 1))
      ..writeByte(2)
      ..write([const LegacySaleItem()])
      ..writeByte(3)
      ..write(1800.0)
      ..writeByte(4)
      ..write('Cash');
  }
}

// ── Helpers ──────────────────────────────────────────────────────────────────

const sugar = Product(
    id: 'sugar', name: 'Sugar', barcode: '111', price: 1000, stock: 5);
const airtime = Product(
    id: 'airtime', name: 'Airtime', barcode: '222', price: 500, trackStock: false);

BillingBloc buildBloc(FakeSalesRepository sales, FakeProductRepository products) {
  return BillingBloc(
    getProductByBarcodeUseCase: GetProductByBarcodeUseCase(products),
    saveSaleUseCase: SaveSaleUseCase(sales),
    adjustStockUseCase: AdjustStockUseCase(products),
  );
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  group('BillingBloc: completing a sale', () {
    test('a double tap on Complete Sale records the sale only once', () async {
      final sales = FakeSalesRepository()..gate = Completer<void>();
      final bloc = buildBloc(sales, FakeProductRepository());

      bloc.add(const AddProductToCartEvent(sugar));
      await settle();
      bloc
        ..add(const CompleteSaleEvent())
        ..add(const CompleteSaleEvent())
        ..add(const CompleteSaleEvent());
      await settle();
      expect(bloc.state.isSaving, isTrue);

      sales.gate!.complete();
      await bloc.stream.firstWhere((s) => s.saleCompleted);
      bloc.add(const CompleteSaleEvent()); // after completion, before clear
      await settle();

      expect(sales.saved, hasLength(1));
      await bloc.close();
    });

    test('the discount is stored on the sale', () async {
      final sales = FakeSalesRepository();
      final bloc = buildBloc(sales, FakeProductRepository());

      final costedSugar = sugar.copyWith(costPrice: 600);
      bloc
        ..add(AddProductToCartEvent(costedSugar))
        ..add(AddProductToCartEvent(costedSugar))
        ..add(const ApplyDiscountEvent(10))
        ..add(const CompleteSaleEvent(paymentMethod: 'Mobile Money'));
      await bloc.stream.firstWhere((s) => s.saleCompleted);

      final sale = sales.saved.single;
      expect(sale.subtotal, 2000);
      expect(sale.discountAmount, 200);
      expect(sale.totalAmount, 1800);
      expect(sale.paymentMethod, 'Mobile Money');
      // The cost at the time of sale is kept for profit reports.
      expect(sale.items.single.costPrice, 600);
      await bloc.close();
    });

    test('stock is reduced only for products that track it', () async {
      final products = FakeProductRepository();
      final bloc = buildBloc(FakeSalesRepository(), products);

      bloc
        ..add(const AddProductToCartEvent(sugar))
        ..add(const AddProductToCartEvent(sugar))
        ..add(const AddProductToCartEvent(airtime))
        ..add(const CompleteSaleEvent());
      await bloc.stream.firstWhere((s) => s.saleCompleted);

      expect(products.adjustments, {'sugar': -2});
      await bloc.close();
    });
  });

  test('a browser prints through its own print window', () async {
    onWeb = true;
    final real = BillingBloc.browserPrint;
    addTearDown(() {
      onWeb = false;
      BillingBloc.browserPrint = real;
    });
    SaleTransaction? printed;
    BillingBloc.browserPrint = (sale, shop) async {
      printed = sale;
      return true;
    };
    final bloc = buildBloc(FakeSalesRepository(), FakeProductRepository());
    bloc
      ..add(const AddProductToCartEvent(sugar))
      ..add(const PrintReceiptEvent(
          shop: Shop(name: 'Duka'), paymentMethod: 'Cash'));
    await settle();
    expect(printed!.totalAmount, 1000);
    expect((bloc.state.isPrinting, bloc.state.error), (false, null));

    // A blocked window is told, and the cart stays.
    BillingBloc.browserPrint = (_, __) => throw StateError('blocked');
    final told = bloc.stream.firstWhere((s) => s.error != null);
    bloc.add(const PrintReceiptEvent(
        shop: Shop(name: 'Duka'), paymentMethod: 'Cash'));
    expect((await told).error, contains('blocked'));
    expect(bloc.state.cartItems, hasLength(1));
    await bloc.close();
  });

  group('BillingBloc: held sales', () {
    test('hold parks the cart; resume swaps it with the current one',
        () async {
      final bloc = buildBloc(FakeSalesRepository(), FakeProductRepository());

      bloc
        ..add(const AddProductToCartEvent(sugar))
        ..add(const ApplyDiscountEvent(10))
        ..add(HoldCartEvent());
      await settle();
      expect(bloc.state.cartItems, isEmpty);
      expect(bloc.state.discountPercent, 0);
      final first = bloc.state.heldCarts.single;
      expect(first.items.single.product, sugar);
      expect(first.total, 900);

      // Serving another customer, then going back to the first one.
      bloc.add(const AddProductToCartEvent(airtime));
      await settle();
      bloc.add(ResumeHeldCartEvent(first.id));
      await settle();
      expect(bloc.state.cartItems.single.product, sugar);
      expect(bloc.state.discountPercent, 10);
      expect(bloc.state.heldCarts.single.items.single.product, airtime);

      // Clearing the cart (e.g. after a sale) keeps other held sales.
      bloc.add(ClearCartEvent());
      await settle();
      expect(bloc.state.heldCarts, hasLength(1));

      bloc.add(DiscardHeldCartEvent(bloc.state.heldCarts.single.id));
      await settle();
      expect(bloc.state.heldCarts, isEmpty);
      await bloc.close();
    });

    test('an empty cart is not held', () async {
      final bloc = buildBloc(FakeSalesRepository(), FakeProductRepository());
      bloc.add(HoldCartEvent());
      await settle();
      expect(bloc.state.heldCarts, isEmpty);
      await bloc.close();
    });
  });

  group('Product stock rules', () {
    test('tracking defaults to the old rule but can be set explicitly', () {
      expect(sugar.trackStock, isTrue);
      expect(const Product(id: 'x', name: 'x', barcode: 'x', price: 1).trackStock,
          isFalse);
      // Sold out but still tracked: out of stock, not "untracked".
      final soldOut = sugar.copyWith(stock: 0);
      expect(soldOut.trackStock, isTrue);
      expect(soldOut.isOutOfStock, isTrue);
      expect(airtime.isOutOfStock, isFalse);
      expect(sugar.copyWith(stock: 3).isLowStock, isTrue);
    });
  });

  group('Top products', () {
    test('revenue reflects the discount actually given', () {
      final state = SalesState(selectedMonth: DateTime(2026), queries: ListSales(() => [
        SaleTransaction(
          id: 'abcdef12-0000',
          dateTime: DateTime(2026),
          items: const [
            SaleItem(
                productId: 'sugar',
                productName: 'Sugar',
                price: 1000,
                quantity: 2,
                total: 2000),
          ],
          totalAmount: 1800,
          discountAmount: 200,
        ),
      ]));
      expect(state.topProducts.single.totalRevenue, closeTo(1800, 0.001));
    });
  });

  group('Hive storage', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('billing_hive_test');
      Hive.init(dir.path);
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('products and sales saved by the old app version still load',
        () async {
      // Write records with the old 5-field layouts.
      Hive.registerAdapter(LegacyProductAdapter(), override: true);
      Hive.registerAdapter(LegacySaleItemAdapter(), override: true);
      Hive.registerAdapter(LegacySaleAdapter(), override: true);
      final oldProducts = await Hive.openBox('products');
      await oldProducts.put('a', LegacyProduct('a', 7));
      await oldProducts.put('b', LegacyProduct('b', 0));
      final oldSales = await Hive.openBox('sales');
      await oldSales.put('s1', LegacySale('s1'));
      await Hive.close();

      // Read them back with the new adapters.
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      Hive.registerAdapter(SaleItemModelAdapter(), override: true);
      Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
      final products = await Hive.openBox<ProductModel>('products');
      expect(products.get('a')!.trackStock, isTrue);
      expect(products.get('a')!.stock, 7);
      expect(products.get('b')!.trackStock, isFalse);
      // Fields added later take their defaults.
      expect(products.get('a')!.unit, 'Piece');
      expect(products.get('a')!.costPrice, 0);
      expect(products.get('a')!.category, '');
      expect(products.get('a')!.imagePath, isNull);

      final sales = await Hive.openBox<SaleTransactionModel>('sales');
      expect(sales.get('s1')!.discountAmount, 0);
      expect(sales.get('s1')!.totalAmount, 1800);
      final line = sales.get('s1')!.items.single;
      expect(line.productName, 'Old item');
      expect(line.total, 1800);
      // Old lines have no cost: "unknown".
      expect(line.costPrice, 0);
      // Sales from before customers existed have none.
      expect(sales.get('s1')!.customerId, isNull);
      expect(sales.get('s1')!.customerName, isNull);
      expect(sales.get('s1')!.isPayLater, isFalse);
    });

    test('pay later sales keep their customer', () async {
      Hive.registerAdapter(SaleItemModelAdapter(), override: true);
      Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
      var box = await Hive.openBox<SaleTransactionModel>('sales');
      await box.put(
          'c1',
          SaleTransactionModel.fromEntity(SaleTransaction(
            id: 'c1',
            dateTime: DateTime(2026, 12, 10, 9),
            items: const [],
            totalAmount: 7000,
            paymentMethod: SaleTransaction.payLater,
            customerId: 'cust-1',
            customerName: 'Mama Asha',
          )));
      await Hive.close();
      box = await Hive.openBox<SaleTransactionModel>('sales');
      final back = box.get('c1')!;
      expect(back.isPayLater, isTrue);
      expect(back.customerId, 'cust-1');
      expect(back.customerName, 'Mama Asha');
      expect(back.totalAmount, 7000);
    });

    test('unit, cost price, category and photo are stored', () async {
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      var box = await Hive.openBox<ProductModel>('products');
      await box.put(
          'rice',
          ProductModel.fromEntity(const Product(
            id: 'rice',
            name: 'Rice',
            barcode: '9',
            price: 3200,
            unit: 'Kg',
            costPrice: 2600,
            category: 'Food',
            imagePath: '/photos/rice.jpg',
          )));
      await Hive.close();

      box = await Hive.openBox<ProductModel>('products');
      final rice = box.get('rice')!;
      expect(rice.unit, 'Kg');
      expect(rice.costPrice, 2600);
      expect(rice.category, 'Food');
      expect(rice.imagePath, '/photos/rice.jpg');
      expect(rice.unitProfit, 600);
    });

    test('adjustStock keeps edits made while the item was in the cart',
        () async {
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      final box =
          await Hive.openBox<ProductModel>(HiveDatabase.productBoxName);
      await Hive.openBox(HiveDatabase.syncQueueBoxName);
      // Signed in to an account, so changes are queued for the server.
      final settings = await Hive.openBox(HiveDatabase.settingsBoxName);
      await settings.put('sync_auth_token', 'test');
      SyncService.autoSync = false;

      // Price edited after the product was scanned into the cart.
      await box.put('sugar',
          ProductModel.fromEntity(sugar.copyWith(price: 1200, name: 'Sugar 1kg')));

      await ProductRepositoryImpl().adjustStock('sugar', -2);

      final stored = box.get('sugar')!;
      expect(stored.stock, 3);
      expect(stored.price, 1200);
      expect(stored.name, 'Sugar 1kg');

      // Never goes below zero; untracked products are left alone.
      await ProductRepositoryImpl().adjustStock('sugar', -10);
      expect(box.get('sugar')!.stock, 0);
      await box.put('airtime', ProductModel.fromEntity(airtime));
      await ProductRepositoryImpl().adjustStock('airtime', -1);
      expect(box.get('airtime')!.stock, 0);
      // Stock is sent as changes (the server owns the total).
      expect([
        for (final op in HiveDatabase.syncQueueBox.values)
          (op as Map)['data']['stock_delta']
      ], [-2, -3]);
      await settings.delete('sync_auth_token');
    });
  });
}
