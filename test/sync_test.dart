import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/sync/photo_sync.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/presentation/product_catalog.dart';
import 'package:billing_app/features/sales/data/repositories/sales_repository_impl.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sync_harness.dart';
import 'package:billing_app/core/db/sale_table.dart';

const url = 'http://pos.test';

void main() {
  late FakeSyncServer server;
  late TestPhone a;
  late TestPhone b;
  final products = ProductRepositoryImpl();

  setUp(() async {
    server = FakeSyncServer();
    SyncService.client = server.client;
    SyncService.autoSync = false;
    a = await TestPhone.create('a');
    b = await TestPhone.create('b');
    await a.open();
  });

  tearDown(() async {
    await a.destroy();
    await b.destroy();
  });

  Product sugar({int stock = 10}) => Product(
        id: 'p1',
        name: 'Sugar 1kg',
        barcode: '200000000001',
        price: 3500,
        stock: stock.toDouble(),
        unit: 'kg',
        costPrice: 3000,
        category: 'Groceries',
        imagePath: '/phone-a/sugar.jpg',
      );

  Future<void> register() async {
    final r = await SyncService.register(
      serverUrl: '$url/',
      businessName: 'Duka la Asha',
      name: 'Asha',
      email: 'asha@example.com',
      password: 'secret12',
    );
    expect(r.success, isTrue, reason: r.message);
  }

  Future<void> signIn() async {
    final r = await SyncService.connect(
        serverUrl: url, email: 'asha@example.com', password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
  }

  Future<void> fillPhoneA() async {
    await products.addProduct(sugar());
    await ShopRepositoryImpl().updateShop(const Shop(
      name: 'Duka la Asha',
      phoneNumber: '0712 345 678',
      lipaNumbers: {'M-Pesa': '5123456'},
      vatRegistered: true,
      tin: '123456789',
    ));
    final customer = Customer.create(name: 'Mama Juma');
    await CustomerStore().saveCustomer(customer);
    await CustomerStore().savePayment(DebtPayment.create(
        customerId: customer.id, amount: 5000, method: 'Cash'));
    await InventoryStore().saveSupplier(Supplier.create('Bakhresa'));
    await InventoryStore().saveMove(StockMove.create(
        productId: 'p1',
        productName: 'Sugar 1kg',
        kind: StockMoveKind.received,
        quantity: 10,
        unitCost: 3000));
    await DayBookStore().save(DayRecord(
        day: DateTime(2026, 12, 13),
        openingFloat: 20000,
        noteCounts: {
          1000: 3,
        }));
    await ProductCatalogPrefs.addCategory('Groceries');
    await SalesRepositoryImpl().saveSale(SaleTransaction(
      id: 's1',
      dateTime: DateTime(2026, 12, 13, 10, 15),
      items: const [
        SaleItem(
            productId: 'p1',
            productName: 'Sugar 1kg',
            price: 3500,
            quantity: 2,
            total: 7000,
            costPrice: 3000),
      ],
      totalAmount: 7000,
      paymentMethod: 'Pay later',
      customerId: customer.id,
      customerName: 'Mama Juma',
    ));
    await ExpenseRepositoryImpl().saveExpense(Expense(
      id: 'e1',
      title: 'Rent',
      description: '',
      amount: 200000,
      dateTime: DateTime(2026, 12, 1),
      category: 'Rent',
      type: 'recurring',
      frequency: 'monthly',
      paidBy: 'Mobile Money',
      fromDrawer: false,
      photoPath: '/phone-a/rent.jpg',
    ));
  }

  test('nothing is queued while signed out', () async {
    await fillPhoneA();
    expect(SyncService.pendingCount, 0);
    expect((await SyncService.performSync()).success, isFalse);
    expect(server.requests, isEmpty);
  });

  test('the online server is used, never an address saved by older builds',
      () async {
    expect(SyncService.defaultServerUrl, SyncService.onlineServer);
    expect(SyncService.onlineServer, 'https://api.trezorapos.co.tz');
    await HiveDatabase.settingsBox
        .put('sync_server_url', 'http://192.168.1.20:8000');
    expect(SyncService.serverUrl, SyncService.onlineServer);
  });

  test('creating an account uploads everything on the phone', () async {
    await fillPhoneA();
    await register();

    expect(SyncService.isConnected, isTrue);
    expect(SyncService.businessName, 'Duka la Asha');
    expect(SyncService.serverUrl, url, reason: 'trailing slash removed');
    expect(SyncService.pendingCount, 0);
    expect(SyncService.lastSynced, isNotNull);

    const mail = 'asha@example.com';
    final product = server.row(mail, 'products', 'p1')!;
    expect(product['stock'], 10);
    expect(product['unit'], 'kg');
    expect(product.containsKey('image_path'), isFalse, reason: 'photos stay');
    expect(server.row(mail, 'shop', 'main')!['lipa_numbers'],
        {'M-Pesa': '5123456'});
    expect(server.row(mail, 'sales', 's1')!['items'], hasLength(1));
    expect(server.row(mail, 'expenses', 'e1')!['paid_by'], 'Mobile Money');
    expect(server.row(mail, 'day_book', '2026-12-13')!['float'], 20000);
    expect(server.row(mail, 'settings', 'product_categories')!['values'],
        ['Groceries']);
    final kinds = server.rows(mail).values.map((r) => r['collection']).toSet();
    expect(
        kinds,
        containsAll(
            ['customers', 'debt_payments', 'suppliers', 'stock_moves']));
  });

  test('a second phone gets the shop and adds its own data', () async {
    await fillPhoneA();
    await register();

    await b.open();
    await products.addProduct(const Product(
        id: 'p2', name: 'Soda', barcode: '', price: 1000, stock: 24));
    await ProductCatalogPrefs.addCategory('Drinks');
    await ShopRepositoryImpl().updateShop(const Shop(name: 'Set up on B'));
    server.pullLimit = 3; // several pages
    await signIn();

    // Phone B now has phone A's data; the account's shop details win.
    expect(HiveDatabase.productBox.get('p1')!.stock, 10);
    expect(HiveDatabase.productBox.get('p1')!.imagePath, isNull);
    expect(HiveDatabase.productBox.get('p2'), isNotNull);
    expect(SaleTable.byId('s1')!.customerName, 'Mama Juma');
    expect(HiveDatabase.expensesBox.get('e1')!.amount, 200000);
    expect(HiveDatabase.shopBox.get(ShopRepositoryImpl.shopKey)!.name,
        'Duka la Asha');
    expect(
        HiveDatabase.shopBox.get(ShopRepositoryImpl.shopKey)!.tin, '123456789');
    expect(CustomerStore().customers().single.name, 'Mama Juma');
    expect(CustomerStore().payments().single.amount, 5000);
    expect(InventoryStore().suppliers().single.name, 'Bakhresa');
    expect(DayBookStore().load(DateTime(2026, 12, 13)).noteCounts, {1000: 3});
    expect(ProductCatalogPrefs.categories(const []),
        containsAll(['Groceries', 'Drinks']));

    // ...and the account got phone B's own product and category.
    const mail = 'asha@example.com';
    expect(server.row(mail, 'products', 'p2')!['stock'], 24);
    expect(server.row(mail, 'settings', 'product_categories')!['values'],
        ['Groceries', 'Drinks']);
    expect(server.row(mail, 'shop', 'main')!['name'], 'Duka la Asha');

    // Phone A picks up phone B's product on its next sync.
    await a.open();
    await SyncService.performSync();
    expect(HiveDatabase.productBox.get('p2')!.name, 'Soda');
    expect(HiveDatabase.productBox.get('p1')!.imagePath, '/phone-a/sugar.jpg');
  });

  test('stock sold on two phones counts on both', () async {
    await products.addProduct(sugar());
    await register();
    await b.open();
    await signIn();

    await a.open();
    await products.adjustStock('p1', -2); // sold 2 on phone A
    await b.open();
    await products.adjustStock('p1', -3); // sold 3 on phone B, offline
    final edited = HiveDatabase.productBox.get('p1')!;
    await products.updateProduct(edited.copyWith(price: 3600, stock: 12));

    await a.open();
    await SyncService.performSync();
    await b.open();
    await SyncService.performSync();
    await a.open();
    await SyncService.performSync();

    // 10 - 2 - 3 + 5 (phone B counted 12 where it had 7).
    expect(server.row('asha@example.com', 'products', 'p1')!['stock'], 10);
    expect(HiveDatabase.productBox.get('p1')!.stock, 10);
    expect(HiveDatabase.productBox.get('p1')!.price, 3600);
  });

  test('a product added and sold before syncing arrives right', () async {
    await register();
    await products.addProduct(sugar(stock: 5));
    await products.adjustStock('p1', -1);
    await products.adjustStock('p1', -1);
    final ops = [
      for (final op in HiveDatabase.syncQueueBox.values)
        if ((op as Map)['table'] == 'products') op['data']
    ];
    expect([for (final o in ops) o['stock_delta']], [null, -1, -1]);
    await SyncService.performSync();
    expect(server.row('asha@example.com', 'products', 'p1')!['stock'], 3);
  });

  test('decimal stock and pack details reach the other phone', () async {
    await products.addProduct(sugar().copyWith(
        stock: 10.5,
        unit: 'Kg',
        wholesalePrice: 3200,
        packName: 'Sack',
        packSize: 25,
        packPrice: 80000,
        shelf: 'B2',
        description: 'White sugar'));
    await register();
    await products.adjustStock('p1', -1.25);
    await SyncService.performSync();
    expect(server.row('asha@example.com', 'products', 'p1')!['stock'], 9.25);

    await b.open();
    await signIn();
    final p = HiveDatabase.productBox.get('p1')!;
    expect(p.stock, 9.25);
    expect(p.wholesalePrice, 3200);
    expect(p.packName, 'Sack');
    expect(p.packSize, 25);
    expect(p.packPrice, 80000);
    expect(p.shelf, 'B2');
    expect(p.description, 'White sugar');
  });

  group('product photos', () {
    late Directory photos;

    // Tiny files that start like real JPEG / PNG files.
    Future<String> photo(String name, {bool png = false}) async {
      final file = File('${photos.path}/$name');
      await file.create(recursive: true);
      await file.writeAsBytes(Uint8List.fromList([
        ...(png ? [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] : [0xFF, 0xD8, 0xFF, 0xE0]),
        ...name.codeUnits,
      ]));
      return file.path;
    }

    setUp(() async {
      photos = await Directory.systemTemp.createTemp('photos');
      // Each phone saves downloads in its own folder.
      PhotoSync.directory = () async =>
          Directory('${TestPhone.current!.dir.path}/product_photos');
    });

    tearDown(() async {
      if (photos.existsSync()) photos.deleteSync(recursive: true);
    });

    test('a photo reaches the other phone once', () async {
      await register();
      final path = await photo('sugar.jpg');
      await products.addProduct(sugar().copyWith(imagePath: path));
      final named = HiveDatabase.productBox.get('p1')!.photoId!;
      expect(named, matches(RegExp(r'^[a-f0-9]{64}\.jpg$')));
      await SyncService.performSync();
      expect(server.photosOf('asha@example.com').keys, [named]);
      expect(server.row('asha@example.com', 'products', 'p1')!['photo'], named);

      // Phone B gets the product, then its photo.
      await b.open();
      await signIn();
      final p = HiveDatabase.productBox.get('p1')!;
      expect(p.photoId, named);
      expect(p.imagePath, isNotNull);
      expect(File(p.imagePath!).readAsBytesSync(), File(path).readAsBytesSync());

      // Nothing is sent or fetched again.
      final uploads = server.photoUploads.length;
      final gets = server.requests.where((r) => r.method == 'GET' && r.url.path.startsWith('/api/photos/')).length;
      await SyncService.performSync();
      await a.open();
      await SyncService.performSync();
      expect(server.photoUploads.length, uploads);
      expect(server.requests.where((r) => r.method == 'GET' && r.url.path.startsWith('/api/photos/')).length, gets);
    });

    test('photos taken before syncing photos are sent too', () async {
      final path = await photo('old.png', png: true);
      // Saved by the older app: a photo with no name.
      await HiveDatabase.productBox.put(
          'p1', ProductModel.fromEntity(sugar().copyWith(imagePath: path)));
      expect(HiveDatabase.productBox.get('p1')!.photoId, isNull);
      await register();
      await SyncService.performSync();

      final named = HiveDatabase.productBox.get('p1')!.photoId!;
      expect(named, endsWith('.png'));
      expect(server.photosOf('asha@example.com').keys, [named]);
      expect(server.row('asha@example.com', 'products', 'p1')!['photo'], named);
    });

    test('a changed or removed photo changes on the other phone', () async {
      await register();
      await products.addProduct(
          sugar().copyWith(imagePath: await photo('first.jpg')));
      await SyncService.performSync();
      await b.open();
      await signIn();
      final firstOnB = HiveDatabase.productBox.get('p1')!.imagePath!;

      await a.open();
      final second = await photo('second.jpg');
      await products.updateProduct(
          HiveDatabase.productBox.get('p1')!.copyWith(imagePath: second));
      final secondName = HiveDatabase.productBox.get('p1')!.photoId;
      await SyncService.performSync();

      await b.open();
      await SyncService.performSync();
      final onB = HiveDatabase.productBox.get('p1')!;
      expect(onB.photoId, secondName);
      expect(File(onB.imagePath!).readAsBytesSync(), File(second).readAsBytesSync());
      expect(File(firstOnB).existsSync(), isFalse, reason: 'old photo removed');

      await a.open();
      await products.updateProduct(
          HiveDatabase.productBox.get('p1')!.copyWith(clearImage: true));
      await SyncService.performSync();
      await b.open();
      await SyncService.performSync();
      expect(HiveDatabase.productBox.get('p1')!.photoId, isNull);
      expect(HiveDatabase.productBox.get('p1')!.imagePath, isNull);
    });
  });

  test('deletes reach the other phone', () async {
    await fillPhoneA();
    await register();
    await b.open();
    await signIn();
    expect(HiveDatabase.productBox.get('p1'), isNotNull);

    await a.open();
    await products.deleteProduct('p1');
    await ExpenseRepositoryImpl().deleteExpense('e1');
    final customer = CustomerStore().customers().single;
    await CustomerStore().deleteCustomer(customer.id);
    await SyncService.performSync();

    await b.open();
    await SyncService.performSync();
    expect(HiveDatabase.productBox.get('p1'), isNull);
    expect(HiveDatabase.expensesBox.get('e1'), isNull);
    expect(CustomerStore().customers(), isEmpty);
  });

  test('offline changes wait and go later', () async {
    await register();
    server.offline = true;
    await products.addProduct(sugar());
    final r = await SyncService.performSync();
    expect(r.success, isFalse);
    expect(r.message, contains('kept'));
    expect(SyncService.unsentChanges, 1);
    expect(SyncService.busy.value, isFalse);

    server.offline = false;
    expect((await SyncService.performSync()).success, isTrue);
    expect(SyncService.pendingCount, 0);
    expect(server.row('asha@example.com', 'products', 'p1'), isNotNull);
  });

  test('a change the server rejects does not block the others', () async {
    await register();
    await products.addProduct(sugar());
    await products.addProduct(const Product(
        id: 'p2', name: 'Soda', barcode: '', price: 1000, stock: 1));
    final first = HiveDatabase.syncQueueBox.values.first as Map;
    server.rejectIds.add('${first['id']}');
    expect((await SyncService.performSync()).success, isTrue);
    expect(SyncService.pendingCount, 0);
    expect(server.row('asha@example.com', 'products', 'p1'), isNull);
    expect(server.row('asha@example.com', 'products', 'p2'), isNotNull);
  });

  test('sign-in errors are shown in plain words', () async {
    var r = await SyncService.connect(
        serverUrl: url, email: 'nobody@example.com', password: 'x');
    expect(r.success, isFalse);
    expect(r.message, 'Wrong email or password.');

    await register();
    await SyncService.disconnect();
    r = await SyncService.register(
        serverUrl: url,
        businessName: 'Again',
        name: 'Asha',
        email: 'asha@example.com',
        password: 'secret12');
    expect(r.message,
        'An account with this email already exists. Sign in instead.');

    server.offline = true;
    r = await SyncService.connect(
        serverUrl: url, email: 'asha@example.com', password: 'secret12');
    expect(r.message, contains("Can't reach the server"));
    expect(SyncService.isConnected, isFalse);
  });

  test('signing out keeps the data and stops queueing', () async {
    await fillPhoneA();
    await register();
    await SyncService.disconnect();
    expect(SyncService.isConnected, isFalse);
    expect(HiveDatabase.productBox.get('p1'), isNotNull);
    await products.adjustStock('p1', -1);
    expect(SyncService.pendingCount, 0);
    expect(server.requests.last.url.path, '/api/logout');
  });

  test('an expired session signs the phone out', () async {
    await register();
    server.accounts.clear();
    final r = await SyncService.performSync();
    expect(r.success, isFalse);
    expect(r.message, contains('signed out'));
    expect(SyncService.isConnected, isFalse);
  });

  test('Continue with Google: new shop, then signing in again', () async {
    await fillPhoneA();
    const token = 'google|g1|Asha@Gmail.com|Asha Mushi';
    var r = await SyncService.signInWithGoogle(serverUrl: url, idToken: token);
    expect(r.success, isFalse);
    expect(r.needsBusinessName, isTrue);
    expect(r.googleEmail, 'asha@gmail.com');
    expect(r.googleName, 'Asha Mushi');
    expect(SyncService.isConnected, isFalse, reason: 'nothing made yet');

    r = await SyncService.signInWithGoogle(
        serverUrl: url, idToken: token, businessName: 'Duka la Asha');
    expect(r.success, isTrue, reason: r.message);
    expect(r.message, 'Account created');
    expect(SyncService.businessName, 'Duka la Asha');
    expect(SyncService.usesGoogle, isTrue);
    expect(SyncService.hasPassword, isFalse);
    expect(SyncService.userPhoto, isNotNull, reason: 'kept for offline');
    expect(server.photoRequests,
        ['https://lh3.googleusercontent.com/a/g1=s256-c'],
        reason: 'a bigger size than Google\'s default');
    expect(server.row('asha@gmail.com', 'products', 'p1'), isNotNull,
        reason: 'the phone\'s data is uploaded like any new account');

    await SyncService.disconnect();
    expect(SyncService.usesGoogle, isFalse);
    expect(SyncService.userPhoto, isNull);
    r = await SyncService.signInWithGoogle(serverUrl: url, idToken: token);
    expect(r.message, 'Signed in');
    expect(SyncService.userPhoto, isNotNull);
    expect(SyncService.isConnected, isTrue);

    r = await SyncService.signInWithGoogle(
        serverUrl: url, idToken: 'forged');
    expect(r.message, 'Google sign-in failed. Try again.');
  });

  test('Google joins an account made with a password', () async {
    await register();
    await SyncService.disconnect();
    final r = await SyncService.signInWithGoogle(
        serverUrl: url, idToken: 'google|g1|asha@example.com|Asha');
    expect(r.message, 'Signed in');
    expect(SyncService.businessName, 'Duka la Asha');
    expect(SyncService.usesGoogle, isTrue);
    expect(SyncService.hasPassword, isTrue);
  });

  test('owner PIN reset checks it is the same Google account', () async {
    await SyncService.signInWithGoogle(
        serverUrl: url,
        idToken: 'google|g1|asha@gmail.com|Asha',
        businessName: 'Duka');
    expect(
        (await SyncService.verifyGoogle('google|g1|asha@gmail.com|Asha'))
            .success,
        isTrue);
    final other =
        await SyncService.verifyGoogle('google|g2|baraka@gmail.com|Baraka');
    expect(other.success, isFalse);
    expect(other.message, "That Google account isn't the owner of this shop.");
    expect(SyncService.isConnected, isTrue, reason: 'still signed in');
  });
}
