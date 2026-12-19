// Points, rules and promises through the real server code. Runs only when
// SYNC_E2E_URL points at a throwaway server:
//   flutter test test/e2e --dart-define=SYNC_E2E_URL=http://127.0.0.1:8077
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/loyalty/loyalty.dart';
import 'package:billing_app/features/sales/data/repositories/sales_repository_impl.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_points.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/sale_returns.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sync_harness.dart';

const serverUrl = String.fromEnvironment('SYNC_E2E_URL');

void main() {
  late TestPhone a;
  late TestPhone b;

  setUp(() async {
    SyncService.autoSync = false;
    a = await TestPhone.create('loyalty_e2e_a');
    b = await TestPhone.create('loyalty_e2e_b');
  });
  tearDown(() async {
    await a.destroy();
    await b.destroy();
  });

  Future<void> sync() async {
    final r = await SyncService.performSync();
    expect(r.success, isTrue, reason: r.message);
  }

  test('points, rules and a promised day reach the other phone', () async {
    final now = DateTime.now();
    final email = 'loyalty${now.microsecondsSinceEpoch}@example.test';
    final sales = SalesRepositoryImpl();
    final asha = Customer(
        id: 'c-${now.microsecondsSinceEpoch}',
        name: 'Asha',
        createdAt: now,
        promised: DateTime(2027, 1, 5));
    Future<int> balance() async =>
        LoyaltyStore.balanceOf(asha.id, await sales.getAllSales());

    await a.open();
    var r = await SyncService.register(
        serverUrl: serverUrl,
        businessName: 'Duka la pointi',
        name: 'Neema',
        email: email,
        password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    const rules = LoyaltyRules(on: true, spend: 500, value: 5, minimum: 20);
    await CustomerStore().saveCustomer(asha);
    await LoyaltyStore.saveRules(rules);
    await LoyaltyStore.give(asha, 100, note: 'Karibu');
    final sale = SaleTransaction(
      id: 's-${now.microsecondsSinceEpoch}',
      dateTime: now,
      items: const [
        SaleItem(
            productId: 'p1',
            productName: 'Sukari 1kg',
            price: 2500,
            quantity: 2,
            total: 5000),
      ],
      totalAmount: 4800,
      discountAmount: 200,
      paymentMethod: 'Cash',
      customerId: asha.id,
      customerName: asha.name,
      points: const SalePoints(earned: 9, used: 40, value: 200, balance: 69),
    );
    await sales.saveSale(sale);
    expect(await balance(), 69);
    await sync();

    await b.open();
    r = await SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    expect(LoyaltyStore.rules, rules);
    expect(CustomerStore().customers().single.promised, DateTime(2027, 1, 5));
    final onB = (await sales.getAllSales()).single;
    expect(onB.points, sale.points);
    expect(await balance(), 69);
    await sales.saveSale(SaleReturns.build(
        sale: onB,
        quantities: const {0: 2},
        refundMethod: 'Cash',
        all: [onB])!);
    expect(await balance(), 100);
    await sync();

    await a.open();
    await sync();
    expect(await balance(), 100);
  }, skip: serverUrl.isEmpty ? 'Set SYNC_E2E_URL to run' : false);
}
