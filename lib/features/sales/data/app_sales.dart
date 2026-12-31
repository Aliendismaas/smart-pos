import 'package:hive/hive.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/db/app_db.dart';
import '../../../core/db/sale_table.dart';
import '../domain/entities/sale_transaction.dart';
import '../domain/sales_queries.dart';
import 'models/sale_transaction_model.dart';

/// Where the open business's sales are: SQLite, or the Hive box when no
/// database is open (some tests).
abstract final class AppSales {
  static bool get _sqlite => AppDb.isOpen || !_hiveOpen;

  static bool get _hiveOpen => HiveDatabase.isOpen(HiveDatabase.salesBoxName);

  static Box<SaleTransactionModel> get _hive =>
      HiveDatabase.box<SaleTransactionModel>(HiveDatabase.salesBoxName);

  static SalesQueries get queries =>
      _sqlite ? const SqliteSales() : ListSales(() => _hive.values);

  static Future<void> put(SaleTransaction sale) => putAll([sale]);

  static Future<void> putAll(Iterable<SaleTransaction> sales) async {
    if (_sqlite) return SaleTable.putAll(sales);
    await _hive.putAll({
      for (final s in sales) s.id: SaleTransactionModel.fromEntity(s),
    });
  }

  static Future<void> delete(String id) async {
    if (_sqlite) return SaleTable.delete(id);
    await _hive.delete(id);
  }

  /// Replaces every sale with [sales], all or nothing.
  static Future<void> replaceAll(Iterable<SaleTransaction> sales) async {
    if (_sqlite) {
      AppDb.transaction((_) {
        SaleTable.clear();
        SaleTable.putAll(sales);
      });
      return;
    }
    await _hive.clear();
    await putAll(sales);
  }
}

/// [SalesQueries] answered by SQLite ([SaleTable]).
class SqliteSales extends SalesQueries {
  const SqliteSales();

  @override
  List<SaleTransaction> all() => SaleTable.all();

  @override
  List<SaleTransaction> between(DateTime from, DateTime to) =>
      SaleTable.between(from, to);

  @override
  List<SaleTransaction> since(DateTime from) => SaleTable.since(from);

  @override
  List<SaleTransaction> latest(int n) => SaleTable.latest(n);

  @override
  List<SaleTransaction> withCustomer() => SaleTable.withCustomer();

  @override
  List<SaleTransaction> ofCustomer(String id) => SaleTable.ofCustomer(id);

  @override
  List<SaleTransaction> withPoints() => SaleTable.withPoints();

  @override
  List<SaleTransaction> withProducts(Set<String> productIds) =>
      SaleTable.withProducts(productIds);

  @override
  List<SaleTransaction> withProductNamed(String query) =>
      SaleTable.withProductNamed(query);

  @override
  List<SaleTransaction> returnsOf(String id) => SaleTable.returnsOf(id);

  @override
  SaleTransaction? byId(String id) => SaleTable.byId(id);

  @override
  List<SaleMoney> money() => SaleTable.money();

  @override
  int countMatching(String query) => SaleTable.countMatching(query);

  @override
  int countIn(DateTime from, DateTime to) => SaleTable.countBetween(from, to);

  @override
  int get count => SaleTable.count;

  @override
  bool get isEmpty => SaleTable.isEmpty;
}
