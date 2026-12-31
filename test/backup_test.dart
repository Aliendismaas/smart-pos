import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/backup/backup_page.dart';
import 'package:billing_app/features/backup/backup_service.dart';
import 'package:billing_app/features/backup/drive_backup.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/sync_harness.dart';
import 'package:billing_app/core/db/sale_table.dart';
import 'package:billing_app/core/db/app_db.dart';

/// Runs the zipping in the test instead of another isolate.
Future<R> _inline<R>(FutureOr<R> Function() task) async => await task();

Future<void> _fillShop(TestPhone phone, {String shop = 'Duka la Asha'}) async {
  final photos = Directory('${phone.dir.path}/product_photos')
    ..createSync(recursive: true);
  final photo = File('${photos.path}/soap.jpg')..writeAsBytesSync([1, 2, 3, 4]);
  final receipt = File('${photos.path}/receipt.jpg')
    ..writeAsBytesSync([5, 6, 7]);
  await HiveDatabase.shopBox.put(
      'shop',
      ShopModel(
          name: shop,
          addressLine1: 'Kariakoo',
          addressLine2: '',
          phoneNumber: '0712',
          upiId: '',
          footerText: 'Asante'));
  await HiveDatabase.productBox.put(
      'p1',
      ProductModel(
          id: 'p1',
          name: 'Soap',
          barcode: '111',
          price: 1500,
          stock: 12,
          imagePath: photo.path));
  await HiveDatabase.productBox.put(
      'p2',
      ProductModel(
          id: 'p2', name: 'Rice', barcode: '222', price: 3000, stock: 5));
  SaleTable.put(
      SaleTransactionModel(
          id: 's1',
          dateTime: DateTime(2026, 12, 16, 10),
          itemModels: const [],
          totalAmount: 4500));
  await HiveDatabase.expensesBox.put(
      'e1',
      ExpenseModel(
          id: 'e1',
          title: 'Rent',
          description: '',
          amount: 50000,
          dateTime: DateTime(2026, 12, 1),
          category: 'Rent',
          type: 'Rent',
          frequency: 'once',
          photoPath: receipt.path));
  await HiveDatabase.box(HiveDatabase.customersBoxName).put('c:1', {'name': 'Juma'});
  await HiveDatabase.box(HiveDatabase.dayBookBoxName).put('2026-12-16', {'float': 0});
  await HiveDatabase.settingsBox.putAll({
    'onboarding_done': true,
    'product_categories': ['Soap'],
    'printer_mac': 'AA:AA',
  });
}

Future<void> _otherShop() async {
  await HiveDatabase.productBox.put('x',
      ProductModel(id: 'x', name: 'Old', barcode: '9', price: 1, stock: 1));
  await HiveDatabase.settingsBox.putAll({
    'printer_mac': 'BB:BB',
    'dark_mode': true,
    'backup_daily_points': false,
  });
}

