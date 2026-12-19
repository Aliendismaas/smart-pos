import 'package:equatable/equatable.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';

import '../../../../core/utils/qty.dart';

/// One line in the cart. A product can be sold by its unit or, when it has
/// one, by the pack; the two are separate lines.
class CartItem extends Equatable {
  final Product product;

  /// How many [unitName]s: units, or packs when [asPack].
  final double quantity;

  /// Sold by the pack ([Product.packName]) instead of by the unit.
  final bool asPack;

  /// Priced at the product's wholesale price (when it has one).
  final bool wholesale;

  /// Set when the cashier sold "TZS 2,000 of sugar": the line costs exactly
  /// this, and [quantity] (rounded to 3 places) is what leaves stock.
  final double? soldAmount;

  const CartItem({
    required this.product,
    this.quantity = 1,
    this.asPack = false,
    this.wholesale = false,
    this.soldAmount,
  });

  /// Identifies the line: the product, plus whether it's the pack line.
  String get key => keyFor(product.id, asPack: asPack);

  static String keyFor(String productId, {bool asPack = false}) =>
      asPack ? '$productId#pack' : productId;

  /// What one [quantity] is called ("Kg", "Box").
  String get unitName => asPack ? product.packName : product.unit;

  /// Product units in one [quantity] (24 for a box of 24, else 1).
  double get perUnit => asPack ? product.packSize : 1;

  /// Product units this line takes out of stock.
  double get stockUse => roundQty(quantity * perUnit);

  /// Whole packs only; a unit line can be a part when the unit allows it.
  bool get allowsDecimals => !asPack && product.allowsDecimals;

  /// Price of one [quantity].
  double get unitPrice => asPack
      ? product.packPriceFor(wholesale: wholesale)
      : product.unitPrice(wholesale: wholesale);

  /// Cost of one [quantity]; 0 when the cost price is unknown.
  double get unitCost => roundMoney(product.costPrice * perUnit);

  double get total => soldAmount ?? roundMoney(unitPrice * quantity);

  CartItem copyWith({
    Product? product,
    double? quantity,
    bool? asPack,
    bool? wholesale,
    double? soldAmount,
    bool clearAmount = false,
  }) {
    return CartItem(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      asPack: asPack ?? this.asPack,
      wholesale: wholesale ?? this.wholesale,
      soldAmount: clearAmount ? null : soldAmount ?? this.soldAmount,
    );
  }

  @override
  List<Object?> get props => [product, quantity, asPack, wholesale, soldAmount];
}
