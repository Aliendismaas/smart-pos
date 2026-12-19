import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/utils/qty.dart';
import '../../product/domain/entities/product.dart';
import 'stock_move.dart';

/// One product on an order; a product is on an order once.
class OrderLine extends Equatable {
  final String productId;

  /// Name and unit when it was ordered.
  final String productName;
  final String unit;
  final double quantity;

  /// Expected cost of one unit; 0 when unknown.
  final double unitCost;

  const OrderLine({
    required this.productId,
    required this.productName,
    this.unit = '',
    required this.quantity,
    this.unitCost = 0,
  });

  double get total => quantity * unitCost;

  Map<String, dynamic> toMap() => {
        'productId': productId,
        'productName': productName,
        'unit': unit,
        'quantity': quantity,
        'unitCost': unitCost,
      };

  factory OrderLine.fromMap(Map map) => OrderLine(
        productId: '${map['productId'] ?? ''}',
        productName: '${map['productName'] ?? ''}',
        unit: '${map['unit'] ?? ''}',
        quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
        unitCost: (map['unitCost'] as num?)?.toDouble() ?? 0,
      );

  @override
  List<Object?> get props => [productId, productName, unit, quantity, unitCost];
}

enum OrderStatus {
  waiting('Waiting'),
  late('Late'),
  partly('Partly received'),
  received('Received'),

  /// The rest isn't coming.
  closed('Closed'),
  cancelled('Cancelled');

  final String _label;

  const OrderStatus(this._label);

  String get label => tr(_label);

  /// Something is still expected.
  bool get isOpen => this == waiting || this == late || this == partly;
}

/// Stock asked for from a supplier. What has arrived isn't stored here: it
/// is the deliveries recorded with this order's id ([OrderProgress]).
class PurchaseOrder extends Equatable {
  final String id;

  /// "PO-0001".
  final String number;
  final DateTime date;

  /// The day it should arrive, if agreed.
  final DateTime? expected;
  final String? supplierId;
  final String supplierName;
  final List<OrderLine> lines;
  final String note;

  /// 'open', 'closed' or 'cancelled'.
  final String state;

  /// Who made it, when PIN login is on.
  final String byName;

  const PurchaseOrder({
    required this.id,
    required this.number,
    required this.date,
    this.expected,
    this.supplierId,
    this.supplierName = '',
    required this.lines,
    this.note = '',
    this.state = 'open',
    this.byName = '',
  });

  factory PurchaseOrder.create({
    required String number,
    required List<OrderLine> lines,
    Supplier? supplier,
    DateTime? expected,
    String note = '',
    String byName = '',
    DateTime? now,
  }) =>
      PurchaseOrder(
        id: const Uuid().v4(),
        number: number,
        date: now ?? DateTime.now(),
        expected: expected,
        supplierId: supplier?.id,
        supplierName: supplier?.name ?? '',
        lines: lines,
        note: note.trim(),
        byName: byName,
      );

  double get total => lines.fold(0, (sum, l) => sum + l.total);

