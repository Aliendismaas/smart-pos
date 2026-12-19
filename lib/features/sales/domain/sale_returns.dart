import 'package:uuid/uuid.dart';

import 'entities/sale_charge.dart';
import 'entities/sale_item.dart';
import 'entities/sale_transaction.dart';
import '../../../core/l10n/l10n.dart';
import '../../loyalty/loyalty.dart';
import '../../../core/utils/qty.dart';

/// Why items came back, offered as quick choices on the return screen.
enum ReturnReason {
  changedMind('Changed mind', resellable: true),
  wrongItem('Wrong item', resellable: true),
  damaged('Damaged or faulty', resellable: false),
  expired('Expired', resellable: false),
  other('Other', resellable: true);

  final String _label;

  /// Whether the items can usually go back on the shelf.
  final bool resellable;

  const ReturnReason(this._label, {required this.resellable});

  String get label => tr(_label);
}

/// How much of a sale has come back so far.
enum ReturnStatus { none, partly, fully }

/// Works out what can still be returned from a sale and builds the return
/// record. Returns are sales with negative quantities and amounts that
/// point at the original sale ([SaleTransaction.returnOfId]).
abstract final class SaleReturns {
  /// The returns made against [sale], oldest first.
  static List<SaleTransaction> of(
      SaleTransaction sale, Iterable<SaleTransaction> all) {
    return [
      for (final s in all)
        if (s.returnOfId == sale.id) s,
    ]..sort((a, b) => a.dateTime.compareTo(b.dateTime));
  }

  /// Lines are matched by product and by what one quantity was (a piece
  /// or a box of 24), so pieces and boxes of one product stay apart.
  static String _lineKey(SaleItem i) => '${i.productId}|${i.perUnit}';

  /// Quantities already returned from each line of [sale], by line index.
  ///
  /// When the same product is on more than one line, the earlier line is
  /// filled first.
  static List<double> returnedPerLine(
      SaleTransaction sale, Iterable<SaleTransaction> returns) {
    final back = <String, double>{};
    for (final r in returns) {
      if (r.returnOfId != sale.id) continue;
      for (final i in r.items) {
        back[_lineKey(i)] = roundQty((back[_lineKey(i)] ?? 0) + i.quantity.abs());
      }
    }
    return [
      for (final item in sale.items)
        () {
          final key = _lineKey(item);
          final available = back[key] ?? 0;
          final used = available < item.quantity ? available : item.quantity;
          back[key] = roundQty(available - used);
          return used;
        }(),
    ];
  }

  /// Quantities still returnable on each line of [sale], by line index.
  static List<double> leftPerLine(
      SaleTransaction sale, Iterable<SaleTransaction> all) {
    final returned = returnedPerLine(sale, all);
    return [
      for (var i = 0; i < sale.items.length; i++)
        () {
          final left = roundQty(sale.items[i].quantity - returned[i]);
          return left < 0 ? 0.0 : left;
        }(),
    ];
  }

  static ReturnStatus status(
      SaleTransaction sale, Iterable<SaleTransaction> all) {
    if (sale.isReturn) return ReturnStatus.none;
    final returned = returnedPerLine(sale, all);
    final units = returned.fold<double>(0, (n, q) => n + q);
    if (units == 0) return ReturnStatus.none;
    final left = leftPerLine(sale, all).fold<double>(0, (n, q) => n + q);
    return left <= 0 ? ReturnStatus.fully : ReturnStatus.partly;
  }

  /// Money already given back on [sale] (positive).
  static double refunded(SaleTransaction sale, Iterable<SaleTransaction> all) =>
      of(sale, all).fold<double>(0, (sum, r) => sum - r.totalAmount);

  /// Share of each line's price the customer actually paid, after the
  /// sale's discount.
  static double _paidRatio(SaleTransaction sale) {
    final lines = sale.items.fold<double>(0, (sum, i) => sum + i.total);
    return lines > 0 ? sale.itemsPaid / lines : 1.0;
  }

