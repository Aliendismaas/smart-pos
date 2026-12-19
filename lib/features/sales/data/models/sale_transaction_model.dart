import 'package:hive/hive.dart';
import '../../domain/entities/sale_charge.dart';
import '../../domain/entities/sale_points.dart';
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

  @override
  @HiveField(10)
  final String? returnOfId;

  @override
  @HiveField(11)
  final String? returnNote;

  /// [charges] as plain maps, so no extra adapter is needed.
  @HiveField(12)
  final List<Map> chargeMaps;

  /// [points] as a plain map.
  @HiveField(13)
  final Map? pointsMap;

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
    this.returnOfId,
    this.returnNote,
    this.chargeMaps = const [],
    this.pointsMap,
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
          returnOfId: returnOfId,
          returnNote: returnNote,
          charges: SaleCharge.listFrom(chargeMaps),
          points: SalePoints.tryParse(pointsMap),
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
      returnOfId: transaction.returnOfId,
      returnNote: transaction.returnNote,
      chargeMaps: [for (final c in transaction.charges) c.toMap()],
      pointsMap: transaction.points?.toMap(),
    );
  }
}
