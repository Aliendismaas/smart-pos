import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/product/data/models/product_model.dart';
import '../../features/shop/data/models/shop_model.dart';
import '../../features/sales/data/models/sale_item_model.dart';
import '../../features/sales/data/models/sale_transaction_model.dart';
import '../../features/expenses/data/models/expense_model.dart';
import '../db/app_db.dart';
import '../db/hive_move.dart';
import '../db/sale_table.dart';
import '../db/sql_box.dart';
import '../utils/on_web.dart';
import 'app_files.dart';
import 'businesses.dart';

class HiveDatabase {
  static const String productBoxName = 'products';
  static const String shopBoxName = 'shop';
  static const String settingsBoxName = 'settings';
  static const String salesBoxName = 'sales';
  static const String expensesBoxName = 'expenses';
  static const String syncQueueBoxName = 'sync_queue';

  /// Cash drawer and end-of-day closes, one map per day; also workers
  /// (`w:`), attendance (`d:`), bonuses (`y:`), money accounts (`b:`) and
  /// what moved between them (`x:`).
  static const String dayBookBoxName = 'day_book';

  /// Customers and their debt payments, as maps.
  static const String customersBoxName = 'customers';

  /// Stock moves (received, counted, written off) and suppliers, as maps.
  static const String inventoryBoxName = 'inventory';

  /// Staff and their PIN hashes, as maps (keys `u:<id>`).
  static const String staffBoxName = 'staff';

  /// Invoices and estimates, as maps (keys `i:<id>`).
  static const String invoicesBoxName = 'invoices';

  /// Recycle bin (`t:<id>`) and activity log (`a:<id>`), as maps.
  static const String safetyBoxName = 'safety';

  /// Which businesses are on this phone (see [Businesses]). Shared; every
  /// other box belongs to one business.
  static const String businessesBoxName = 'businesses';

  static Future<void> init() async {
    await Hive.initFlutter();
    // Not in Documents, where people tidy up and OneDrive copies files.
    if (onWindows) Hive.init((await documents()).path);

    // Register Adapters
    Hive.registerAdapter(ProductModelAdapter());
    Hive.registerAdapter(ShopModelAdapter());
    Hive.registerAdapter(SaleItemModelAdapter());
    Hive.registerAdapter(SaleTransactionModelAdapter());
    Hive.registerAdapter(ExpenseModelAdapter());

    await Hive.openBox(businessesBoxName);
    await AppFiles.init();
    await AppDb.load();
    await openBusiness(Businesses.folderOf(Businesses.currentKey));
  }

  /// The app's own folder. Replaceable in tests.
  static Future<Directory> Function() documents = _documents;

  /// A browser has no folders: there it's only the start of each path.
  static Future<Directory> _documents() async {
    if (onWeb) return Directory('/trezora');
    if (!onWindows) return getApplicationDocumentsDirectory();
    // Lets a test run (debug or profile build) keep away from the shop's
    // own data. A shop's release build never reads it.
    final other = !kReleaseMode ? Platform.environment['TREZORA_DATA'] : null;
    return other == null || other.isEmpty
        ? await getApplicationSupportDirectory()
        : await Directory(other).create(recursive: true);
  }

  /// Where the open business keeps its files: its place inside [documents],
  /// '' for the first one.
  static String _folder = '';

  static Future<Directory> businessDirectory() async {
    final docs = await documents();
    return _folder.isEmpty ? docs : Directory('${docs.path}/$_folder');
  }

  /// Opens the boxes of the business kept in [folder]. With [bytes] they
  /// live in memory only (tests).
  static Future<void> openBusiness(String folder, {Uint8List? bytes}) async {
    _folder = folder;
    String? path;
    if (bytes == null && !onWeb) {
      final dir = await businessDirectory();
      await dir.create(recursive: true);
      path = dir.path;
    }
    // The growing data lives in SQLite beside the boxes (in a browser, in
    // IndexedDB, see db_open_web.dart).
    if (path != null) {
      AppDb.openIn(path);
    } else if (bytes != null) {
      AppDb.openInMemory();
    } else if (onWeb) {
      final where = _webFolder(folder);
      // The browser's storage has no folders; tests trying the web
      // version on a computer do.
      if (!kIsWeb) Directory(where).createSync(recursive: true);
      AppDb.openIn(where);
    }
    _inDb = AppDb.isOpen;
    Future<void> open<T>(String name) =>
        Hive.openBox<T>(_stored(name), path: path, bytes: bytes);
    // Open Boxes in parallel (they are independent files).
    await Future.wait([
      open<ProductModel>(productBoxName),
      open<ShopModel>(shopBoxName),
      // Generic box for simple key-value
      open<dynamic>(settingsBoxName),
      // Sales live in SQLite; the Hive box is only opened to move them.
      if (!AppDb.isOpen) open<SaleTransactionModel>(salesBoxName),
      open<ExpenseModel>(expensesBoxName),
      // Generic box for queued sync operations
      open<dynamic>(syncQueueBoxName),
      for (final name in [
        dayBookBoxName,
        customersBoxName,
        inventoryBoxName,
        invoicesBoxName,
      ])
        if (!_inDb || !sqlBoxNames.contains(name)) open<dynamic>(name),
      open<dynamic>(staffBoxName),
      open<dynamic>(safetyBoxName),
    ]);
    if (_inDb) {
      for (final name in sqlBoxNames) {
        if (HiveMove.moved(HiveMove.boxKey(name))) continue;
        final old =
            await Hive.openBox(_stored(name), path: path, bytes: bytes);
        HiveMove.box(name, old);
        // Kept on disk as it was, as a safety copy; no longer read.
        await old.close();
      }
    }
    if (AppDb.isOpen && !HiveMove.moved(HiveMove.salesKey)) {
      final old = await Hive.openBox<SaleTransactionModel>(_stored(salesBoxName),
          path: path, bytes: bytes);
      HiveMove.sales(old);
      // Kept on disk as it was, as a safety copy; no longer read.
      await old.close();
    }
  }