  /// Extra charges (delivery, packing) not given back yet. They are given
  /// back together or not at all.
  static List<SaleCharge> chargesLeft(
      SaleTransaction sale, Iterable<SaleTransaction> all) {
    if (sale.isReturn || of(sale, all).any((r) => r.charges.isNotEmpty)) {
      return const [];
    }
    return sale.charges;
  }

  static double _round(double v) => (v * 100).roundToDouble() / 100;

  /// What returning [quantities] (line index → units) gives back, before
  /// the record is made. Matches [build].
  static double refundFor(SaleTransaction sale, Map<int, double> quantities,
      Iterable<SaleTransaction> all,
      {bool withCharges = false}) {
    final r = build(
      sale: sale,
      quantities: quantities,
      refundMethod: sale.paymentMethod,
      all: all,
      withCharges: withCharges,
      id: 'preview',
    );
    return r == null ? 0 : -r.totalAmount;
  }

  /// The return record for [quantities] (line index → units to return),
  /// or null when nothing is being returned.
  ///
  /// Quantities are capped at what is still returnable. The refund is each
  /// line's share of what was paid, so a discount on the sale is shared
  /// out; the last return of a sale gives back exactly what is left.
  /// Extra charges stay with the shop unless [withCharges].
  static SaleTransaction? build({
    required SaleTransaction sale,
    required Map<int, double> quantities,
    required String refundMethod,
    required Iterable<SaleTransaction> all,
    bool withCharges = false,
    String note = '',
    String? servedById,
    String? servedByName,
    DateTime? now,
    String? id,
  }) {
    if (sale.isReturn) return null;
    final left = leftPerLine(sale, all);
    final lines = <SaleItem>[];
    var linesTotal = 0.0;
    for (var i = 0; i < sale.items.length; i++) {
      var q = roundQty(quantities[i] ?? 0);
      if (q > left[i]) q = left[i];
      if (q <= 0) continue;
      final item = sale.items[i];
      final unit = item.quantity > 0 ? item.total / item.quantity : item.price;
      final total = _round(unit * q);
      linesTotal += total;
      lines.add(SaleItem(
        productId: item.productId,
        productName: item.productName,
        price: item.price,
        quantity: -q,
        total: -total,
        costPrice: item.costPrice,
        unit: item.unit,
        perUnit: item.perUnit,
      ));
    }
    if (lines.isEmpty) return null;

    final everythingBack = [
      for (var i = 0; i < sale.items.length; i++)
        roundQty(left[i] -
            ((quantities[i] ?? 0) > left[i] ? left[i] : (quantities[i] ?? 0))),
    ].every((n) => n <= 0);
    var refund = everythingBack
        ? sale.itemsPaid -
            of(sale, all).fold<double>(0, (sum, r) => sum - r.itemsPaid)
        : _round(linesTotal * _paidRatio(sale));
    if (refund < 0) refund = 0;
    // Points come back with the goods, by their share of the sale.
    final all100 = sale.items.fold<double>(0, (sum, i) => sum + i.total);
    final backBefore = of(sale, all).fold<double>(
        0, (sum, r) => r.items.fold(sum, (s, i) => s - i.total));
    double share(double v) => all100 > 0 ? (v / all100).clamp(0, 1) : 1;
    final points = returnedPoints(
      sale.points,
      share(backBefore),
      everythingBack ? 1 : share(backBefore + linesTotal),
    );
    final charges = [
      if (withCharges)
        for (final c in chargesLeft(sale, all)) SaleCharge(c.label, -c.amount),
    ];

    return SaleTransaction(
      id: id ?? const Uuid().v4(),
      dateTime: now ?? DateTime.now(),
      items: lines,
      totalAmount: -refund + SaleCharge.total(charges),
      charges: charges,
      // Keeps subtotal (items paid + discount) equal to the lines.
      discountAmount: -_round(linesTotal - refund),
      paymentMethod: refundMethod,
      customerId: sale.customerId,
      customerName: sale.customerName,
      servedById: servedById,
      servedByName: servedByName,
      returnOfId: sale.id,
      returnNote: note.trim().isEmpty ? null : note.trim(),
      points: points,
    );
  }
}
