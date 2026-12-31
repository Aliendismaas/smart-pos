import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/businesses.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/services/xlsx.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/account/delete_account.dart';
import 'package:billing_app/features/account/phones_section.dart';
import 'package:billing_app/features/backup/backup_service.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/invoices/data/invoice_store.dart';
import 'package:billing_app/features/invoices/domain/invoice.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/safety/activity_log.dart';
import 'package:billing_app/features/safety/data_export.dart';
import 'package:billing_app/features/safety/pages/activity_page.dart';
import 'package:billing_app/features/safety/pages/export_page.dart';
import 'package:billing_app/features/safety/pages/recycle_bin_page.dart';
import 'package:billing_app/features/safety/phone_wipe.dart';
import 'package:billing_app/features/safety/recycle_bin.dart';
import 'package:billing_app/features/sales/data/repositories/sales_repository_impl.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/core/db/sale_table.dart';

const url = 'http://pos.test';
const email = 'asha@example.com';

void main() {
  final products = ProductRepositoryImpl();
  final expenses = ExpenseRepositoryImpl();

  Product sugar({String id = 'p1', String barcode = '6201', String? image}) =>
      Product(
        id: id,
        name: 'Sukari 1kg',
        barcode: barcode,
        price: 3500,
        costPrice: 3000,
        stock: 10,
        trackStock: true,
        category: 'Groceries',
        imagePath: image,
      );

  Expense rent({String? photo}) => Expense(
        id: 'e1',
        title: 'Kodi',
        description: '',
        amount: 200000,
        dateTime: DateTime(2026, 12, 1),
        category: 'Rent',
        type: 'recurring',
        frequency: 'monthly',
        photoPath: photo,
      );

  SaleTransaction sale(String id, DateTime at,
          {double discount = 0, String? returnOf}) =>
      SaleTransaction(
        id: id,
        dateTime: at,
        items: [
          SaleItem(
              productId: 'p1',
              productName: 'Sukari <1kg> & "chai"',
              price: 3500,
              quantity: returnOf == null ? 2 : -2,
              total: returnOf == null ? 7000 : -7000,
              costPrice: 3000),
        ],
        totalAmount: (returnOf == null ? 7000 : -7000) - discount,
        discountAmount: discount,
        returnOfId: returnOf,
      );

  List<ActivityKind> kinds() => [for (final e in ActivityLog.all()) e.kind];
  ActivityEntry logged(ActivityKind kind) =>
      ActivityLog.all().firstWhere((e) => e.kind == kind);

  tearDown(() {
    RecycleBin.now = DateTime.now;
    ActivityLog.now = DateTime.now;
    StaffSession.instance.reset();
  });

  group('on one phone', () {
    late TestPhone phone;

    setUp(() async {
      SyncService.autoSync = false;
      phone = await TestPhone.create('safety');
      await phone.open();
    });
    tearDown(() => phone.destroy());

    File photo(String name) =>
        File('${phone.dir.path}/$name')..writeAsBytesSync(utf8.encode(name));

    test('a deleted product comes back as it was, photo included', () async {
      final file = photo('sugar.jpg');
      await products.addProduct(sugar(image: file.path));
      await products.deleteProduct('p1');
      expect(HiveDatabase.productBox.isEmpty, isTrue);
      expect(file.existsSync(), isTrue, reason: 'kept for a restore');

      final item = RecycleBin.items().single;
      expect(item.name, 'Sukari 1kg');
      expect(item.amount, 3500);
      expect(RecycleBin.daysLeft(item), 30);

      expect(await RecycleBin.restore(item), isNull);
      final p = HiveDatabase.productBox.get('p1')!;
      expect(p.price, 3500);
      expect(p.costPrice, 3000);
      expect(p.stock, 10);
      expect(p.trackStock, isTrue);
      expect(p.barcode, '6201');
      expect(p.imagePath, file.path);
      expect(RecycleBin.items(), isEmpty);
      expect(kinds(), contains(ActivityKind.restored));

      // Clearing leftovers doesn't touch the photo in use again.
      await RecycleBin.prune();
      expect(file.existsSync(), isTrue);
    });

    test('a barcode taken in the meantime is left off', () async {
      await products.addProduct(sugar());
      await products.deleteProduct('p1');
      await products.addProduct(sugar(id: 'p2'));
      final notice = await RecycleBin.restore(RecycleBin.items().single);
      expect(notice, contains('same barcode'));
      expect(HiveDatabase.productBox.get('p1')!.barcode, '');
      expect(HiveDatabase.productBox.get('p2')!.barcode, '6201');
    });

    test('a customer comes back with their payments', () async {
      final store = CustomerStore();
      final asha = Customer.create(name: 'Asha');
      final juma = Customer.create(name: 'Juma');
      await store.saveCustomer(asha);
      await store.saveCustomer(juma);
      for (final amount in [1000.0, 2000.0]) {
        await store.savePayment(DebtPayment.create(
            customerId: asha.id, amount: amount, method: 'Cash'));
      }
      await store.savePayment(
          DebtPayment.create(customerId: juma.id, amount: 500, method: 'Cash'));

      await store.deleteCustomer(asha.id);
      expect(store.customers().single.name, 'Juma');
      expect(store.payments().single.amount, 500);

      final item = RecycleBin.items().single;
      expect(item.name, 'Asha');
      expect(RecycleBin.childrenOf(item), 2);

      await RecycleBin.restore(item);
      expect(store.customers(), hasLength(2));
      expect(store.payments().fold<double>(0, (s, p) => s + p.amount), 3500);
      expect(
          Hive.box(HiveDatabase.safetyBoxName)
              .keys
              .where((k) => '$k'.startsWith('t:')),
          isEmpty);
    });

    test('a payment waits for its customer', () async {
      final store = CustomerStore();
      final asha = Customer.create(name: 'Asha');
      final paid =
          DebtPayment.create(customerId: asha.id, amount: 1000, method: 'Cash');
      await store.saveCustomer(asha);
      await store.savePayment(paid);
      await store.deletePayment(paid.id);
      await store.deleteCustomer(asha.id);

      TrashItem find(String c) =>
          RecycleBin.items().firstWhere((i) => i.collection == c);
      await expectLater(RecycleBin.restore(find('debt_payments')),
          throwsA(isA<RestoreException>()));
      expect(store.payments(), isEmpty);
      await RecycleBin.restore(find('customers'));
      expect(store.payments(), isEmpty, reason: 'it was deleted on its own');
      await RecycleBin.restore(find('debt_payments'));
      expect(store.payments().single.amount, 1000);
    });

    test('expenses and estimates come back', () async {
      final file = photo('rent.jpg');
      await expenses.saveExpense(rent(photo: file.path));
      await expenses.deleteExpense('e1');
      final store = InvoiceStore();
      final estimate = Invoice.draft(
        kind: InvoiceKind.estimate,
        number: 'EST-0007',
        now: DateTime(2026, 12, 1),
        lines: const [InvoiceLine(name: 'Mchele', price: 5000, quantity: 3)],
      );
      await store.save(estimate);
      await store.delete(estimate.id);
      expect(store.all(), isEmpty);
      expect(RecycleBin.items(), hasLength(2));

      for (final i in RecycleBin.items()) {
        await RecycleBin.restore(i);
      }
      final e = HiveDatabase.expensesBox.get('e1')!;
      expect(e.amount, 200000);
      expect(e.photoPath, file.path);
      expect(store.all().single, estimate);
    });

    test('deleting for good and the 30 days remove the photo', () async {
      final one = photo('one.jpg');
      final two = photo('two.jpg');
      await products.addProduct(sugar(image: one.path));
      await products
          .addProduct(sugar(id: 'p2', barcode: '6202', image: two.path));
      await products.deleteProduct('p1');
      await products.deleteProduct('p2');

      await RecycleBin.erase(
          RecycleBin.items().firstWhere((i) => i.itemId == 'p1'));
      expect(one.existsSync(), isFalse);
      expect(two.existsSync(), isTrue);
      expect(kinds().first, ActivityKind.erased);

      RecycleBin.now = () => DateTime.now().add(const Duration(days: 29));
      await RecycleBin.prune();
      expect(RecycleBin.daysLeft(RecycleBin.items().single), 1);
      RecycleBin.now = () => DateTime.now().add(const Duration(days: 31));
      expect(RecycleBin.items(), isEmpty);
      await RecycleBin.prune();
      expect(two.existsSync(), isFalse);
      expect(
          Hive.box(HiveDatabase.safetyBoxName)
              .keys
              .where((k) => !'$k'.startsWith('a:')),
          isEmpty);
    });

    test('the log says what changed and who did it', () async {
      await products.addProduct(sugar());
      await products.updateProduct(sugar().copyWith(price: 4000, stock: 8));
      final changed = logged(ActivityKind.productChanged);
      expect(changed.subject, 'Sukari 1kg');
      expect([for (final c in changed.changes) (c.field, c.from, c.to)],
          [('Price', 3500.0, 4000.0), ('Stock', 10.0, 8.0)]);
      expect(changed.device, SyncService.deviceName);

      // Saving without a change, and selling, add nothing.
      final before = ActivityLog.all().length;
      await products.updateProduct(sugar().copyWith(price: 4000, stock: 8));
      await products.adjustStock('p1', -1);
      await SalesRepositoryImpl().saveSale(sale('s1', DateTime.now()));
      expect(ActivityLog.all(), hasLength(before));

      await SalesRepositoryImpl()
          .saveSale(sale('s2', DateTime.now(), discount: 500));
      await SalesRepositoryImpl()
          .saveSale(sale('s3', DateTime.now(), returnOf: 's1'));
      expect(logged(ActivityKind.discount).amount, 500);
      expect(logged(ActivityKind.refund).amount, 7000);
    });

    test('expenses, the drawer and shop details are logged', () async {
      await expenses.saveExpense(rent());
      await expenses.saveExpense(rent());
      expect(kinds(), [ActivityKind.expenseAdded]);

      final book = DayBookStore();
      final day = DateTime(2026, 12, 18);
      await book.save(DayRecord(day: day, openingFloat: 20000));
      expect(logged(ActivityKind.floatChanged).changes.single.to, 20000);
      expect(logged(ActivityKind.floatChanged).subject, '2026-12-18');

      final shops = ShopRepositoryImpl();
      const shop = Shop(name: 'Duka', lipaNumbers: {'M-Pesa': '111'});
      await shops.updateShop(shop);
      await shops.updateShop(shop);
      expect(kinds(), isNot(contains(ActivityKind.shopChanged)),
          reason: 'the first set-up is not a change');
      await shops
          .updateShop(const Shop(name: 'Duka', lipaNumbers: {'M-Pesa': '999'}));
      final c = logged(ActivityKind.shopChanged).changes.single;
      expect((c.field, c.from, c.to), ('M-Pesa', '111', '999'));
    });

    test('the log is kept for 180 days', () async {
      ActivityLog.now =
          () => DateTime.now().subtract(const Duration(days: 181));
      await ActivityLog.add(ActivityKind.cashIn, amount: 1);
      ActivityLog.now =
          () => DateTime.now().subtract(const Duration(days: 179));
      await ActivityLog.add(ActivityKind.cashOut, amount: 2);
      ActivityLog.now = DateTime.now;
      await ActivityLog.prune();
      expect(kinds(), [ActivityKind.cashOut]);
    });

    test('a line from a newer app version is skipped', () async {
      await Hive.box(HiveDatabase.safetyBoxName)
          .put('a:x', {'id': 'x', 'at': 1, 'kind': 'somethingNew'});
      expect(ActivityLog.all(), isEmpty);
    });

    test('restoring a backup keeps the log', () async {
      BackupService.documents = () async => phone.dir;
      await products.addProduct(sugar());
      final bytes = await BackupService.create(includePhotos: false);
      await products.deleteProduct('p1');
      expect(RecycleBin.items(), hasLength(1));

      await BackupService.restore(bytes);
      expect(HiveDatabase.productBox.length, 1);
      expect(RecycleBin.items(), isEmpty, reason: 'as it was back then');
      expect(kinds(),
          containsAll([ActivityKind.deleted, ActivityKind.backupRestored]));
    });

    test('erasing the phone leaves nothing but the look and language',
        () async {
      BackupService.documents = () async => phone.dir;
      final photos = Directory('${phone.dir.path}/product_photos')
        ..createSync();
      File('${photos.path}/a.jpg').writeAsStringSync('x');
      await products.addProduct(sugar());
      await expenses.saveExpense(rent());
      await SalesRepositoryImpl().saveSale(sale('s1', DateTime.now()));
      await CustomerStore().saveCustomer(Customer.create(name: 'Asha'));
      await HiveDatabase.settingsBox.putAll(
          {'dark_mode': true, 'language': 'sw', 'onboarding_done': true});

      await wipePhone();
      expect(HiveDatabase.settingsBox.toMap(),
          {'dark_mode': true, 'language': 'sw'});
      expect(Onboarding.needed, isTrue);
      expect(photos.existsSync(), isFalse);
      for (final box in <BoxBase>[
        HiveDatabase.productBox,
        HiveDatabase.expensesBox,
        HiveDatabase.box(HiveDatabase.customersBoxName),
        Hive.box(HiveDatabase.safetyBoxName),
      ]) {
        expect(box.isEmpty, isTrue, reason: box.name);
      }
      expect(SaleTable.isEmpty, isTrue, reason: 'sales');
    });

    test('the Excel file holds the right rows', () async {
      final now = DateTime(2026, 12, 18);
      await products.addProduct(sugar());
      await expenses.saveExpense(rent());
      await SalesRepositoryImpl()
          .saveSale(sale('s-dec', DateTime(2026, 12, 5, 14, 30)));
      await SalesRepositoryImpl()
          .saveSale(sale('s-nov', DateTime(2026, 11, 30, 23, 59)));
      await SalesRepositoryImpl()
          .saveSale(sale('s-2025', DateTime(2025, 12, 5)));

      int sold(ExportPeriod p) =>
          DataExport.sheets(p, now: now).first.rows.length;
      expect(sold(ExportPeriod.thisMonth), 1);
      expect(sold(ExportPeriod.lastMonth), 1);
      expect(sold(ExportPeriod.thisYear), 2);
      expect(sold(ExportPeriod.all), 3);
      expect(DataExport.fileName(ExportPeriod.lastMonth, now: now),
          'trezora-2026-11.xlsx');
      for (final s in DataExport.sheets(ExportPeriod.all, now: now)) {
        for (final r in s.rows) {
          expect(r.length, s.header.length, reason: s.name);
        }
      }

      final bytes = await DataExport.create(ExportPeriod.all, now: now);
      final zip = ZipDecoder().decodeBytes(bytes);
      final items = utf8.decode(
          zip.findFile('xl/worksheets/sheet2.xml')!.content as List<int>);
      expect(items, contains('Sukari &lt;1kg&gt; &amp; &quot;chai&quot;'));
      // 5 Dec 2026 14:30 as Excel counts days.
      final salesXml = utf8.decode(
          zip.findFile('xl/worksheets/sheet1.xml')!.content as List<int>);
      expect(salesXml, contains('<v>46361.604166666664</v>'));
      const out = String.fromEnvironment('EXPORT_FILE');
      if (out.isNotEmpty) File(out).writeAsBytesSync(bytes);
    });

    test('odd text and sheet names stay valid', () {
      final zip = ZipDecoder().decodeBytes(Xlsx.encode([
        const XlsxSheet('A/B: very long name that goes on and on', ['x'], []),
        const XlsxSheet('A/B: very long name that goes on and more', [
          'x'
        ], [
          ['=1+1\u0001'],
          [double.nan],
        ]),
      ]));
      final book =
          utf8.decode(zip.findFile('xl/workbook.xml')!.content as List<int>);
      final names = [
        for (final m in RegExp('sheet name="([^"]+)"').allMatches(book)) m[1]!,
      ];
      expect(names.toSet(), hasLength(2));
      expect(names.every((n) => n.length <= 31 && !n.contains('/')), isTrue);
      final sheet = utf8.decode(
          zip.findFile('xl/worksheets/sheet2.xml')!.content as List<int>);
      expect(sheet, contains('>=1+1<'));
      expect(sheet, isNot(contains('\u0001')));
    });
  });

  group('between phones', () {
    late FakeSyncServer server;
    late TestPhone a;
    late TestPhone b;

    setUp(() async {
      server = FakeSyncServer();
      SyncService.client = server.client;
      SyncService.autoSync = false;
      a = await TestPhone.create('a');
      b = await TestPhone.create('b');
      await a.open();
      final r = await SyncService.register(
          serverUrl: url,
          businessName: 'Duka la Asha',
          name: 'Asha',
          email: email,
          password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
    });

    tearDown(() async {
      SyncService.deviceName = 'Trezora phone';
      await a.destroy();
      await b.destroy();
    });

    Future<SyncResult> signIn({String as = email}) =>
        SyncService.connect(serverUrl: url, email: as, password: 'secret12');

    test('one phone deletes, the other restores', () async {
      await products.addProduct(sugar());
      final store = CustomerStore();
      final asha = Customer.create(name: 'Asha');
      await store.saveCustomer(asha);
      await store.savePayment(DebtPayment.create(
          customerId: asha.id, amount: 1000, method: 'Cash'));
      await products.deleteProduct('p1');
      await store.deleteCustomer(asha.id);
      await SyncService.performSync();

      await b.open();
      await signIn();
      expect(HiveDatabase.productBox.isEmpty, isTrue);
      expect(RecycleBin.items(), hasLength(2));
      expect(kinds(), contains(ActivityKind.deleted));
      for (final i in RecycleBin.items()) {
        await RecycleBin.restore(i);
      }
      await SyncService.performSync();

      await a.open();
      await SyncService.performSync();
      expect(HiveDatabase.productBox.get('p1')!.stock, 10);
      expect(CustomerStore().customers().single.name, 'Asha');
      expect(CustomerStore().payments().single.amount, 1000);
      expect(RecycleBin.items(), isEmpty);
    });

    test('one edit counts as one change waiting', () async {
      await SyncService.performSync();
      await products.addProduct(sugar());
      expect(SyncService.unsentChanges, 1);
      await products.deleteProduct('p1');
      expect(SyncService.unsentChanges, 2);
    });

    test('the owner sees the phones and signs one out', () async {
      SyncService.deviceName = 'TECNO KI5q é';
      var (:result, :phones) = await SyncService.phones();
      expect(result.success, isTrue, reason: result.message);
      expect(phones.single.name, 'TECNO KI5q ');
      expect(phones.single.current, isTrue);

      await b.open();
      SyncService.deviceName = 'Samsung A15';
      await signIn();
      (:result, :phones) = await SyncService.phones();
      expect([for (final p in phones) p.current], [false, true]);

      await a.open();
      (:result, :phones) = await SyncService.phones();
      final other = phones.firstWhere((p) => !p.current);
      expect((await SyncService.signOutPhone(other.id)).success, isTrue);
      expect((await SyncService.phones()).phones, hasLength(1));
      expect(SyncService.isConnected, isTrue);

      await b.open();
      expect((await SyncService.performSync()).success, isFalse);
      expect(SyncService.isConnected, isFalse);
      expect(SyncService.isPaused, isTrue);
    });

    test('changes made before and after a forced sign-out are sent', () async {
      await b.open();
      await signIn();
      await products.addProduct(sugar());
      await a.open();
      await SyncService.signOutOtherPhones();

      await b.open();
      await SyncService.performSync();
      expect(SyncService.isPaused, isTrue);
      await products.deleteProduct('p1');
      await products.addProduct(sugar(id: 'p2', barcode: '6202'));
      expect(server.row(email, 'products', 'p2'), isNull);

      expect((await signIn()).success, isTrue);
      expect(SyncService.isPaused, isFalse);
      expect(SyncService.pendingCount, 0);
      expect(server.row(email, 'products', 'p1'), isNull,
          reason: 'the delete went too');
      expect(server.row(email, 'products', 'p2'), isNotNull);
    });

    test('kept changes never go to a different shop', () async {
      await products.addProduct(sugar());
      await SyncService.performSync();
      await b.open();
      await SyncService.register(
          serverUrl: url,
          businessName: 'Duka la Juma',
          name: 'Juma',
          email: 'juma@example.com',
          password: 'secret12');
      await signIn();
      await a.open();
      await SyncService.signOutOtherPhones();
      await b.open();
      await SyncService.performSync();
      expect(SyncService.isPaused, isTrue);
      await HiveDatabase.productBox.clear();
      await products.deleteProduct('p1');
      await SyncService.queueOperation(
          table: 'products', action: 'delete', data: {'id': 'p1'});
      final waiting = SyncService.pendingCount;
      expect(waiting, greaterThan(0));
      await signIn(as: 'juma@example.com');
      expect(
          server.rows('juma@example.com').containsKey('products:p1'), isFalse);
      expect(server.row(email, 'products', 'p1'), isNotNull);
      // Juma's shop has its own place on the phone; what waits for Asha's
      // is still there.
      expect(Businesses.others.map((b) => b.waiting), contains(waiting));
    });

    test('signing out by hand still drops what was waiting', () async {
      await products.addProduct(sugar());
      await SyncService.disconnect();
      expect(SyncService.pendingCount, 0);
      expect(SyncService.isPaused, isFalse);
      await products.updateProduct(sugar().copyWith(price: 1));
      expect(SyncService.pendingCount, 0);
    });

    test('deleting the account signs out everywhere, signing in stops it',
        () async {
      await b.open();
      await signIn();
      await a.open();
      var r = await SyncService.closeAccount(password: 'wrong');
      expect(r.success, isFalse);
      expect(r.message, 'Wrong password.');
      expect(SyncService.isConnected, isTrue);

      r = await SyncService.closeAccount(password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      expect(SyncService.isConnected, isFalse);
      expect(SyncService.isPaused, isFalse);
      expect(SyncService.closingOn!.toUtc(), DateTime.utc(2027, 1, 17, 9));
      expect(server.closing, hasLength(1));

      await b.open();
      await SyncService.performSync();
      expect(SyncService.isConnected, isFalse);

      r = await signIn();
      expect(r.deletionCancelled, isTrue);
      expect(server.closing, isEmpty);
      await a.open();
      r = await signIn();
      expect(r.deletionCancelled, isFalse);
      expect(SyncService.closingOn, isNull);
    });
  });

  test('who may open the new screens', () {
    expect(permissionFor('/recycle-bin'), Permission.manageProducts);
    expect(permissionFor('/activity'), Permission.manageStaff);
    expect(permissionFor('/export'), Permission.manageAccount);
    expect(StaffRole.manager.can(Permission.manageProducts), isTrue);
    expect(StaffRole.manager.can(Permission.manageStaff), isFalse);
    expect(StaffRole.cashier.can(Permission.manageProducts), isFalse);
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    late TestPhone phone;
    late FakeSyncServer server;

    Future<GlobalKey> pump(
        WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c,
        Widget home) async {
      final shot = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: shot,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          routerConfig: GoRouter(initialLocation: '/x', routes: [
            GoRoute(path: '/x', builder: (_, __) => home),
            GoRoute(
                path: '/connect',
                builder: (_, __) => const Scaffold(body: Text('Connect stub'))),
            GoRoute(
                path: '/welcome',
                builder: (_, __) => const Scaffold(body: Text('Welcome stub'))),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      return shot;
    }

    /// Real time for Hive files and the fake server, then frames.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
      await settle(tester);
    }

    Future<void> start(WidgetTester tester) => tester.runAsync(() async {
          SyncService.autoSync = false;
          server = FakeSyncServer();
          SyncService.client = server.client;
          phone = await TestPhone.create('ui');
          await phone.open(inMemory: true);
          BackupService.documents = () async => phone.dir;
        });

    Future<void> finish(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(phone.destroy);
    }

    for (final c in layoutCases) {
      testWidgets('recycle bin: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        await start(tester);
        final asha = Customer.create(name: 'Asha Mollel wa Kariakoo');
        await tester.runAsync(() async {
          final store = CustomerStore();
          await products.addProduct(sugar());
          await products.deleteProduct('p1');
          await store.saveCustomer(asha);
          await store.savePayment(DebtPayment.create(
              customerId: asha.id, amount: 1000, method: 'Cash'));
          await store.deleteCustomer(asha.id);
          await expenses.saveExpense(rent());
          await expenses.deleteExpense('e1');
        });
        final shot = await pump(tester, c, const RecycleBinPage());
        expect(find.byType(MenuTile), findsNWidgets(3));
        expectNoOverflow(tester, 'bin');
        await screenshot(tester, shot, 'bin_${c.name}');

        await tap(tester, find.text('Asha Mollel wa Kariakoo'));
        expect(find.textContaining('1 payment comes back'), findsOneWidget);
        expectNoOverflow(tester, 'item');
        await screenshot(tester, shot, 'bin_item_${c.name}');
        await tap(tester, find.widgetWithText(AppButton, 'Restore'));
        expect(find.byType(MenuTile), findsNWidgets(2));
        expect(CustomerStore().customers(), hasLength(1));

        await tap(tester, find.byTooltip('Empty recycle bin'));
        await tap(tester, find.widgetWithText(AppButton, 'Empty recycle bin'));
        expect(find.text('Nothing deleted'), findsOneWidget);
        expectNoOverflow(tester, 'empty');
        await finish(tester);
      });

      testWidgets('activity log: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        await start(tester);
        await tester.runAsync(() async {
          await products.addProduct(sugar());
          await products.updateProduct(sugar().copyWith(price: 4000, stock: 8));
          await SalesRepositoryImpl()
              .saveSale(sale('abcd1234-1', DateTime.now(), discount: 500));
          await products.deleteProduct('p1');
          await ActivityLog.add(ActivityKind.stockWrittenOff,
              subject: 'Mkate wa Superloaf mkubwa',
              amount: 7500,
              changes: [
                (field: 'Quantity', from: null, to: 5),
                (field: 'Reason', from: null, to: 'damaged'),
              ],
              byName: 'Neema');
          await ActivityLog.add(ActivityKind.staffChanged,
              subject: 'Neema',
              changes: [
                (field: 'Role', from: 'Cashier', to: 'Manager'),
                (field: 'PIN', from: '', to: 'Changed'),
              ],
              byName: 'Asha');
        });
        final shot = await pump(tester, c, const ActivityPage());
        expect(find.byType(ActivityRow), findsWidgets);
        expect(find.text('Role: Cashier → Manager'), findsOneWidget);
        expect(find.text('PIN: Changed'), findsOneWidget);
        expectNoOverflow(tester, 'log');
        await screenshot(tester, shot, 'activity_${c.name}');

        await tap(tester, find.widgetWithText(ChoiceChip, 'Products & stock'));
        expect(find.text('Reason: Damaged'), findsOneWidget);
        expect(find.text('Staff changed'), findsNothing);
        await tester.scrollUntilVisible(
            find.text('Price: TZS 3,500 → TZS 4,000'), 200,
            scrollable: find.byType(Scrollable).first);
        expectNoOverflow(tester, 'filtered');
        await screenshot(tester, shot, 'activity_stock_${c.name}');
        await finish(tester);
      });

      testWidgets('export: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        await start(tester);
        final sent = <String>[];
        final share = ExportFiles.share;
        final encode = DataExport.encode;
        ExportFiles.share = (bytes, name) async {
          sent.add(name);
          return bytes.isNotEmpty;
        };
        DataExport.encode = (sheets) async => Xlsx.encode(sheets);
        addTearDown(() {
          ExportFiles.share = share;
          DataExport.encode = encode;
        });
        final shot = await pump(tester, c, const ExportPage());
        expectNoOverflow(tester, 'export');
        await screenshot(tester, shot, 'export_${c.name}');
        await tap(tester, find.widgetWithText(ChoiceChip, 'This year'));
        await tester.scrollUntilVisible(
            find.widgetWithText(AppButton, 'Share or send'), 200,
            scrollable: find.byType(Scrollable).first);
        expectNoOverflow(tester, 'export end');
        await tap(tester, find.widgetWithText(AppButton, 'Share or send'));
        expect(sent, ['trezora-${DateTime.now().year}.xlsx']);
        expect(logged(ActivityKind.dataExported).subject, 'This year');
        await finish(tester);
      });

      testWidgets('phones and deleting the account: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        await start(tester);
        await tester.runAsync(() async {
          await SyncService.register(
              serverUrl: url,
              businessName: 'Duka',
              name: 'Asha',
              email: email,
              password: 'secret12');
          await products.addProduct(sugar());
        });
        server.devices['token-t1.9'] = {
          'id': 9,
          'tenant': 't1',
          'name': 'Samsung Galaxy A15 ya Neema',
        };
        final shot = await pump(
            tester,
            c,
            Scaffold(
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const PhonesSection(),
                    Builder(
                      builder: (context) => AppButton(
                        label: 'Open delete',
                        onPressed: () => showDeleteAccountSheet(context),
                      ),
                    ),
                  ],
                ),
              ),
            ));
        await settle(tester);
        expect(find.text('This phone'), findsOneWidget);
        expect(find.text('Samsung Galaxy A15 ya Neema'), findsOneWidget);
        // On a computer phones and computers are both "devices".
        onWindows = true;
        addTearDown(() => onWindows = false);
        await tester.pumpWidget(const SizedBox());
        await pump(
            tester,
            c,
            const Scaffold(
                body: SafeArea(child: SingleChildScrollView(child: PhonesSection()))));
        await settle(tester);
        expect(find.text('Signed-in devices'), findsOneWidget);
        expect(find.text('This computer'), findsOneWidget);
        expect(find.text('Sign out all other devices'), findsOneWidget);
        expect(find.text('Signed-in phones'), findsNothing);
        onWindows = false;
        await tester.pumpWidget(const SizedBox());
        await pump(
            tester,
            c,
            Scaffold(
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const PhonesSection(),
                    Builder(
                      builder: (context) => AppButton(
                        label: 'Open delete',
                        onPressed: () => showDeleteAccountSheet(context),
                      ),
                    ),
                  ],
                ),
              ),
            ));
        await settle(tester);
        expectNoOverflow(tester, 'phones');
        await screenshot(tester, shot, 'phones_${c.name}');

        await tap(tester, find.byTooltip('Sign out'));
        await tap(tester, find.widgetWithText(AppButton, 'Sign out'));
        expect(find.text('Samsung Galaxy A15 ya Neema'), findsNothing);
        expect(logged(ActivityKind.phonesSignedOut).subject,
            'Samsung Galaxy A15 ya Neema');

        await tap(tester, find.widgetWithText(AppButton, 'Open delete'));
        expectNoOverflow(tester, 'delete sheet');
        await screenshot(tester, shot, 'delete_account_${c.name}');
        await tap(tester, find.byKey(const ValueKey('erase-phone')));
        await tester.enterText(
            find.byKey(const ValueKey('reset-password')), 'nope');
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(AppButton, 'Delete account'));
        expect(find.text('Wrong password.'), findsOneWidget);
        expect(HiveDatabase.productBox.length, 1);
        expectNoOverflow(tester, 'wrong password');

        await tester.enterText(
            find.byKey(const ValueKey('reset-password')), 'secret12');
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(AppButton, 'Delete account'));
        await settle(tester);
        expect(find.text('Welcome stub'), findsOneWidget);
        expect(server.closing, {'t1'});
        expect(HiveDatabase.productBox.isEmpty, isTrue);
        await finish(tester);
      });
    }
  });

  test('the new screens are in the router', () {
    final router = buildAppRouter(
        initialLocation: '/splash', navigatorKey: GlobalKey<NavigatorState>());
    final paths = {
      for (final r in router.configuration.routes)
        if (r is GoRoute) r.path,
    };
    expect(paths, containsAll(['/recycle-bin', '/activity', '/export']));
  });
}
