import '../../inventory/data/inventory_store.dart';
import '../../inventory/domain/stock_move.dart';
import '../../product/domain/repositories/product_repository.dart';
import '../domain/entities/sale_transaction.dart';
import '../domain/repositories/sales_repository.dart';
import '../domain/sale_returns.dart';
import '../../../core/l10n/l10n.dart';

class ReturnException implements Exception {
  final String message;

  /// Everything on the sale has already come back.
  final bool nothingLeft;

  const ReturnException(this.message, {this.nothingLeft = false});

  @override
  String toString() => message;
}

/// Records a return: saves the refund, and puts the items back in stock
/// or writes them off when they can't be sold again.
class SaleReturnService {
  final SalesRepository _sales;
  final ProductRepository _products;
  final InventoryStore _inventory;

  SaleReturnService({
    required SalesRepository sales,
    required ProductRepository products,
    InventoryStore? inventory,
  })  : _sales = sales,
        _products = products,
        _inventory = inventory ?? InventoryStore();

  /// Returns [quantities] (line index → units) from [sale] and gives the
  /// money back by [refundMethod] ('Pay later' takes it off the
  /// customer's debt). When [backInStock] is false the units are written
  /// off as damaged, so their cost counts as a loss.
  Future<SaleTransaction> record({
    required SaleTransaction sale,
    required Map<int, double> quantities,
    required String refundMethod,
    required bool backInStock,
    bool withCharges = false,
    String note = '',
    String? servedById,
    String? servedByName,
    DateTime? now,
  }) async {
    if (sale.isReturn) {
      throw ReturnException(tr('A return can\'t be returned again.'));
    }
    if (refundMethod == SaleTransaction.payLater && sale.customerId == null) {
      throw ReturnException(tr('Only a customer\'s sale can come off debt.'));
    }
    // Read its returns afresh so a return made on another phone counts.
    final all = _sales.queries.returnsOf(sale.id);
    final record = SaleReturns.build(
      sale: sale,
      quantities: quantities,
      refundMethod: refundMethod,
      all: all,
      withCharges: withCharges,
      note: note,
      servedById: servedById,
      servedByName: servedByName,
      now: now,
    );
    if (record == null) {
      throw ReturnException(tr('Nothing left to return on this sale.'),
          nothingLeft: true);
    }
    await _sales.saveSale(record);

    for (final item in record.items) {
      // Custom invoice lines (a service, delivery) have no stock.
      if (item.productId.isEmpty) continue;
      // In product units: 2 boxes of 24 put 48 back.
      final units = item.stockUnits.abs();
      if (backInStock) {
        final result = await _products.adjustStock(item.productId, units);
        result.fold((f) => throw ReturnException(f.message), (_) {});
      } else {
        // The return adds the units and the write-off takes them away
        // again, so stock stays the same and the history shows both.
        await _inventory.saveMove(StockMove.create(
          productId: item.productId,
          productName: item.productName,
          kind: StockMoveKind.damaged,
          quantity: -units,
          unitCost: item.perUnit > 0 ? item.costPrice / item.perUnit : item.costPrice,
          note: tr('Returned on #{receiptNumber}', {'receiptNumber': sale.receiptNumber}),
          time: record.dateTime,
        ));
      }
    }
    return record;
  }
}
