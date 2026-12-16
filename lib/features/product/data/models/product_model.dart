import 'package:hive/hive.dart';
import '../../domain/entities/product.dart';

part 'product_model.g.dart'; // Hive generator

@HiveType(typeId: 0)
class ProductModel extends Product {
  @override
  @HiveField(0)
  final String id;
  @override
  @HiveField(1)
  final String name;
  @override
  @HiveField(2)
  final String barcode;
  @override
  @HiveField(3)
  final double price;
  @override
  @HiveField(4)
  final int stock;
  @override
  @HiveField(5)
  final bool trackStock;
  @override
  @HiveField(6)
  final String unit;
  @override
  @HiveField(7)
  final double costPrice;
  @override
  @HiveField(8)
  final String category;
  @override
  @HiveField(9)
  final String? imagePath;

  @override
  @HiveField(10)
  final int? reorderLevel;

  /// Fields added later are null for records saved by older versions:
  /// [trackStock] then keeps the old rule (tracked when stock > 0) and the
  /// others take their defaults.
  ProductModel({
    required this.id,
    required this.name,
    required this.barcode,
    required this.price,
    required this.stock,
    bool? trackStock,
    String? unit,
    double? costPrice,
    String? category,
    this.imagePath,
    this.reorderLevel,
  })  : trackStock = trackStock ?? stock > 0,
        unit = (unit == null || unit.isEmpty) ? Product.defaultUnit : unit,
        costPrice = costPrice ?? 0,
        category = category ?? '',
        super(
          id: id,
          name: name,
          barcode: barcode,
          price: price,
          stock: stock,
          trackStock: trackStock ?? stock > 0,
          unit: (unit == null || unit.isEmpty) ? Product.defaultUnit : unit,
          costPrice: costPrice ?? 0,
          category: category ?? '',
          imagePath: imagePath,
          reorderLevel: reorderLevel,
        );

  factory ProductModel.fromEntity(Product product) {
    return ProductModel(
      id: product.id,
      name: product.name,
      barcode: product.barcode,
      price: product.price,
      stock: product.stock,
      trackStock: product.trackStock,
      unit: product.unit,
      costPrice: product.costPrice,
      category: product.category,
      imagePath: product.imagePath,
      reorderLevel: product.reorderLevel,
    );
  }

  Product toEntity() {
    return Product(
      id: id,
      name: name,
      barcode: barcode,
      price: price,
      stock: stock,
      trackStock: trackStock,
      unit: unit,
      costPrice: costPrice,
      category: category,
      imagePath: imagePath,
      reorderLevel: reorderLevel,
    );
  }
}
