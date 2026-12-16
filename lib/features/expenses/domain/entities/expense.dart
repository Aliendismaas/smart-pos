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
  });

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
      ];
}
