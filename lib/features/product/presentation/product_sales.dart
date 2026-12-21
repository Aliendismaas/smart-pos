import '../../../core/utils/qty.dart';
import '../../sales/domain/entities/sale_transaction.dart';

/// What one product sold in all recorded sales, less what came back.
class ProductSales {
  /// In product units (a box of 24 counts 24).
  final double units;

  /// What customers paid for it, after discounts.
  final double revenue;

  const ProductSales(this.units, this.revenue);

  factory ProductSales.of(String productId, List<SaleTransaction> sales) {
    var units = 0.0, revenue = 0.0;
    for (final sale in sales) {
      if (!sale.items.any((i) => i.productId == productId)) continue;
      // Line totals are before the discount; scale them to what was paid.
      final lines = sale.items.fold<double>(0, (sum, i) => sum + i.total);
      final paidRatio = lines != 0 ? sale.itemsPaid / lines : 1.0;
      for (final item in sale.items) {
        if (item.productId != productId) continue;
        units += item.stockUnits;
        revenue += item.total * paidRatio;
      }
    }
    return ProductSales(roundQty(units), revenue);
  }
}
