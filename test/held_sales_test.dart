import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/features/backup/backup_service.dart';
import 'package:billing_app/features/billing/data/held_sales_store.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/sales/domain/entities/sale_charge.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Sales implements SalesRepository {
  @override
  SalesQueries get queries => ListSales.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _Products implements ProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

const _sugar = Product(
    id: 'sugar',
    name: 'Sugar 1kg',
    barcode: '1001',
    price: 3500,
    unit: 'Kg',
    packName: 'Bag',
    packSize: 25,
    packPrice: 85000);
const _soap = Product(id: 'soap', name: 'Soap', barcode: '1002', price: 1000);

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  late Directory dir;
  late Map<String, Product> shelf;

  BillingBloc open() => BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(_Products()),
        saveSaleUseCase: SaveSaleUseCase(_Sales()),
        adjustStockUseCase: AdjustStockUseCase(_Products()),
        heldSales: HeldSalesStore(product: (id) => shelf[id]),
      );

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('held_sales');
    Hive.init(dir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    shelf = {'sugar': _sugar, 'soap': _soap};
    await HiveDatabase.settingsBox.clear();
  });

  test('a sale on hold is still there after the app was closed', () async {
    final customer = Customer(
        id: 'c1',
        name: 'Mama Asha',
        phone: '0712',
        createdAt: DateTime(2026, 12, 1));
    final first = open();
    first
      ..add(const AddProductToCartEvent(_sugar))
      ..add(const AddProductToCartEvent(_sugar, asPack: true))
      ..add(const AddProductToCartEvent(_soap))
      ..add(const UpdateQuantityEvent('soap', 3))
      ..add(const ApplyDiscountEvent(10))
      ..add(SetCustomerEvent(customer))
      ..add(const SetChargesEvent([SaleCharge('Delivery', 2000)]))
      ..add(HoldCartEvent());
    await _settle();
    final held = first.state.heldCarts.single;
    await first.close();

    // The app is opened again.
    final second = open();
    final back = second.state.heldCarts.single;
    expect(back.id, held.id);
    expect(back.items, held.items);
    expect(back.customer, customer);
    expect(back.discountPercent, 10);
    expect(back.charges, const [SaleCharge('Delivery', 2000)]);
    expect(back.total, held.total);
    expect(back.heldAt, held.heldAt);

    second.add(ResumeHeldCartEvent(back.id));
    await _settle();
    expect(second.state.cartItems, held.items);
    expect(second.state.heldCarts, isEmpty);
    await second.close();

    // Resumed, so no longer kept.
    expect(HiveDatabase.settingsBox.get(HeldSalesStore.key), isNull);
    final third = open();
    expect(third.state.heldCarts, isEmpty);
    await third.close();
  });

  test('a deleted product leaves the held sale; prices are today\'s',
      () async {
    final first = open();
    first
      ..add(const AddProductToCartEvent(_sugar))
      ..add(const AddProductToCartEvent(_soap))
      ..add(HoldCartEvent())
      ..add(const AddProductToCartEvent(_soap))
      ..add(HoldCartEvent());
    await _settle();
    expect(first.state.heldCarts, hasLength(2));
    await first.close();

    shelf = {'sugar': _sugar.copyWith(price: 3800)};
    final second = open();
    // The soap-only sale is gone; the other keeps its sugar line.
    final back = second.state.heldCarts.single;
    expect(back.items.single.product.id, 'sugar');
    expect(back.total, 3800);
    await second.close();
  });

  test('a discarded sale is forgotten', () async {
    final first = open();
    first
      ..add(const AddProductToCartEvent(_soap))
      ..add(HoldCartEvent());
    await _settle();
    first.add(DiscardHeldCartEvent(first.state.heldCarts.single.id));
    await _settle();
    await first.close();
    final second = open();
    expect(second.state.heldCarts, isEmpty);
    await second.close();
  });

  test('held sales stay on this device', () {
    expect(BackupService.keepsOnPhone(HeldSalesStore.key), isTrue);
  });

  test('without storage the till still works', () async {
    await Hive.box(HiveDatabase.settingsBoxName).close();
    addTearDown(() =>
        Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0)));
    final bloc = open();
    bloc
      ..add(const AddProductToCartEvent(_soap))
      ..add(HoldCartEvent());
    await _settle();
    expect(bloc.state.heldCarts, hasLength(1));
    await bloc.close();
  });

}