void main() {
  late TestPhone phone;

  setUp(() async {
    BackupService.heavy = _inline;
    BackupService.kdfIterations = 1000;
    BackupService.now = DateTime.now;
    StaffStore.clearMemory();
    StaffSession.instance.reset();
    phone = await TestPhone.create('backup');
    await phone.open();
    BackupService.documents = () async => phone.dir;
  });

  tearDown(() async {
    await phone.destroy();
    DriveBackup.reset();
  });

  /// A second, empty phone; this one is closed first.
  Future<TestPhone> newPhone() async {
    await Hive.close();
    final other = await TestPhone.create('restore');
    await other.open();
    BackupService.documents = () async => other.dir;
    return other;
  }

  group('database in backups', () {
    tearDown(() => BackupService.databaseInBackups = true);

    Map<String, dynamic> manifestOf(Uint8List bytes) => jsonDecode(utf8.decode(
        ZipDecoder().decodeBytes(bytes).findFile('trezora-backup.json')!.content));

    test('what is in SQLite travels as the database file', () async {
      await _fillShop(phone);
      await HiveDatabase.box(HiveDatabase.inventoryBoxName)
          .put('m:1', {'id': '1', 'productId': 'p1', 'quantity': 12.0});
      final bytes = await BackupService.create();
      final names =
          ZipDecoder().decodeBytes(bytes).files.map((f) => f.name).toSet();
      expect(names, contains('data/trezora.db'));
      expect(names, contains('data/products.hive'));
      for (final gone in ['sales', 'inventory', 'customers', 'day_book']) {
        expect(names, isNot(contains('data/$gone.hive')), reason: gone);
      }
      final manifest = manifestOf(bytes);
      expect(manifest['format'], 2);
      expect(manifest['in_database'],
          ['customers', 'day_book', 'inventory', 'invoices', 'sales']);

      final other = await newPhone();
      try {
        await _otherShop();
        SaleTable.put(SaleTransactionModel(
            id: 'old', dateTime: DateTime(2026), itemModels: const [],
            totalAmount: 1));
        await HiveDatabase.box(HiveDatabase.invoicesBoxName)
            .put('i:old', {'number': 'INV-9'});
        // Opened before the restore: must see the restored data after it.
        final customers = HiveDatabase.box(HiveDatabase.customersBoxName);
        await BackupService.restore(bytes);
        expect(SaleTable.byId('old'), isNull);
        expect(SaleTable.byId('s1')!.totalAmount, 4500);
        expect(customers.get('c:1'), {'name': 'Juma'});
        expect(HiveDatabase.box(HiveDatabase.inventoryBoxName).get('m:1'),
            {'id': '1', 'productId': 'p1', 'quantity': 12.0});
        expect(HiveDatabase.box(HiveDatabase.invoicesBoxName).isEmpty, isTrue);
        expect(HiveDatabase.productBox.keys, unorderedEquals(['p1', 'p2']));
      } finally {
        await other.destroy();
      }
    });

    test('a backup made by an older app still restores', () async {
      await _fillShop(phone);
      BackupService.databaseInBackups = false;
      final bytes = await BackupService.create();
      BackupService.databaseInBackups = true;
      final names =
          ZipDecoder().decodeBytes(bytes).files.map((f) => f.name).toSet();
      expect(names, containsAll(['data/sales.hive', 'data/customers.hive']));
      expect(names, isNot(contains('data/trezora.db')));
      expect(manifestOf(bytes)['format'], 1);

      final other = await newPhone();
      try {
        await BackupService.restore(bytes);
        expect(AppDb.isOpen, isTrue);
        expect(SaleTable.byId('s1')!.totalAmount, 4500);
        expect(HiveDatabase.box(HiveDatabase.customersBoxName).get('c:1'),
            {'name': 'Juma'});
        expect(HiveDatabase.box(HiveDatabase.dayBookBoxName).get('2026-12-16'),
            {'float': 0});
      } finally {
        await other.destroy();
      }
    });

    test('a damaged database changes nothing', () async {
      await _fillShop(phone);
      final good = ZipDecoder().decodeBytes(await BackupService.create());
      final bad = Archive();
      for (final f in good.files) {
        bad.addFile(f.name == 'data/trezora.db'
            ? ArchiveFile.bytes(f.name, utf8.encode('not a database at all'))
            : f);
      }
      final bytes = ZipEncoder().encodeBytes(bad);
      SaleTable.put(SaleTransactionModel(
          id: 'keep', dateTime: DateTime(2026), itemModels: const [],
          totalAmount: 1));
      await expectLater(BackupService.restore(bytes),
          throwsA(isA<BackupException>()));
      expect(SaleTable.byId('keep'), isNotNull);
      expect(SaleTable.byId('s1'), isNotNull);
    });
  });

  group('backup file', () {
    test('everything comes back on another phone, photos too', () async {
      await _fillShop(phone);
      await StaffSession.instance.store.save(
          StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '2468'));
      await HiveDatabase.settingsBox.put('sync_auth_token', 'secret-token');
      final bytes = await BackupService.create();

      final info = BackupService.readInfo(bytes);
      expect(info.shopName, 'Duka la Asha');
      expect(info.locked, isFalse);
      expect(info.photos, 2);
      expect(info.counts, {'products': 2, 'sales': 1, 'expenses': 1});
      // The online-account sign-in never goes into a file.
      final names = ZipDecoder().decodeBytes(bytes).files.map((f) => f.name);
      expect(names, containsAll(['data/products.hive', 'photos/soap.jpg']));
      expect(names, isNot(contains('data/sync_queue.hive')));

      final other = await newPhone();
      try {
        await _otherShop();
        await BackupService.restore(bytes);

        expect(HiveDatabase.productBox.keys, unorderedEquals(['p1', 'p2']));
        expect(SaleTable.byId('s1')!.totalAmount, 4500);
        expect(HiveDatabase.shopBox.get('shop')!.name, 'Duka la Asha');
        expect(HiveDatabase.box(HiveDatabase.customersBoxName).get('c:1'),
            {'name': 'Juma'});
        expect(StaffSession.instance.store.all().single.name, 'Asha');

        final settings = HiveDatabase.settingsBox;
        expect(settings.get('onboarding_done'), isTrue);
        expect(settings.get('dark_mode'), isNull, reason: 'from the backup');
        expect(settings.get('printer_mac'), 'BB:BB', reason: "this phone's");
        expect(settings.get('backup_daily_points'), isFalse);
        expect(settings.get('sync_auth_token'), isNull);

        // Photos land in this phone's folder and the records point there.
        final soap = HiveDatabase.productBox.get('p1')!.imagePath!;
        expect(soap, '${other.dir.path}/product_photos/soap.jpg');
        expect(File(soap).readAsBytesSync(), [1, 2, 3, 4]);
        final rent = HiveDatabase.expensesBox.get('e1')!.photoPath!;
        expect(File(rent).readAsBytesSync(), [5, 6, 7]);
      } finally {
        await other.destroy();
      }
    });

    test('without photos, missing photos are unlinked', () async {
      await _fillShop(phone);
      final bytes = await BackupService.create(includePhotos: false);
      expect(BackupService.readInfo(bytes).photos, 0);
      // Gone, as on a new phone.
      Directory('${phone.dir.path}/product_photos').deleteSync(recursive: true);

      final other = await newPhone();
      try {
        await BackupService.restore(bytes);
        expect(HiveDatabase.productBox.get('p1')!.imagePath, isNull);
        expect(HiveDatabase.productBox.get('p1')!.name, 'Soap');
      } finally {
        await other.destroy();
      }
    });

    test('a password locks it; a wrong one changes nothing', () async {
      await _fillShop(phone);
      final bytes = await BackupService.create(password: 'kariakoo');
      final info = BackupService.readInfo(bytes);
      expect(info.locked, isTrue);
      expect(info.shopName, 'Duka la Asha');
      expect(info.counts, isEmpty);
      final names = ZipDecoder().decodeBytes(bytes).files.map((f) => f.name);
      expect(names, unorderedEquals(['trezora-backup.json', 'data.bin']));

      final other = await newPhone();
      try {
        await _otherShop();
        await expectLater(BackupService.restore(bytes, password: 'wrong1'),
            throwsA(isA<WrongPassword>()));
        await expectLater(
            BackupService.restore(bytes), throwsA(isA<WrongPassword>()));
        expect(HiveDatabase.productBox.keys, ['x']);

        await BackupService.restore(bytes, password: 'kariakoo');
        expect(HiveDatabase.productBox.keys, unorderedEquals(['p1', 'p2']));
      } finally {
        await other.destroy();
      }
    });

    test('works away from the screen too (the phone uses an isolate)',
        () async {
      BackupService.heavy = Isolate.run;
      await _fillShop(phone);
      final bytes = await BackupService.create(password: 'kariakoo');
      final other = await newPhone();
      try {
        await BackupService.restore(bytes, password: 'kariakoo');
        expect(HiveDatabase.productBox.length, 2);
      } finally {
        await other.destroy();
      }
    });

    test('backups from when the app was called Smart POS still open', () async {
      await _fillShop(phone);
      Uint8List old(Uint8List bytes) {
        final archive = Archive();
        for (final f in ZipDecoder().decodeBytes(bytes).files) {
          if (f.name == 'trezora-backup.json') {
            final json = jsonDecode(utf8.decode(f.content)) as Map;
            expect(json['app'], 'Trezora');
            json['app'] = 'Smart POS';
            archive.addFile(
                ArchiveFile.string('smartpos-backup.json', jsonEncode(json)));
          } else {
            archive.addFile(ArchiveFile.bytes(f.name, f.content));
          }
        }
        return ZipEncoder().encodeBytes(archive);
      }

      final plain = old(await BackupService.create());
      final locked = old(await BackupService.create(password: 'kariakoo'));
      final point = (await BackupService.saveRestorePoint())!;
      point.file.renameSync(
          point.file.path.replaceFirst('.trezora', '.smartpos'));
      expect(await BackupService.restorePoints(), hasLength(1));
      expect(BackupService.isBackupName('a.smartpos'), isTrue);
      expect(BackupService.isBackupName('a.trezora'), isTrue);
      expect(BackupService.isBackupName('a.zip'), isFalse);

      final other = await newPhone();
      try {
        await _otherShop();
        expect(BackupService.readInfo(plain).shopName, 'Duka la Asha');
        await BackupService.restore(plain);
        expect(HiveDatabase.productBox.keys, unorderedEquals(['p1', 'p2']));
        await _otherShop();
        await BackupService.restore(locked, password: 'kariakoo');
        expect(HiveDatabase.productBox.keys, unorderedEquals(['p1', 'p2']));
      } finally {
        await other.destroy();
      }
    });

    test('other files are refused', () async {
      expect(() => BackupService.readInfo(Uint8List.fromList([1, 2, 3])),
          throwsA(isA<BackupException>()));
      final zip = ZipEncoder().encodeBytes(
          Archive()..addFile(ArchiveFile.string('notes.txt', 'hello')));
      expect(
          () => BackupService.readInfo(zip),
          throwsA(isA<BackupException>().having((e) => e.message, 'message',
              "This isn't a Trezora backup file.")));
      final newer = ZipEncoder().encodeBytes(Archive()
        ..addFile(ArchiveFile.string('trezora-backup.json',
            jsonEncode({'app': 'Trezora', 'format': 99}))));
      expect(
          () => BackupService.readInfo(newer),
          throwsA(isA<BackupException>()
              .having((e) => e.message, 'message', contains('newer version'))));
    });

    test('not while signed in to an online account', () async {
      await _fillShop(phone);
      final bytes = await BackupService.create();
      await HiveDatabase.settingsBox.put('sync_auth_token', 't');
      await expectLater(
          BackupService.restore(bytes),
          throwsA(isA<BackupException>().having(
              (e) => e.message, 'message', contains('Sign out first'))));
    });

    test('a restore locks the till when PIN login is on', () async {
      await StaffSession.instance.store.save(
          StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '2468'));
      await _fillShop(phone);
      final bytes = await BackupService.create();
      StaffSession.instance.refresh();
      final owner = StaffSession.instance.members.single;
      StaffSession.instance.signInAs(owner);
      expect(StaffSession.instance.locked, isFalse);
      final version = SyncService.dataVersion.value;

      await BackupService.restore(bytes);
      expect(StaffSession.instance.locked, isTrue);
      expect(SyncService.dataVersion.value, version + 1);
    });
  });

  group('restore points', () {
    test('one is saved before a restore, so it can be undone', () async {
      await _fillShop(phone);
      final bytes = await BackupService.create();
      await HiveDatabase.productBox.put(
          'new',
          ProductModel(
              id: 'new', name: 'New', barcode: '3', price: 1, stock: 1));

      await BackupService.restore(bytes);
      expect(HiveDatabase.productBox.containsKey('new'), isFalse);

      final points = await BackupService.restorePoints();
      expect(points.single.beforeRestore, isTrue);
      await BackupService.restore(await points.single.file.readAsBytes());
      expect(HiveDatabase.productBox.containsKey('new'), isTrue);
    });

    test('daily: once a day, the last 7 kept, and can be turned off', () async {
      var clock = DateTime(2026, 12, 1, 8);
      BackupService.now = () => clock;
      await BackupService.dailyRestorePoint();
      expect(await BackupService.restorePoints(), isEmpty,
          reason: 'nothing to keep in an empty shop');

      await _fillShop(phone);
      await BackupService.dailyRestorePoint();
      clock = clock.add(const Duration(hours: 5));
      await BackupService.dailyRestorePoint();
      expect(await BackupService.restorePoints(), hasLength(1));

      for (var day = 1; day <= 9; day++) {
        clock = DateTime(2026, 12, 1 + day, 8);
        await BackupService.dailyRestorePoint();
      }
      final points = await BackupService.restorePoints();
      expect(points, hasLength(7));
      expect(points.first.created, DateTime(2026, 12, 10, 8));

      await BackupService.setDailyPoints(false);
      clock = DateTime(2026, 12, 20, 8);
      await BackupService.dailyRestorePoint();
      expect((await BackupService.restorePoints()).first.created,
          DateTime(2026, 12, 10, 8));
    });
  });

  group('Google Drive', () {
    late List<http.Request> requests;
    late List<Map<String, dynamic>> driveFiles;
    late int Function(http.Request) failWith;
    var tokens = 0;

    setUp(() {
      requests = [];
      driveFiles = [];
      failWith = (_) => 0;
      tokens = 0;
      DriveBackup.accessToken =
          ({required bool prompt}) async => 'token-${++tokens}';
      DriveBackup.forgetToken = (_) async {};
      DriveBackup.client = MockClient((request) async {
        requests.add(request);
        final fail = failWith(request);
        if (fail == 401) return http.Response('{}', 401);
        if (fail == 403) {
          return http.Response(
              '{"error":{"errors":[{"reason":"accessNotConfigured"}]}}', 403);
        }
        final path = request.url.path;
        if (request.method == 'POST' &&
            path.endsWith('/upload/drive/v3/files')) {
          final meta = jsonDecode(request.body) as Map;
          expect(meta['parents'], ['appDataFolder']);
          return http.Response('', 200, headers: {
            'location': 'https://upload.test/session?name=${meta['name']}'
          });
        }
        if (request.method == 'PUT') {
          driveFiles.insert(0, {
            'id': 'f${driveFiles.length + 1}',
            'name': request.url.queryParameters['name'],
            'size': '${request.bodyBytes.length}',
            'createdTime': '2026-12-16T10:0${driveFiles.length}:00Z',
            'bytes': request.bodyBytes,
          });
          return http.Response('{}', 200);
        }
        if (path.endsWith('/about')) {
          return http.Response(
              '{"user":{"emailAddress":"shop@example.com"}}', 200);
        }
        if (request.method == 'GET' && path.endsWith('/files')) {
          return http.Response(
              jsonEncode({
                'files': [
                  for (final f in driveFiles) {...f}..remove('bytes'),
                ]
              }),
              200);
        }
        if (request.method == 'GET') {
          final id = path.split('/').last;
          return http.Response.bytes(
              driveFiles.firstWhere((f) => f['id'] == id)['bytes'] as List<int>,
              200);
        }
        if (request.method == 'DELETE') {
          driveFiles.removeWhere((f) => f['id'] == path.split('/').last);
          return http.Response('', 204);
        }
        return http.Response('not found', 404);
      });
    });

    test('uploads, keeps the 5 newest, and restores', () async {
      await _fillShop(phone);
      for (var i = 0; i < 6; i++) {
        final ok = await DriveBackup.upload(
            await BackupService.create(), 'b$i.trezora');
        expect(ok, isTrue);
      }
      expect(driveFiles, hasLength(5));
      expect(requests.first.headers['Authorization'], 'Bearer token-1');
      expect(DriveBackup.email, 'shop@example.com');
      expect(BackupService.lastWhere, 'drive');
      expect(DriveBackup.lastBackup, isNotNull);

      final files = (await DriveBackup.list())!;
      expect(files.first.name, 'b5.trezora');
      final bytes = (await DriveBackup.download(files.first))!;
      expect(BackupService.readInfo(bytes).shopName, 'Duka la Asha');
    });

    test('an expired token is renewed once', () async {
      var first = true;
      failWith = (r) {
        if (first && r.method == 'POST') {
          first = false;
          return 401;
        }
        return 0;
      };
      expect(await DriveBackup.upload(Uint8List(3), 'a.trezora'), isTrue);
      expect(requests[1].headers['Authorization'], 'Bearer token-2');
    });

    test('clear messages, and cancelling is not an error', () async {
      failWith = (_) => 403;
      await expectLater(
          DriveBackup.upload(Uint8List(3), 'a.trezora'),
          throwsA(isA<BackupException>().having(
              (e) => e.message, 'message', contains("isn't switched on"))));

      DriveBackup.accessToken = ({required bool prompt}) async => null;
      expect(await DriveBackup.upload(Uint8List(3), 'a.trezora'), isFalse);
      expect(BackupService.lastBackup, isNull);
    });

    test('daily backup runs quietly once a day, and says why it could not',
        () async {
      await _fillShop(phone);
      var clock = DateTime(2026, 12, 16, 8);
      BackupService.now = () => clock;
      final prompts = <bool>[];
      DriveBackup.accessToken = ({required bool prompt}) async {
        prompts.add(prompt);
        return 'token';
      };

      await DriveBackup.dailyBackup();
      expect(driveFiles, isEmpty, reason: 'off until turned on');

      await DriveBackup.setDaily(true);
      await DriveBackup.dailyBackup();
      await DriveBackup.dailyBackup();
      expect(driveFiles, hasLength(1));
      expect(prompts, everyElement(isFalse));

      clock = clock.add(const Duration(days: 1));
      DriveBackup.accessToken = ({required bool prompt}) async => null;
      await DriveBackup.dailyBackup();
      expect(driveFiles, hasLength(1));
      expect(DriveBackup.problem, contains('allow it again'));
    });
  });

  group('screen', () {
    // Hive files need real time, so these run the slow parts in runAsync.
    Future<void> settle(WidgetTester tester) async {
      bool working() =>
          find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
          find.text('Restoring…').evaluate().isNotEmpty;
      for (var i = 0; i < 600; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 20));
        if (i > 3 && !working()) break;
      }
      await tester.pumpAndSettle();
    }

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(initialLocation: '/backup', routes: [
        GoRoute(path: '/backup', builder: (_, __) => const BackupPage()),
        GoRoute(
            path: '/home',
            builder: (_, __) => const Scaffold(body: Text('Home stub'))),
      ]);
      await tester.pumpWidget(
          MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router));
      await settle(tester);
    }

    // The shop's boxes in memory: file writes started in a widget test's
    // fake time would never finish. Backups still use real temp files.
    setUp(() async {
      await Hive.close();
      final empty = Uint8List(0);
      await Hive.openBox<ProductModel>(HiveDatabase.productBoxName,
          bytes: empty);
      await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName, bytes: empty);
      await Hive.openBox(HiveDatabase.settingsBoxName, bytes: empty);
      await Hive.openBox<SaleTransactionModel>(HiveDatabase.salesBoxName,
          bytes: empty);
      await Hive.openBox<ExpenseModel>(HiveDatabase.expensesBoxName,
          bytes: empty);
      for (final name in [
        HiveDatabase.syncQueueBoxName,
        HiveDatabase.dayBookBoxName,
        HiveDatabase.customersBoxName,
        HiveDatabase.inventoryBoxName,
        HiveDatabase.staffBoxName,
        HiveDatabase.invoicesBoxName,
        HiveDatabase.safetyBoxName,
      ]) {
        await Hive.openBox(name, bytes: empty);
      }
    });

    tearDown(BackupFiles.reset);

    testWidgets('save a file: status turns green', (tester) async {
      await tester.runAsync(() => _fillShop(phone));
      Uint8List? shared;
      BackupFiles.share = (bytes, name) async {
        shared = bytes;
        expect(name, startsWith('Trezora-Duka-la-Asha-'));
        return true;
      };
      await pumpPage(tester);
      expect(find.text('Not backed up yet'), findsWidgets);

      await tester.tap(find.text('Save a backup file'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lock-backup')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('backup-password')), 'kariakoo');
      await tester.enterText(
          find.byKey(const ValueKey('backup-password-again')), 'kariakoX');
      await tester.tap(find.widgetWithText(AppButton, 'Create backup'));
      await tester.pumpAndSettle();
      expect(find.text("The two passwords don't match."), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('backup-password-again')), 'kariakoo');
      await tester.tap(find.widgetWithText(AppButton, 'Create backup'));
      await settle(tester);

      expect(find.text('Backup ready'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppButton, 'Share or send'));
      await settle(tester);
      expect(BackupService.readInfo(shared!).locked, isTrue);
      expect(find.text('Your shop is backed up'), findsOneWidget);
      expect(find.text('Last backup just now'), findsOneWidget);
    });

    testWidgets('restore a locked file: wrong password, then right',
        (tester) async {
      late Uint8List bytes;
      await tester.runAsync(() async {
        await _fillShop(phone);
        bytes = await BackupService.create(password: 'kariakoo');
        await HiveDatabase.productBox.clear();
      });
      BackupFiles.pick = () async => bytes;
      await pumpPage(tester);

      await tester.tap(find.text('Restore from a file'));
      await settle(tester);
      expect(find.text('Restore this backup?'), findsOneWidget);
      expect(find.text('Duka la Asha'), findsOneWidget);
      expect(find.textContaining('Locked with a password'), findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey('restore-password')), 'wrong1');
      await tester.tap(find.widgetWithText(AppButton, 'Restore'));
      await settle(tester);
      expect(find.text('Wrong password. Try again.'), findsOneWidget);
      expect(HiveDatabase.productBox.isEmpty, isTrue);

      await tester.enterText(
          find.byKey(const ValueKey('restore-password')), 'kariakoo');
      await tester.tap(find.widgetWithText(AppButton, 'Restore'));
      await settle(tester);
      expect(find.text('Home stub'), findsOneWidget);
      expect(find.textContaining('Restored.'), findsOneWidget);
      expect(HiveDatabase.productBox.length, 2);
    });

    testWidgets('signed in: restore is explained, not done', (tester) async {
      var picked = false;
      BackupFiles.pick = () async {
        picked = true;
        return null;
      };
      await tester.runAsync(() => HiveDatabase.settingsBox.putAll({
            'sync_auth_token': 't',
            'sync_business_name': 'Duka la Asha',
          }));
      await pumpPage(tester);
      expect(find.textContaining('Signed in to Duka la Asha'), findsOneWidget);
      await tester.tap(find.text('Restore from a file'));
      await tester.pump();
      expect(picked, isFalse);
      expect(find.textContaining('Sign out first'), findsWidgets);
    });
  });
}
