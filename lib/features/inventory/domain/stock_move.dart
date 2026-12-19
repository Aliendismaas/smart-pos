import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';
import '../../../core/l10n/l10n.dart';

/// Why stock changed (other than a sale, which comes from the sales).
enum StockMoveKind {
  received('Received'),
  counted('Stock count'),
  damaged('Damaged'),
  expired('Expired'),
  lost('Lost or stolen'),
  ownUse('Own use'),

  /// An expiry date put on stock that was already there; changes no stock.
  dated('Expiry date added'),

  /// From one place to another; changes no total.
  moved('Moved');

  final String _label;

  const StockMoveKind(this._label);

  String get label => tr(_label);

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

  /// Units added (positive) or removed (negative); can be a decimal.
  final double quantity;

  /// Cost of one unit at the time; 0 when unknown.
  final double unitCost;
  final DateTime time;
  final String note;

  /// For received stock.
  final String? supplierId;
  final String? supplierName;

  /// The date printed on received stock, or on the batch a write-off came
  /// from; null when there is none.
  final DateTime? expiry;
  final String batchNo;

  /// For [StockMoveKind.dated]: how many units got the date.
  final double datedQuantity;

  /// Where it happened (null: the shop). For [StockMoveKind.moved], where
  /// the units came from. Names are kept as they were at the time.
  final String? placeId;
  final String? placeName;

  /// For [StockMoveKind.moved]: where the units went (null: the shop), and
  /// how many ([quantity] is 0).
  final String? toPlaceId;
  final String? toPlaceName;
  final double movedQuantity;

  /// The purchase order this delivery was for.
  final String? orderId;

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
    this.expiry,
    this.batchNo = '',
    this.datedQuantity = 0,
    this.placeId,
    this.placeName,
    this.toPlaceId,
    this.toPlaceName,
    this.movedQuantity = 0,
    this.orderId,
  });

  factory StockMove.create({
    required String productId,
    required String productName,
    required StockMoveKind kind,
    required double quantity,
    double unitCost = 0,
    String note = '',
    String? supplierId,
    String? supplierName,
    DateTime? expiry,
    String batchNo = '',
    double datedQuantity = 0,
    String? placeId,
    String? placeName,
    String? toPlaceId,
    String? toPlaceName,
    double movedQuantity = 0,
    String? orderId,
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
        expiry: expiry,
        batchNo: expiry == null ? '' : batchNo.trim(),
        datedQuantity: datedQuantity,
        placeId: placeId,
        placeName: placeName,
        toPlaceId: toPlaceId,
        toPlaceName: toPlaceName,
        movedQuantity: movedQuantity,
        orderId: orderId,
        time: time ?? DateTime.now(),
      );

  /// The same move on another expiry date.
  StockMove withBatch(DateTime? expiry, String batchNo) => StockMove(
        id: id,
        productId: productId,
        productName: productName,
        kind: kind,
        quantity: quantity,
        unitCost: unitCost,
        time: time,
        note: note,
        supplierId: supplierId,
        supplierName: supplierName,
        expiry: expiry,
        batchNo: expiry == null ? '' : batchNo.trim(),
        datedQuantity: datedQuantity,
        placeId: placeId,
        placeName: placeName,
        toPlaceId: toPlaceId,
        toPlaceName: toPlaceName,
        movedQuantity: movedQuantity,
        orderId: orderId,
      );

  /// "2027-12-31|L204": stock with the same date and number is one batch.
  static String? batchKey(DateTime? expiry, String batchNo) => expiry == null
      ? null
      : '${_day(expiry)}|${batchNo.trim().toLowerCase()}';

  String? get batch => batchKey(expiry, batchNo);

  /// Whether this put units with an expiry date on the shelf.
  bool get addsDatedStock =>
      expiry != null && (quantity > 0 || datedQuantity > 0);

  static String _day(DateTime d) => '${d.year}-'
      '${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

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
        // A plain date: it's the same day on every phone.
        if (expiry != null) 'expiry': _day(expiry!),
        if (batchNo.isNotEmpty) 'batchNo': batchNo,
        if (datedQuantity != 0) 'datedQuantity': datedQuantity,
        if (placeId != null) 'placeId': placeId,
        if (placeName != null) 'placeName': placeName,
        if (toPlaceId != null) 'toPlaceId': toPlaceId,
        if (toPlaceName != null) 'toPlaceName': toPlaceName,
        if (movedQuantity != 0) 'movedQuantity': movedQuantity,
        if (orderId != null) 'orderId': orderId,
      };

  factory StockMove.fromMap(Map map) => StockMove(
        id: map['id'] as String,
        productId: map['productId'] as String? ?? '',
        productName: map['productName'] as String? ?? '',
        kind: StockMoveKind.parse(map['kind'] as String?),
        quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
        unitCost: (map['unitCost'] as num?)?.toDouble() ?? 0,
        time: DateTime.fromMicrosecondsSinceEpoch(
            (map['time'] as num?)?.toInt() ?? 0),
        note: map['note'] as String? ?? '',
        supplierId: map['supplierId'] as String?,
        supplierName: map['supplierName'] as String?,
        expiry: DateTime.tryParse('${map['expiry'] ?? ''}'),
        batchNo: '${map['batchNo'] ?? ''}',
        datedQuantity: (map['datedQuantity'] as num?)?.toDouble() ?? 0,
        placeId: map['placeId'] as String?,
        placeName: map['placeName'] as String?,
        toPlaceId: map['toPlaceId'] as String?,
        toPlaceName: map['toPlaceName'] as String?,
        movedQuantity: (map['movedQuantity'] as num?)?.toDouble() ?? 0,
        orderId: map['orderId'] as String?,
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
        expiry,
        batchNo,
        datedQuantity,
        placeId,
        placeName,
        toPlaceId,
        toPlaceName,
        movedQuantity,
        orderId,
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