  /// The next free number, after the highest so far.
  static String nextNumber(Iterable<PurchaseOrder> existing) {
    var highest = 0;
    for (final o in existing) {
      highest = max(highest,
          int.tryParse(o.number.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0);
    }
    return 'PO-${'${highest + 1}'.padLeft(4, '0')}';
  }

  PurchaseOrder copyWith({
    Supplier? supplier,
    bool clearSupplier = false,
    DateTime? expected,
    bool clearExpected = false,
    List<OrderLine>? lines,
    String? note,
    String? state,
  }) =>
      PurchaseOrder(
        id: id,
        number: number,
        date: date,
        expected: clearExpected ? null : (expected ?? this.expected),
        supplierId: clearSupplier ? null : (supplier?.id ?? supplierId),
        supplierName: clearSupplier ? '' : (supplier?.name ?? supplierName),
        lines: lines ?? this.lines,
        note: note?.trim() ?? this.note,
        state: state ?? this.state,
        byName: byName,
      );

  static String _day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  Map<String, dynamic> toMap() => {
        'id': id,
        'number': number,
        'date': date.microsecondsSinceEpoch,
        if (expected != null) 'expected': _day(expected!),
        'supplierId': supplierId,
        'supplierName': supplierName,
        'lines': [for (final l in lines) l.toMap()],
        'note': note,
        'state': state,
        'byName': byName,
      };

  factory PurchaseOrder.fromMap(Map map) => PurchaseOrder(
        id: '${map['id']}',
        number: '${map['number'] ?? ''}',
        date: DateTime.fromMicrosecondsSinceEpoch(
            (map['date'] as num?)?.toInt() ?? 0),
        expected: DateTime.tryParse('${map['expected'] ?? ''}'),
        supplierId: map['supplierId'] as String?,
        supplierName: '${map['supplierName'] ?? ''}',
        lines: [
          for (final l in (map['lines'] as List? ?? const []))
            if (l is Map) OrderLine.fromMap(l),
        ],
        note: '${map['note'] ?? ''}',
        state: '${map['state'] ?? 'open'}',
        byName: '${map['byName'] ?? ''}',
      );

  /// The order as a message to the supplier. Costs are left out: they are
  /// what the shop expects, and the supplier sets the price.
  String message({required String shopName, String shopPhone = ''}) {
    final day = DateFormat('d MMM yyyy');
    return [
      '*${tr('Order {number}', {'number': number})}*',
      [shopName, if (shopPhone.isNotEmpty) shopPhone].join(' · '),
      day.format(date),
      '',
      for (final (i, l) in lines.indexed)
        '${i + 1}. ${l.productName}: *${qtyWithUnit(l.quantity, l.unit)}*',
      if (expected != null) ...[
        '',
        tr('Please deliver by {date}.', {'date': day.format(expected!)}),
      ],
      if (note.isNotEmpty) ...['', note],
    ].join('\n');
  }

  @override
  List<Object?> get props => [
        id,
        number,
        date,
        expected,
        supplierId,
        supplierName,
        lines,
        note,
        state,
        byName,
      ];
}

/// How much of an order has arrived, from the deliveries made on it.
class OrderProgress {
  final PurchaseOrder order;

  /// product id → units received on this order.
  final Map<String, double> received;

  /// What those deliveries cost.
  final double receivedCost;

  const OrderProgress._(this.order, this.received, this.receivedCost);

  factory OrderProgress.of(PurchaseOrder order, Iterable<StockMove> moves) {
    final received = <String, double>{};
    var cost = 0.0;
    for (final m in moves) {
      if (m.orderId != order.id || m.kind != StockMoveKind.received) continue;
      received[m.productId] =
          roundQty((received[m.productId] ?? 0) + m.quantity);
      cost += m.value;
    }
    return OrderProgress._(order, received, cost);
  }

  double receivedOf(OrderLine line) => received[line.productId] ?? 0;

  double remaining(OrderLine line) =>
      max(0.0, roundQty(line.quantity - receivedOf(line)));

  bool get anyReceived => received.values.any((q) => q > 0);

  bool get allReceived => order.lines.every((l) => remaining(l) <= 0);

  OrderStatus status({DateTime? now}) {
    if (order.state == 'cancelled') return OrderStatus.cancelled;
    if (allReceived && order.lines.isNotEmpty) return OrderStatus.received;
    if (order.state == 'closed') return OrderStatus.closed;
    if (anyReceived) return OrderStatus.partly;
    final today = now ?? DateTime.now();
    final due = order.expected;
    return due != null &&
            due.isBefore(DateTime(today.year, today.month, today.day))
        ? OrderStatus.late
        : OrderStatus.waiting;
  }
}

/// How many units to order: enough for another 30 days at the speed
/// [product] sells, and at least back above its alert level.
double suggestedOrder(Product product, double soldIn30Days) {
  final stock = product.trackStock ? product.stock : 0.0;
  final target = max(soldIn30Days, product.alertLevel * 2);
  return max(1.0, (target - stock).ceilToDouble());
}
