import '../entities/sale_transaction.dart';
import '../repositories/sales_repository.dart';

class SaveSaleUseCase {
  final SalesRepository repository;
  SaveSaleUseCase(this.repository);

  Future<void> call(SaleTransaction transaction) =>
      repository.saveSale(transaction);
}

class GetAllSalesUseCase {
  final SalesRepository repository;
  GetAllSalesUseCase(this.repository);

  Future<List<SaleTransaction>> call() => repository.getAllSales();
}
