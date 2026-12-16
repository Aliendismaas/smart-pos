import '../../../../core/data/hive_database.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/sync/sync_collections.dart';
import '../../domain/entities/sale_transaction.dart';
import '../../domain/repositories/sales_repository.dart';
import '../models/sale_transaction_model.dart';

class SalesRepositoryImpl implements SalesRepository {
  @override
  Future<void> saveSale(SaleTransaction transaction) async {
    final model = SaleTransactionModel.fromEntity(transaction);
    await HiveDatabase.salesBox.put(model.id, model);

    await SyncService.record('sales', transaction.id, saleToSync(transaction));
  }

  @override
  Future<List<SaleTransaction>> getAllSales() async {
    return HiveDatabase.salesBox.values.toList();
  }
}
