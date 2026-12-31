// Runs the app's sync against a real Trezora API server:
//   flutter test test/e2e --dart-define=SYNC_E2E_URL=http://127.0.0.1:8077
// Skipped when SYNC_E2E_URL isn't given.
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/data/repositories/sales_repository_impl.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/sync_harness.dart';
import 'package:billing_app/core/db/sale_table.dart';

const serverUrl = String.fromEnvironment('SYNC_E2E_URL');

void main() {
  test('two phones share one shop through the real server', () async {
    SyncService.client = http.Client();
    SyncService.autoSync = false;
    final email = 'e2e${DateTime.now().millisecondsSinceEpoch}@example.com';
    final products = ProductRepositoryImpl();
    final a = await TestPhone.create('e2e_a');
    final b = await TestPhone.create('e2e_b');
    addTearDown(() async {
      await a.destroy();
      await b.destroy();
    });

    // Phone A: set up offline, then create the account.
    await a.open();
    await products.addProduct(const Product(
        id: 'e2e-sugar',
        name: 'Sugar 1kg',
        barcode: '200000000017',
        price: 3500,
        stock: 20,
        unit: 'kg',
        costPrice: 3000));
    await ShopRepositoryImpl().updateShop(
        const Shop(name: 'E2E Duka', lipaNumbers: {'M-Pesa': '5123456'}));
    final juma = Customer.create(name: 'Juma');
    await CustomerStore().saveCustomer(juma);
    final neema =
        StaffMember.create(name: 'Neema', role: StaffRole.cashier, pin: '1234');
    await StaffStore().save(neema);
    var r = await SyncService.register(
        serverUrl: serverUrl,
        businessName: 'E2E Duka',
        name: 'Asha',
        email: email,
        password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    expect(r.message, 'Account created');

    // Phone B signs in and gets everything.
    await b.open();
    r = await SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    expect(HiveDatabase.productBox.get('e2e-sugar')!.stock, 20);
    expect(HiveDatabase.shopBox.get(ShopRepositoryImpl.shopKey)!.lipaNumbers,
        {'M-Pesa': '5123456'});
    expect(CustomerStore().customers().single.name, 'Juma');
    // Staff and their PINs work on the second phone too.
    final there = StaffStore().byId(neema.id)!;
    expect(there.role, StaffRole.cashier);
    expect(there.checkPin('1234'), isTrue);

    // Both phones sell sugar before syncing.
    await products.adjustStock('e2e-sugar', -3);
    await SalesRepositoryImpl().saveSale(SaleTransaction(
      id: 'e2e-sale-b',
      dateTime: DateTime(2026, 12, 13, 15, 30),
      items: const [
        SaleItem(
            productId: 'e2e-sugar',
            productName: 'Sugar 1kg',
            price: 3500,
            quantity: 3,
            total: 10500,
            costPrice: 3000),
      ],
      totalAmount: 10500,
      paymentMethod: 'Pay later',
      customerId: juma.id,
      customerName: 'Juma',
      servedById: neema.id,
      servedByName: 'Neema',
    ));
    await a.open();
    await products.adjustStock('e2e-sugar', -2);
    expect((await SyncService.performSync()).success, isTrue);
    await b.open();
    expect((await SyncService.performSync()).success, isTrue);
    expect(HiveDatabase.productBox.get('e2e-sugar')!.stock, 15);

    // Phone A sees B's sale and the right stock; deletes reach B.
    await a.open();
    expect((await SyncService.performSync()).success, isTrue);
    expect(HiveDatabase.productBox.get('e2e-sugar')!.stock, 15);
    final sale = SaleTable.byId('e2e-sale-b')!;
    expect(sale.customerName, 'Juma');
    expect(sale.servedByName, 'Neema');
    expect(sale.servedById, neema.id);
    expect(sale.items.single.costPrice, 3000);
    expect(sale.dateTime, DateTime(2026, 12, 13, 15, 30));
    await CustomerStore().deleteCustomer(juma.id);
    expect((await SyncService.performSync()).success, isTrue);
    await b.open();
    expect((await SyncService.performSync()).success, isTrue);
    expect(CustomerStore().customers(), isEmpty);

    // Wrong password and signing out.
    await SyncService.disconnect();
    r = await SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'nope');
    expect(r.message, 'Wrong email or password.');
  }, skip: serverUrl.isEmpty ? 'Set SYNC_E2E_URL to run' : false);
}
