import '../../../../core/services/sync_service.dart';
import '../../../../core/sync/sync_collections.dart';
import '../../domain/entities/sale_transaction.dart';
import '../../domain/repositories/sales_repository.dart';
import '../../domain/sales_queries.dart';
import '../app_sales.dart';
import '../../../safety/activity_log.dart';

class SalesRepositoryImpl implements SalesRepository {
  @override
  Future<void> saveSale(SaleTransaction transaction) async {
    await AppSales.put(transaction);

    await SyncService.record('sales', transaction.id, saleToSync(transaction));
    if (transaction.isReturn) {
      await ActivityLog.add(ActivityKind.refund,
          subject: '#${transaction.returnOfReceipt}',
          amount: transaction.totalAmount.abs(),
          note: transaction.returnNote ?? '',
          byName: transaction.servedByName);
    } else if (transaction.plainDiscount > 0) {
      await ActivityLog.add(ActivityKind.discount,
          subject: '#${transaction.receiptNumber}',
          amount: transaction.plainDiscount,
          byName: transaction.servedByName);
    }
  }

  @override
  Future<List<SaleTransaction>> getAllSales() async => queries.all();

  @override
  SalesQueries get queries => AppSales.queries;
}
