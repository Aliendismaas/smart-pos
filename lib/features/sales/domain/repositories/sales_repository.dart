import '../entities/sale_transaction.dart';
import '../sales_queries.dart';

abstract class SalesRepository {
  Future<void> saveSale(SaleTransaction transaction);

  /// Every sale. Slow with years of sales; screens use [queries].
  Future<List<SaleTransaction>> getAllSales();

  /// Answers about the sales without loading them all.
  SalesQueries get queries;
}
