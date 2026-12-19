// One owner with two businesses through the real server code. Runs only when
// SYNC_E2E_URL points at a throwaway server:
//   flutter test test/e2e --dart-define=SYNC_E2E_URL=http://127.0.0.1:8077
import 'package:billing_app/core/data/businesses.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/safety/phone_wipe.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/subscription/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sync_harness.dart';

const serverUrl = String.fromEnvironment('SYNC_E2E_URL');

void main() {
  late TestPhone a;
  late TestPhone b;

  setUp(() async {
    SyncService.autoSync = false;
    a = await TestPhone.create('businesses_e2e_a');
    b = await TestPhone.create('businesses_e2e_b');
  });
  tearDown(() async {
    await a.destroy();
    await b.destroy();
  });

  final products = ProductRepositoryImpl();
  final shops = ShopRepositoryImpl();

  Future<void> add(String name) => products.addProduct(
      Product(id: 'p1', name: name, barcode: '1', price: 1000, stock: 5));
  List<String> names() =>
      [for (final p in HiveDatabase.productBox.values) p.name];
  Future<void> sync() async {
    final r = await SyncService.performSync();
    expect(r.success, isTrue, reason: r.message);
  }

  Future<void> switchTo(String name) async {
    final to = Businesses.others.firstWhere((b) => b.name == name);
    expect(await Businesses.open(to.key, name: to.name), isTrue);
  }

  test('two businesses stay apart on two phones, and one can go', () async {
    final email = 'biz${DateTime.now().microsecondsSinceEpoch}@example.test';
    await a.open();
    var r = await SyncService.register(
        serverUrl: serverUrl,
        businessName: 'Duka la Asha',
        name: 'Asha',
        email: email,
        password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    final firstCode = SubscriptionStore.current.value!.shopCode;
    await add('Sukari');

    // A second business, with its own code and trial.
    r = await SyncService.addBusiness(
        name: 'Asha Salon',
        prepare: () => shops.updateShop(const Shop(name: 'Asha Salon')));
    expect(r.success, isTrue, reason: r.message);
    expect(names(), isEmpty);
    final salon = SubscriptionStore.current.value!;
    expect(salon.shopCode, isNot(firstCode));
    expect(SubscriptionStore.status, SubStatus.trial);
    await add('Shampoo');
    await sync();
    final same = await SyncService.addBusiness(name: 'asha salon');
    expect(same.success, isFalse);
    expect(same.message, contains('already have a business'));

    // Renaming it in the app renames it in the owner's list.
    await shops.updateShop(const Shop(name: 'Asha Beauty'));
    await sync();
    var listed = await SyncService.businesses();
    expect([for (final o in listed.list) o.name],
        ['Duka la Asha', 'Asha Beauty']);
    expect(listed.list.last.status, 'trial');

    // Another phone is asked which one, then gets the other too.
    await b.open();
    r = await SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'secret12');
    expect(r.choices.length, 2, reason: r.message);
    r = await SyncService.connect(
        serverUrl: serverUrl,
        email: email,
        password: 'secret12',
        businessId: r.choices.first.id);
    expect(r.success, isTrue, reason: r.message);
    expect(names(), ['Sukari']);
    r = await SyncService.openBusiness(listed.list.last.id);
    expect(r.success, isTrue, reason: r.message);
    expect(names(), ['Shampoo']);
    expect((await SyncService.phones()).phones.length, 2);

    // Deleting the first one, which the owner signed up with, leaves the
    // other working on both phones.
    await switchTo('Duka la Asha');
    r = await SyncService.closeAccount(password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    await wipePhone();
    await Businesses.open(Businesses.others.single.key,
        name: 'Asha Beauty', forget: true);
    await sync();
    expect(names(), ['Shampoo']);
    listed = await SyncService.businesses();
    expect(listed.list.first.deleteAfter, isNotNull);

    await a.open();
    await sync();
    await switchTo('Duka la Asha');
    expect((await SyncService.performSync()).success, isFalse);
    expect(SyncService.isPaused, isTrue, reason: 'signed out everywhere');
    // Kept after all: signing in brings it back, to the same data.
    r = await SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'secret12');
    expect(r.deletionCancelled, isTrue, reason: r.message);
    expect(SyncService.businessName, 'Duka la Asha');
    expect(names(), ['Sukari']);
  }, skip: serverUrl.isEmpty ? 'needs SYNC_E2E_URL' : false);
}
