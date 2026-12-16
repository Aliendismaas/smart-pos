import 'package:equatable/equatable.dart';

class SaleItem extends Equatable {
  final String productId;
  final String productName;
  final double price;
  final int quantity;
  final double total;

  /// Cost of one unit when it was sold; 0 when unknown (older sales, or
  /// products without a cost price).
  final double costPrice;

  const SaleItem({
    required this.productId,
    required this.productName,
    required this.price,
    required this.quantity,
    required this.total,
    this.costPrice = 0,
  });

  @override
  List<Object?> get props =>
      [productId, productName, price, quantity, total, costPrice];
}
