import 'package:equatable/equatable.dart';

class Expense extends Equatable {
  final String id;
  final String title;
  final String description;
  final double amount;
  final DateTime dateTime;
  final String category;
  final String type; // 'unplanned' | 'recurring'
  final String frequency; // 'none' | 'monthly' | 'yearly' | 'custom'
  final int? customPeriodDays;

  /// How it was paid: 'Cash', 'Mobile Money', 'Card' or 'Bank transfer'.
  final String paidBy;

  /// Paid with cash from the till, so End of Day expects less in it.
  final bool fromDrawer;

  /// Photo of the supplier's bill or receipt, a local file.
  final String? photoPath;

  /// Set on salary payments: who was paid ([Worker.id]), for which month
  /// ("2026-12"), and whether it was an advance.
  final String? workerId;
  final String? payMonth;
  final bool isAdvance;

  /// The money account it was paid from, when not the main one for
  /// [paidBy].
  final String? accountId;

  const Expense({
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
  });

  bool get isSalary => workerId != null;

  bool get isRecurring => type == 'recurring';

  @override
  List<Object?> get props => [
        id,
        title,
        description,
        amount,
        dateTime,
        category,
        type,
        frequency,
        customPeriodDays,
        paidBy,
        fromDrawer,
        photoPath,
        workerId,
        payMonth,
        isAdvance,
        accountId,
      ];
}
