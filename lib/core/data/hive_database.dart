import 'package:hive_flutter/hive_flutter.dart';
import '../../features/product/data/models/product_model.dart';
import '../../features/shop/data/models/shop_model.dart';
import '../../features/sales/data/models/sale_item_model.dart';
import '../../features/sales/data/models/sale_transaction_model.dart';
import '../../features/expenses/data/models/expense_model.dart';

class HiveDatabase {
  static const String productBoxName = 'products';
  static const String shopBoxName = 'shop';
  static const String settingsBoxName = 'settings';
  static const String salesBoxName = 'sales';
  static const String expensesBoxName = 'expenses';
  static const String syncQueueBoxName = 'sync_queue';

  /// Cash drawer and end-of-day closes, one map per day.
  static const String dayBookBoxName = 'day_book';

  /// Customers and their debt payments, as maps.
  static const String customersBoxName = 'customers';

  /// Stock moves (received, counted, written off) and suppliers, as maps.
  static const String inventoryBoxName = 'inventory';

  /// Staff and their PIN hashes, as maps (keys `u:<id>`).
  static const String staffBoxName = 'staff';

  static Future<void> init() async {
    await Hive.initFlutter();

    // Register Adapters
    Hive.registerAdapter(ProductModelAdapter());
    Hive.registerAdapter(ShopModelAdapter());
    Hive.registerAdapter(SaleItemModelAdapter());
    Hive.registerAdapter(SaleTransactionModelAdapter());
    Hive.registerAdapter(ExpenseModelAdapter());

    // Open Boxes in parallel (they are independent files).
    await Future.wait([
      Hive.openBox<ProductModel>(productBoxName),
      Hive.openBox<ShopModel>(shopBoxName),
      Hive.openBox(settingsBoxName), // Generic box for simple key-value
      Hive.openBox<SaleTransactionModel>(salesBoxName),
      Hive.openBox<ExpenseModel>(expensesBoxName),
      Hive.openBox(syncQueueBoxName), // Generic box for queued sync operations
      Hive.openBox(dayBookBoxName),
      Hive.openBox(customersBoxName),
      Hive.openBox(inventoryBoxName),
      Hive.openBox(staffBoxName),
    ]);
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
