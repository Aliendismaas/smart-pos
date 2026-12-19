import 'package:equatable/equatable.dart';

import '../../../../core/utils/qty.dart';

class SaleItem extends Equatable {
  final String productId;
  final String productName;

  /// Price of one [quantity] (one unit, or one pack).
  final double price;

  /// Can be a decimal (1.5 kg); negative on a return.
  final double quantity;
  final double total;

  /// Cost of one [quantity] when it was sold; 0 when unknown (older sales,
  /// or products without a cost price).
  final double costPrice;

  /// What one [quantity] is ("Kg", "Box"); empty on sales made before
  /// units were recorded.
  final String unit;

  /// Product units in one [quantity]: 24 when a box of 24 was sold, else 1.
  /// Stock moves by [quantity] × [perUnit].
  final double perUnit;

  const SaleItem({
    required this.productId,
    required this.productName,
    required this.price,
    required this.quantity,
    required this.total,
    this.costPrice = 0,
    this.unit = '',
    this.perUnit = 1,
  });

  /// Product units this line moved out of stock (negative on a return).
  double get stockUnits => roundQty(quantity * perUnit);

  /// "1.5 Kg", "2 Box", "3".
  String get quantityText => qtyWithUnit(quantity, unit);

  /// How many things the line counts as in "items sold": 3 sodas are 3,
  /// while 1.5 kg of sugar is 1. Negative on a return.
  int get count {
    final whole = quantity == quantity.roundToDouble();
    if (whole && !unitAllowsDecimals(unit)) return quantity.round();
    return quantity < 0 ? -1 : 1;
  }

  @override
  List<Object?> get props => [
        productId,
        productName,
        price,
        quantity,
        total,
        costPrice,
        unit,
        perUnit
      ];
}
