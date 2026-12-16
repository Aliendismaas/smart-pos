import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

/// Why stock changed (other than a sale, which comes from the sales).
enum StockMoveKind {
  received('Received'),
  counted('Stock count'),
  damaged('Damaged'),
  expired('Expired'),
  lost('Lost or stolen'),
  ownUse('Own use');

  final String label;

  const StockMoveKind(this.label);

  /// Stock that left without being sold: a cost to the shop.
  bool get isWriteOff =>
      this == damaged || this == expired || this == lost || this == ownUse;

  static const writeOffs = [damaged, expired, lost, ownUse];

  static StockMoveKind parse(String? name) => StockMoveKind.values.firstWhere(
        (k) => k.name == name,
        orElse: () => StockMoveKind.counted,
      );
}

/// One change to a product's stock.
class StockMove extends Equatable {
  final String id;
  final String productId;

  /// Name at the time, so history still reads well after a rename/delete.
  final String productName;
  final StockMoveKind kind;

  /// Units added (positive) or removed (negative).
  final int quantity;

  /// Cost of one unit at the time; 0 when unknown.
  final double unitCost;
  final DateTime time;
  final String note;

  /// For received stock.
  final String? supplierId;
  final String? supplierName;

  const StockMove({
    required this.id,
    required this.productId,
    required this.productName,
    required this.kind,
    required this.quantity,
    required this.time,
    this.unitCost = 0,
    this.note = '',
    this.supplierId,
    this.supplierName,
  });

  factory StockMove.create({
    required String productId,
    required String productName,
    required StockMoveKind kind,
    required int quantity,
    double unitCost = 0,
    String note = '',
    String? supplierId,
    String? supplierName,
    DateTime? time,
  }) =>
      StockMove(
        id: const Uuid().v4(),
        productId: productId,
        productName: productName,
        kind: kind,
        quantity: quantity,
        unitCost: unitCost,
        note: note.trim(),
        supplierId: supplierId,
        supplierName: supplierName,
        time: time ?? DateTime.now(),
      );

  /// Cost of the units moved (always positive).
  double get value => quantity.abs() * unitCost;

  Map<String, dynamic> toMap() => {
        'id': id,
        'productId': productId,
        'productName': productName,
        'kind': kind.name,
        'quantity': quantity,
        'unitCost': unitCost,
        'time': time.microsecondsSinceEpoch,
        'note': note,
        'supplierId': supplierId,
        'supplierName': supplierName,
      };

  factory StockMove.fromMap(Map map) => StockMove(
        id: map['id'] as String,
        productId: map['productId'] as String? ?? '',
        productName: map['productName'] as String? ?? '',
        kind: StockMoveKind.parse(map['kind'] as String?),
        quantity: (map['quantity'] as num?)?.toInt() ?? 0,
        unitCost: (map['unitCost'] as num?)?.toDouble() ?? 0,
        time: DateTime.fromMicrosecondsSinceEpoch(
            (map['time'] as num?)?.toInt() ?? 0),
        note: map['note'] as String? ?? '',
        supplierId: map['supplierId'] as String?,
        supplierName: map['supplierName'] as String?,
      );

  @override
  List<Object?> get props => [
        id,
        productId,
        productName,
        kind,
        quantity,
        unitCost,
        time,
        note,
        supplierId,
        supplierName,
      ];
}

/// Who the shop buys stock from.
class Supplier extends Equatable {
  final String id;
  final String name;
  final String phone;

  const Supplier({required this.id, required this.name, this.phone = ''});

  factory Supplier.create(String name, {String phone = ''}) =>
      Supplier(id: const Uuid().v4(), name: name.trim(), phone: phone.trim());

  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'phone': phone};

  factory Supplier.fromMap(Map map) => Supplier(
        id: map['id'] as String,
        name: map['name'] as String? ?? '',
        phone: map['phone'] as String? ?? '',
      );

  @override
  List<Object?> get props => [id, name, phone];
}