  /// What the box [name] is called in storage. Browsers keep boxes by name
  /// only and ignore the folder, so there every business after the first
  /// has its own names; otherwise their data would mix.
  static String _stored(String name) => _storedIn(_folder, name);

  /// Where a browser keeps the database of the business in [folder].
  static String _webFolder(String folder) =>
      '$webDatabaseRoot/${folder.isEmpty ? 'main' : folder.split('/').last}';

  /// Tests trying the web version on a computer put it in a temp folder.
  @visibleForTesting
  static String webDatabaseRoot = '/trezora';

  static String _storedIn(String folder, String name) =>
      onWeb && folder.isNotEmpty && _businessBoxes.contains(name)
          ? '$name@${folder.split('/').last}'
          : name;

  /// The open business's box [name]. Always use this and [isOpen], never
  /// Hive.box: see [_stored].
  static Box<E> box<E>(String name) => _inDb && sqlBoxNames.contains(name)
      ? SqlBox.of(name) as Box<E>
      : Hive.box<E>(_stored(name));

  static bool isOpen(String name) => _inDb && sqlBoxNames.contains(name)
      ? AppDb.isOpen
      : Hive.isBoxOpen(_stored(name));

  /// Boxes kept in SQLite (see SqlBox) when the business has a database.
  static const sqlBoxNames = {
    inventoryBoxName,
    invoicesBoxName,
    customersBoxName,
    dayBookBoxName,
  };

  /// Whether the open business keeps [sqlBoxNames] in SQLite.
  static bool get inDb => _inDb;
  static bool _inDb = false;

  /// Deletes the Hive copies left on disk by the move to SQLite.
  static Future<void> deleteHiveCopies() async {
    if (!_inDb) return;
    final path = onWeb ? null : (await businessDirectory()).path;
    for (final name in sqlBoxNames) {
      if (!Hive.isBoxOpen(_stored(name))) {
        await Hive.deleteBoxFromDisk(_stored(name), path: path);
      }
    }
  }

  /// Deletes every sale of the open business, with the old Hive copy left
  /// from the move to SQLite.
  static Future<void> clearSales() async {
    if (AppDb.isOpen) SaleTable.clear();
    if (isOpen(salesBoxName)) {
      await box<SaleTransactionModel>(salesBoxName).clear();
    } else {
      await Hive.deleteBoxFromDisk(_stored(salesBoxName),
          path: onWeb ? null : (await businessDirectory()).path);
    }
  }

  /// Removes everything the closed business in [folder] kept here.
  static Future<void> deleteBusiness(String folder) async {
    assert(folder.isNotEmpty && folder != _folder);
    if (onWeb) {
      for (final name in _businessBoxes) {
        await Hive.deleteBoxFromDisk(_storedIn(folder, name));
      }
      AppDb.deleteFile('${_webFolder(folder)}/${AppDb.fileName}');
    }
    await AppFiles.deleteFolder('${(await documents()).path}/$folder');
  }

  static const _businessBoxes = [
    productBoxName,
    shopBoxName,
    settingsBoxName,
    salesBoxName,
    expensesBoxName,
    syncQueueBoxName,
    dayBookBoxName,
    customersBoxName,
    dayBookBoxName,
    inventoryBoxName,
    staffBoxName,
    invoicesBoxName,
    customersBoxName,
    dayBookBoxName,
    safetyBoxName,
  ];

  /// Closes the open business's boxes, with everything written.
  static Future<void> closeBusiness() async {
    _inDb = false;
    SqlBox.forget();
    AppDb.close();
    await AppDb.flush();
    for (final name in _businessBoxes) {
      if (!isOpen(name)) continue;
      await switch (name) {
        productBoxName => productBox.close(),
        shopBoxName => shopBox.close(),
        salesBoxName => box<SaleTransactionModel>(name).close(),
        expensesBoxName => expensesBox.close(),
        _ => box(name).close(),
      };
    }
  }

  static Box<ProductModel> get productBox =>
      box<ProductModel>(productBoxName);
  static Box<ShopModel> get shopBox => box<ShopModel>(shopBoxName);
  static Box get settingsBox => box(settingsBoxName);
  static Box<ExpenseModel> get expensesBox =>
      box<ExpenseModel>(expensesBoxName);
  static Box get syncQueueBox => box(syncQueueBoxName);
}
