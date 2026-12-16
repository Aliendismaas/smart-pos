import 'package:hive/hive.dart';
import '../../domain/entities/sale_transaction.dart';
import 'sale_item_model.dart';

part 'sale_transaction_model.g.dart';

@HiveType(typeId: 2)
class SaleTransactionModel extends SaleTransaction {
  @override
  @HiveField(0)
  final String id;

  @override
  @HiveField(1)
  final DateTime dateTime;

  @HiveField(2)
  final List<SaleItemModel> itemModels;

  @override
  @HiveField(3)
  final double totalAmount;

  @override
  @HiveField(4)
  final String paymentMethod;

  @override
  @HiveField(5, defaultValue: 0.0)
  final double discountAmount;

  @override
  @HiveField(6)
  final String? customerId;

  @override
  @HiveField(7)
  final String? customerName;

  @override
  @HiveField(8)
  final String? servedById;

  @override
  @HiveField(9)
  final String? servedByName;

  SaleTransactionModel({
    required this.id,
    required this.dateTime,
    required this.itemModels,
    required this.totalAmount,
    this.paymentMethod = 'Cash',
    this.discountAmount = 0.0,
    this.customerId,
    this.customerName,
    this.servedById,
    this.servedByName,
  }) : super(
          id: id,
          dateTime: dateTime,
          items: itemModels,
          totalAmount: totalAmount,
          paymentMethod: paymentMethod,
          discountAmount: discountAmount,
          customerId: customerId,
          customerName: customerName,
          servedById: servedById,
          servedByName: servedByName,
        );

  factory SaleTransactionModel.fromEntity(SaleTransaction transaction) {
    return SaleTransactionModel(
      id: transaction.id,
      dateTime: transaction.dateTime,
      itemModels: transaction.items
          .map((item) => SaleItemModel.fromEntity(item))
          .toList(),
      totalAmount: transaction.totalAmount,
      paymentMethod: transaction.paymentMethod,
      discountAmount: transaction.discountAmount,
      customerId: transaction.customerId,
      customerName: transaction.customerName,
      servedById: transaction.servedById,
      servedByName: transaction.servedByName,
    );
  }
}
