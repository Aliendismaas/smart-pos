// Stock places, purchase orders and an import against a real server:
//   flutter test test/e2e --dart-define=SYNC_E2E_URL=http://127.0.0.1:8077
// Use a throwaway database: it makes an account.
import 'dart:convert';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/services/table_reader.dart';
import 'package:billing_app/features/inventory/domain/product_import.dart';
import 'package:billing_app/features/inventory/domain/purchase_order.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/sync_harness.dart';

const serverUrl = String.fromEnvironment('SYNC_E2E_URL');

void main() {
  test('inventory tools through the real server', () async {
    SyncService.client = http.Client();
    SyncService.autoSync = false;
    final email = 'stock${DateTime.now().millisecondsSinceEpoch}@example.com';
    final products = ProductRepositoryImpl();
    final a = await TestPhone.create('stock_a');
    final b = await TestPhone.create('stock_b');
    addTearDown(() async {
      await a.destroy();
      await b.destroy();
    });
    Future<void> sync() async {
      final r = await SyncService.performSync();
      expect(r.success, isTrue, reason: r.message);
      expect(SyncService.pendingCount, 0);
    }

    Product named(String name) => HiveDatabase.productBox.values
        .firstWhere((p) => p.name == name)
        .toEntity();

    // A imports 300 products, keeps some in a store and orders more.
    await a.open();
    var r = await SyncService.register(
        serverUrl: serverUrl,
        businessName: 'Stock Duka',
        name: 'Asha',
        email: email,
        password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    final onA = InventoryCubit(products: products);
    final csv = [
      'Jina,Bei,Stoku',
      for (var i = 0; i < 300; i++) 'Bidhaa $i,${1000 + i},${i + 0.5}',
    ].join('\n');
    final result = await onA.importProducts(
        ProductImport.detect(TableReader.read(utf8.encode(csv)))
            .plan(const []));
    expect(result.added, hasLength(300));
    final store = await onA.addPlace('Stoo');
    final item = named('Bidhaa 100');
    await onA.moveStock({item: 60.5}, from: null, to: store);
    final order = PurchaseOrder.create(number: onA.nextOrderNumber, lines: [
      OrderLine(productId: item.id, productName: item.name, quantity: 10),
    ]);
    await onA.saveOrder(order);
    await onA.close();
    await sync();

    // B sees all of it and receives part of the order into the store.
    await b.open();
    r = await SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    expect(HiveDatabase.productBox, hasLength(300));
    final onB = InventoryCubit(products: products);
    expect(onB.state.orders.single, order);
    expect(onB.state.book.quantity(named('Bidhaa 100'), store.id), 60.5);
    expect(onB.state.book.quantity(named('Bidhaa 100'), null), 40);
    await onB.receive(
        lines: [ReceiveLine(named('Bidhaa 100'), 4, 900)],
        place: store,
        orderId: order.id);
    await onB.close();
    await sync();

    await a.open();
    await sync();
    final again = InventoryCubit(products: products);
    addTearDown(again.close);
    expect(named('Bidhaa 100').stock, 104.5);
    expect(again.state.book.quantity(named('Bidhaa 100'), store.id), 64.5);
    expect(again.state.progress(order).status(), OrderStatus.partly);
  }, skip: serverUrl.isEmpty ? 'Set SYNC_E2E_URL to run' : false);
}
