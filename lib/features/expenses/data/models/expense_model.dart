import 'package:hive/hive.dart';
import '../../domain/entities/expense.dart';

part 'expense_model.g.dart';

@HiveType(typeId: 4)
class ExpenseModel extends Expense {
  @override
  @HiveField(0)
  final String id;

  @override
  @HiveField(1)
  final String title;

  @override
  @HiveField(2)
  final String description;

  @override
  @HiveField(3)
  final double amount;

  @override
  @HiveField(4)
  final DateTime dateTime;

  @override
  @HiveField(5)
  final String category;

  @override
  @HiveField(6)
  final String type;

  @override
  @HiveField(7)
  final String frequency;

  @override
  @HiveField(8)
  final int? customPeriodDays;

  @override
  @HiveField(9, defaultValue: 'Cash')
  final String paidBy;

  @override
  @HiveField(10, defaultValue: false)
  final bool fromDrawer;

  @override
  @HiveField(11)
  final String? photoPath;

  @override
  @HiveField(12)
  final String? workerId;

  @override
  @HiveField(13)
  final String? payMonth;

  @override
  @HiveField(14, defaultValue: false)
  final bool isAdvance;

  @override
  @HiveField(15)
  final String? accountId;

  const ExpenseModel({
    required this.id,
    required this.title,
    required this.description,
    required this.amount,
    required this.dateTime,
    required this.category,
    required this.type,
    required this.frequency,
    this.customPeriodDays,
    this.paidBy = 'Cash',
    this.fromDrawer = false,
    this.photoPath,
    this.workerId,
    this.payMonth,
    this.isAdvance = false,
    this.accountId,
  }) : super(
          id: id,
          title: title,
          description: description,
          amount: amount,
          dateTime: dateTime,
          category: category,
          type: type,
          frequency: frequency,
          customPeriodDays: customPeriodDays,
          paidBy: paidBy,
          fromDrawer: fromDrawer,
          photoPath: photoPath,
          workerId: workerId,
          payMonth: payMonth,
          isAdvance: isAdvance,
          accountId: accountId,
        );

  factory ExpenseModel.fromEntity(Expense entity, {String? photoPath}) {
    return ExpenseModel(
      id: entity.id,
      title: entity.title,
      description: entity.description,
      amount: entity.amount,
      dateTime: entity.dateTime,
      category: entity.category,
      type: entity.type,
      frequency: entity.frequency,
      customPeriodDays: entity.customPeriodDays,
      paidBy: entity.paidBy,
      fromDrawer: entity.fromDrawer,
      photoPath: photoPath ?? entity.photoPath,
      workerId: entity.workerId,
      payMonth: entity.payMonth,
      isAdvance: entity.isAdvance,
      accountId: entity.accountId,
    );
  }
}
