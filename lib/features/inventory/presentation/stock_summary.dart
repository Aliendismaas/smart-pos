import 'package:intl/intl.dart';

import '../../product/domain/entities/product.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import '../domain/stock_move.dart';
import '../domain/stock_places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/utils/qty.dart';

/// What's on the shelves and what needs restocking.
class StockSummary {
  /// Products whose stock is counted.
  final int tracked;
  final double units;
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
    var tracked = 0, withoutCost = 0;
    var units = 0.0;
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
      units: roundQty(units),
      valueAtCost: cost,
      valueAtPrice: price,
      withoutCost: withoutCost,
      out: out,
      low: low,
    );
  }
}

/// Product units of each product sold in the [days] before [now] (a box
/// of 24 counts 24).
Map<String, double> unitsSold(List<SaleTransaction> sales,
    {required DateTime now, int days = 30}) {
  final from = now.subtract(Duration(days: days));
  final result = <String, double>{};
  for (final s in sales) {
    if (s.dateTime.isBefore(from) || s.dateTime.isAfter(now)) continue;
    for (final i in s.items) {
      result[i.productId] = roundQty((result[i.productId] ?? 0) + i.stockUnits);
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

  /// In product units.
  final double quantity;

  /// Units moved between places, when that is what happened; [quantity] is
  /// then 0.
  final double moved;
  final String detail;

  /// Receipt number for sales, so the row can open the receipt.
  final SaleTransaction? sale;

  const StockEvent({
    required this.time,
    required this.productId,
    required this.productName,
    required this.kind,
    required this.quantity,
    this.moved = 0,
    this.detail = '',
    this.sale,
  });

  bool get isSale => kind == null;

  /// Moves and sale lines together, newest first.
  static List<StockEvent> merge(
      List<StockMove> moves, List<SaleTransaction> sales) {
    final events = <StockEvent>[
      for (final m in moves)
        // Putting a date on stock doesn't change how much there is.
        if (m.kind != StockMoveKind.dated)
        StockEvent(
          time: m.time,
          productId: m.productId,
          productName: m.productName,
          kind: m.kind,
          quantity: m.quantity,
          moved: m.movedQuantity,
          detail: [
            if (m.kind == StockMoveKind.moved)
              '${StockPlace.label(m.placeName)} → '
                  '${StockPlace.label(m.toPlaceName)}'
            else if (m.placeName != null)
              m.placeName!,
            if ((m.supplierName ?? '').isNotEmpty) m.supplierName!,
            if (m.expiry != null)
              tr('Exp. {date}',
                  {'date': DateFormat('d MMM y').format(m.expiry!)}),
            if (m.batchNo.isNotEmpty) m.batchNo,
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
            quantity: -i.stockUnits,
            detail: '#${s.receiptNumber}',
            sale: s,
          ),
    ]..sort((a, b) => b.time.compareTo(a.time));
    return events;
  }
}
