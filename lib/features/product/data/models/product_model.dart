import 'package:hive/hive.dart';
import '../../domain/entities/food_label.dart';
import '../../domain/entities/product.dart';

part 'product_model.g.dart'; // Hive adapter, kept by hand (see the .g file)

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
  final double stock;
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
  final double? reorderLevel;
  @override
  @HiveField(11)
  final double wholesalePrice;
  @override
  @HiveField(12)
  final double mrp;
  @override
  @HiveField(13)
  final String packName;
  @override
  @HiveField(14)
  final double packSize;
  @override
  @HiveField(15)
  final double packPrice;
  @override
  @HiveField(16)
  final String shelf;
  @override
  @HiveField(17)
  final String description;
  @override
  @HiveField(18)
  final String? photoId;
  @override
  @HiveField(19)
  final DateTime? addedAt;

  /// Stored as a map.
  @override
  @HiveField(20)
  final FoodLabel? foodLabel;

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
    double? wholesalePrice,
    double? mrp,
    String? packName,
    double? packSize,
    double? packPrice,
    String? shelf,
    String? description,
    this.photoId,
    this.addedAt,
    this.foodLabel,
  })  : trackStock = trackStock ?? stock > 0,
        unit = (unit == null || unit.isEmpty) ? Product.defaultUnit : unit,
        costPrice = costPrice ?? 0,
        category = category ?? '',
        wholesalePrice = wholesalePrice ?? 0,
        mrp = mrp ?? 0,
        packName = packName ?? '',
        packSize = packSize ?? 0,
        packPrice = packPrice ?? 0,
        shelf = shelf ?? '',
        description = description ?? '',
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
          wholesalePrice: wholesalePrice ?? 0,
          mrp: mrp ?? 0,
          packName: packName ?? '',
          packSize: packSize ?? 0,
          packPrice: packPrice ?? 0,
          shelf: shelf ?? '',
          description: description ?? '',
          photoId: photoId,
          addedAt: addedAt,
          foodLabel: foodLabel,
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
      wholesalePrice: product.wholesalePrice,
      mrp: product.mrp,
      packName: product.packName,
      packSize: product.packSize,
      packPrice: product.packPrice,
      shelf: product.shelf,
      description: product.description,
      photoId: product.photoId,
      addedAt: product.addedAt,
      foodLabel: product.foodLabel,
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
      wholesalePrice: wholesalePrice,
      mrp: mrp,
      packName: packName,
      packSize: packSize,
      packPrice: packPrice,
      shelf: shelf,
      description: description,
      photoId: photoId,
      addedAt: addedAt,
      foodLabel: foodLabel,
    );
  }
}
