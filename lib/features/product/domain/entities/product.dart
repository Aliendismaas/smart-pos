import 'package:equatable/equatable.dart';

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
  final int stock;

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
  final int? reorderLevel;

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
  }) : trackStock = trackStock ?? stock > 0;

  /// The stock level that counts as low for this product.
  int get alertLevel => reorderLevel ?? lowStockThreshold;

  bool get isOutOfStock => trackStock && stock <= 0;
  bool get isLowStock => trackStock && stock > 0 && stock <= alertLevel;

  /// Profit on one unit, or null when the cost price isn't known.
  double? get unitProfit => costPrice > 0 ? price - costPrice : null;

  Product copyWith({
    String? name,
    String? barcode,
    double? price,
    int? stock,
    bool? trackStock,
    String? unit,
    double? costPrice,
    String? category,
    String? imagePath,
    bool clearImage = false,
    int? reorderLevel,
    bool clearReorderLevel = false,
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
      reorderLevel:
          clearReorderLevel ? null : (reorderLevel ?? this.reorderLevel),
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
      ];
}
