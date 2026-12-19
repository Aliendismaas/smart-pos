import 'dart:io';
import 'dart:typed_data';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/product/data/models/product_model.dart';
import '../../features/shop/data/models/shop_model.dart';
import '../../features/sales/data/models/sale_item_model.dart';
import '../../features/sales/data/models/sale_transaction_model.dart';
import '../../features/expenses/data/models/expense_model.dart';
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

    // Register Adapters
    Hive.registerAdapter(ProductModelAdapter());
    Hive.registerAdapter(ShopModelAdapter());
    Hive.registerAdapter(SaleItemModelAdapter());
    Hive.registerAdapter(SaleTransactionModelAdapter());
    Hive.registerAdapter(ExpenseModelAdapter());

    await Hive.openBox(businessesBoxName);
    await openBusiness(Businesses.folderOf(Businesses.currentKey));
  }

  /// The app's own folder. Replaceable in tests.
  static Future<Directory> Function() documents =
      getApplicationDocumentsDirectory;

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
    final dir = await businessDirectory();
    if (bytes == null) await dir.create(recursive: true);
    final path = bytes == null ? dir.path : null;
    // Open Boxes in parallel (they are independent files).
    await Future.wait([
      Hive.openBox<ProductModel>(productBoxName, path: path, bytes: bytes),
      Hive.openBox<ShopModel>(shopBoxName, path: path, bytes: bytes),
      // Generic box for simple key-value
      Hive.openBox(settingsBoxName, path: path, bytes: bytes),
      Hive.openBox<SaleTransactionModel>(salesBoxName, path: path, bytes: bytes),
      Hive.openBox<ExpenseModel>(expensesBoxName, path: path, bytes: bytes),
      // Generic box for queued sync operations
      Hive.openBox(syncQueueBoxName, path: path, bytes: bytes),
      Hive.openBox(dayBookBoxName, path: path, bytes: bytes),
      Hive.openBox(customersBoxName, path: path, bytes: bytes),
      Hive.openBox(inventoryBoxName, path: path, bytes: bytes),
      Hive.openBox(staffBoxName, path: path, bytes: bytes),
      Hive.openBox(invoicesBoxName, path: path, bytes: bytes),
      Hive.openBox(safetyBoxName, path: path, bytes: bytes),
    ]);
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
    inventoryBoxName,
    staffBoxName,
    invoicesBoxName,
    safetyBoxName,
  ];

  /// Closes the open business's boxes, with everything written.
  static Future<void> closeBusiness() async {
    for (final name in _businessBoxes) {
      if (!Hive.isBoxOpen(name)) continue;
      await switch (name) {
        productBoxName => productBox.close(),
        shopBoxName => shopBox.close(),
        salesBoxName => salesBox.close(),
        expensesBoxName => expensesBox.close(),
        _ => Hive.box(name).close(),
      };
    }
  }

  static Box<ProductModel> get productBox =>
      Hive.box<ProductModel>(productBoxName);
  static Box<ShopModel> get shopBox => Hive.box<ShopModel>(shopBoxName);
  static Box get settingsBox => Hive.box(settingsBoxName);
  static Box<SaleTransactionModel> get salesBox =>
      Hive.box<SaleTransactionModel>(salesBoxName);
  static Box<ExpenseModel> get expensesBox =>
      Hive.box<ExpenseModel>(expensesBoxName);
  static Box get syncQueueBox => Hive.box(syncQueueBoxName);
}
