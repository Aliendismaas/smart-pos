import 'package:hive/hive.dart';
import '../../domain/entities/sale_item.dart';

part 'sale_item_model.g.dart';

@HiveType(typeId: 3)
class SaleItemModel extends SaleItem {
  @override
  @HiveField(0)
  final String productId;

  @override
  @HiveField(1)
  final String productName;

  @override
  @HiveField(2)
  final double price;

  @override
  @HiveField(3)
  final double quantity;

  @override
  @HiveField(4)
  final double total;

  @override
  @HiveField(5)
  final double costPrice;

  @override
  @HiveField(6)
  final String unit;

  @override
  @HiveField(7)
  final double perUnit;

  const SaleItemModel({
    required this.productId,
    required this.productName,
    required this.price,
    required this.quantity,
    required this.total,
    this.costPrice = 0,
    this.unit = '',
    this.perUnit = 1,
  }) : super(
          productId: productId,
          productName: productName,
          price: price,
          quantity: quantity,
          total: total,
          costPrice: costPrice,
          unit: unit,
          perUnit: perUnit,
        );

  factory SaleItemModel.fromEntity(SaleItem item) {
    return SaleItemModel(
      productId: item.productId,
      productName: item.productName,
      price: item.price,
      quantity: item.quantity,
      total: item.total,
      costPrice: item.costPrice,
      unit: item.unit,
      perUnit: item.perUnit,
    );
  }
}
