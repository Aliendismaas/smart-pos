import '../entities/sale_transaction.dart';

abstract class SalesRepository {
  Future<void> saveSale(SaleTransaction transaction);
  Future<List<SaleTransaction>> getAllSales();
}
