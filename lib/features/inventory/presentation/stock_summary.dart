import '../../product/domain/entities/product.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import '../domain/stock_move.dart';

/// What's on the shelves and what needs restocking.
class StockSummary {
  /// Products whose stock is counted.
  final int tracked;
  final int units;
  final double valueAtCost;
  final double valueAtPrice;

  /// Products in stock with no cost price, left out of [valueAtCost].
  final int withoutCost;

  /// Out of stock, then low (lowest first).
  final List<Product> out;
  final List<Product> low;

  const StockSummary({
    required this.tracked,
    required this.units,
    required this.valueAtCost,
    required this.valueAtPrice,
    required this.withoutCost,
    required this.out,
    required this.low,
  });

  int get needRestock => out.length + low.length;

  factory StockSummary.of(List<Product> products) {
    var tracked = 0, units = 0, withoutCost = 0;
    var cost = 0.0, price = 0.0;
    final out = <Product>[], low = <Product>[];
    for (final p in products) {
      if (!p.trackStock) continue;
      tracked++;
      if (p.isOutOfStock) out.add(p);
      if (p.isLowStock) low.add(p);
      if (p.stock <= 0) continue;
      units += p.stock;
      price += p.stock * p.price;
      if (p.costPrice > 0) {
        cost += p.stock * p.costPrice;
      } else {
        withoutCost++;
      }
    }
    int byName(Product a, Product b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    out.sort(byName);
    low.sort((a, b) {
      final d = a.stock.compareTo(b.stock);
      return d != 0 ? d : byName(a, b);
    });
    return StockSummary(
      tracked: tracked,
      units: units,
      valueAtCost: cost,
      valueAtPrice: price,
      withoutCost: withoutCost,
      out: out,
      low: low,
    );
  }
}

/// Units of each product sold in the [days] before [now].
Map<String, int> unitsSold(List<SaleTransaction> sales,
    {required DateTime now, int days = 30}) {
  final from = now.subtract(Duration(days: days));
  final result = <String, int>{};
  for (final s in sales) {
    if (s.dateTime.isBefore(from) || s.dateTime.isAfter(now)) continue;
    for (final i in s.items) {
      result[i.productId] = (result[i.productId] ?? 0) + i.quantity;
    }
  }
  return result;
}

/// A line in the stock history: a [StockMove] or a sale.
class StockEvent {
  final DateTime time;
  final String productId;
  final String productName;

  /// Null for sales.
  final StockMoveKind? kind;
  final int quantity;
  final String detail;

  /// Receipt number for sales, so the row can open the receipt.
  final SaleTransaction? sale;

  const StockEvent({
    required this.time,
    required this.productId,
    required this.productName,
    required this.kind,
    required this.quantity,
    this.detail = '',
    this.sale,
  });

  bool get isSale => kind == null;

  /// Moves and sale lines together, newest first.
  static List<StockEvent> merge(
      List<StockMove> moves, List<SaleTransaction> sales) {
    final events = <StockEvent>[
      for (final m in moves)
        StockEvent(
          time: m.time,
          productId: m.productId,
          productName: m.productName,
          kind: m.kind,
          quantity: m.quantity,
          detail: [
            if ((m.supplierName ?? '').isNotEmpty) m.supplierName!,
            if (m.note.isNotEmpty) m.note,
          ].join(' · '),
        ),
      for (final s in sales)
        for (final i in s.items)
          StockEvent(
            time: s.dateTime,
            productId: i.productId,
            productName: i.productName,
            kind: null,
            quantity: -i.quantity,
            detail: '#${s.receiptNumber}',
            sale: s,
          ),
    ]..sort((a, b) => b.time.compareTo(a.time));
    return events;
  }
}
