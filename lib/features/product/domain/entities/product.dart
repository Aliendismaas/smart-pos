import 'package:equatable/equatable.dart';

import '../../../../core/utils/qty.dart';
import 'food_label.dart';

class Product extends Equatable {
  /// Products at or below this stock level count as "low stock".
  static const int lowStockThreshold = 5;

  /// The unit used when none was chosen (and for products saved before
  /// units existed).
  static const String defaultUnit = 'Piece';

  final String id;
  final String name;
  final String barcode;
  final double price;

  /// In [unit]s; can be a decimal (12.5 kg).
  final double stock;

  /// Whether stock is counted for this product. When false, [stock] is
  /// ignored and the item can always be sold. Defaults to tracking when a
  /// stock level above zero is given (the app's original behaviour).
  final bool trackStock;

  /// What one quantity of this product is ("Piece", "Kg", "Bottle"...).
  /// [price] is per unit.
  final String unit;

  /// What the shop paid for one unit; 0 when unknown.
  final double costPrice;

  /// Empty when the product has no category.
  final String category;

  /// Local file path of the product photo, if one was taken.
  final String? imagePath;

  /// Stock level at which to restock; null uses [lowStockThreshold].
  final double? reorderLevel;

  /// Price per unit for wholesale buyers; 0 when there is none.
  final double wholesalePrice;

  /// Printed / recommended price (MRP) per unit; 0 when not set.
  final double mrp;

  /// What a pack is called ("Box", "Carton", "Dozen"); empty for no pack.
  final String packName;

  /// How many [unit]s are in one pack; 0 for no pack.
  final double packSize;

  /// Retail price of a whole pack; 0 means [packSize] × [price].
  final double packPrice;

  /// Where it sits in the shop ("Shelf B2").
  final String shelf;

  final String description;

  /// The photo's name on the server ("<sha256>.jpg"), so other phones can
  /// fetch it. Null when there is no photo or it hasn't been named yet.
  final String? photoId;

  /// When it was added; null for products from before this was kept.
  final DateTime? addedAt;

  /// Details for the label of a packed food, if any were filled in.
  final FoodLabel? foodLabel;

  const Product({
    required this.id,
    required this.name,
    required this.barcode,
    required this.price,
    this.stock = 0,
    bool? trackStock,
    this.unit = defaultUnit,
    this.costPrice = 0,
    this.category = '',
    this.imagePath,
    this.reorderLevel,
    this.wholesalePrice = 0,
    this.mrp = 0,
    this.packName = '',
    this.packSize = 0,
    this.packPrice = 0,
    this.shelf = '',
    this.description = '',
    this.photoId,
    this.addedAt,
    this.foodLabel,
  }) : trackStock = trackStock ?? stock > 0;

  /// The stock level that counts as low for this product.
  double get alertLevel => reorderLevel ?? lowStockThreshold.toDouble();

  bool get isOutOfStock => trackStock && stock <= 0;
  bool get isLowStock => trackStock && stock > 0 && stock <= alertLevel;

  /// Profit on one unit, or null when the cost price isn't known.
  double? get unitProfit => costPrice > 0 ? price - costPrice : null;

  /// Whether quantities can be parts of a unit (1.5 kg).
  bool get allowsDecimals => unitAllowsDecimals(unit);

  bool get hasWholesale => wholesalePrice > 0;

  /// Sold by the pack as well as by the [unit].
  bool get hasPack => packName.isNotEmpty && packSize > 1;

  /// Price of one [unit], at wholesale when asked and there is one.
  double unitPrice({bool wholesale = false}) =>
      wholesale && hasWholesale ? wholesalePrice : price;

  /// Price of one whole pack. A set [packPrice] is the retail pack price;
  /// wholesale packs are [packSize] × the wholesale price.
  double packPriceFor({bool wholesale = false}) {
    if (wholesale && hasWholesale) return roundMoney(packSize * wholesalePrice);
    return packPrice > 0 ? packPrice : roundMoney(packSize * price);
  }

  Product copyWith({
    String? name,
    String? barcode,
    double? price,
    double? stock,
    bool? trackStock,
    String? unit,
    double? costPrice,
    String? category,
    String? imagePath,
    bool clearImage = false,
    double? reorderLevel,
    bool clearReorderLevel = false,
    double? wholesalePrice,
    double? mrp,
    String? packName,
    double? packSize,
    double? packPrice,
    String? shelf,
    String? description,
    String? photoId,
    DateTime? addedAt,
    FoodLabel? foodLabel,
  }) {
    return Product(
      id: id,
      name: name ?? this.name,
      barcode: barcode ?? this.barcode,
      price: price ?? this.price,
      stock: stock ?? this.stock,
      trackStock: trackStock ?? this.trackStock,
      unit: unit ?? this.unit,
      costPrice: costPrice ?? this.costPrice,
      category: category ?? this.category,
      imagePath: clearImage ? null : (imagePath ?? this.imagePath),
      // A new or removed photo gets its name again when saved.
      photoId: clearImage || imagePath != null
          ? photoId
          : (photoId ?? this.photoId),
      reorderLevel:
          clearReorderLevel ? null : (reorderLevel ?? this.reorderLevel),
      wholesalePrice: wholesalePrice ?? this.wholesalePrice,
      mrp: mrp ?? this.mrp,
      packName: packName ?? this.packName,
      packSize: packSize ?? this.packSize,
      packPrice: packPrice ?? this.packPrice,
      shelf: shelf ?? this.shelf,
      description: description ?? this.description,
      addedAt: addedAt ?? this.addedAt,
      // An empty one takes the details away.
      foodLabel: foodLabel == null
          ? this.foodLabel
          : (foodLabel.isEmpty ? null : foodLabel),
    );
  }

  @override
  List<Object?> get props => [
        id,
        name,
        barcode,
        price,
        stock,
        trackStock,
        unit,
        costPrice,
        category,
        imagePath,
        reorderLevel,
        wholesalePrice,
        mrp,
        packName,
        packSize,
        packPrice,
        shelf,
        description,
        photoId,
        addedAt,
        foodLabel,
      ];
}

/// Shillings to two decimal places (prices per kg × 0.375 kg).
double roundMoney(num value) => (value * 100).round() / 100;
