import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

import '../../sales/domain/entities/sale_transaction.dart';

/// Someone the shop sells to, mainly so sales on credit ("Pay later") can
/// be tracked.
class Customer extends Equatable {
  final String id;
  final String name;
  final String phone;
  final DateTime createdAt;

  const Customer({
    required this.id,
    required this.name,
    this.phone = '',
    required this.createdAt,
  });

  factory Customer.create({
    required String name,
    String phone = '',
    DateTime? now,
  }) =>
      Customer(
        id: const Uuid().v4(),
        name: name.trim(),
        phone: phone.trim(),
        createdAt: now ?? DateTime.now(),
      );

  Customer copyWith({String? name, String? phone}) => Customer(
        id: id,
        name: name?.trim() ?? this.name,
        phone: phone?.trim() ?? this.phone,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'createdAt': createdAt.microsecondsSinceEpoch,
      };

  factory Customer.fromMap(Map map) => Customer(
        id: map['id'] as String,
        name: map['name'] as String? ?? '',
        phone: map['phone'] as String? ?? '',
        createdAt: DateTime.fromMicrosecondsSinceEpoch(
            (map['createdAt'] as num?)?.toInt() ?? 0),
      );

  @override
  List<Object?> get props => [id, name, phone, createdAt];
}

/// Money a customer paid towards what they owe.
class DebtPayment extends Equatable {
  final String id;
  final String customerId;
  final double amount;

  /// 'Cash', 'Mobile Money', 'Card' or 'Bank transfer', as on sales.
  final String method;
  final DateTime time;
  final String note;

  const DebtPayment({
    required this.id,
    required this.customerId,
    required this.amount,
    required this.method,
    required this.time,
    this.note = '',
  });

  factory DebtPayment.create({
    required String customerId,
    required double amount,
    required String method,
    String note = '',
    DateTime? time,
  }) =>
      DebtPayment(
        id: const Uuid().v4(),
        customerId: customerId,
        amount: amount,
        method: method,
        time: time ?? DateTime.now(),
        note: note.trim(),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'customerId': customerId,
        'amount': amount,
        'method': method,
        'time': time.microsecondsSinceEpoch,
        'note': note,
      };

  factory DebtPayment.fromMap(Map map) => DebtPayment(
        id: map['id'] as String,
        customerId: map['customerId'] as String? ?? '',
        amount: (map['amount'] as num?)?.toDouble() ?? 0,
        method: map['method'] as String? ?? 'Cash',
        time: DateTime.fromMicrosecondsSinceEpoch(
            (map['time'] as num?)?.toInt() ?? 0),
        note: map['note'] as String? ?? '',
      );

  @override
  List<Object?> get props => [id, customerId, amount, method, time, note];
}

/// One customer's sales and payments, and what they still owe.
class CustomerAccount {
  final Customer customer;

  /// All sales to this customer, newest first.
  final List<SaleTransaction> sales;

  /// Payments towards credit, newest first.
  final List<DebtPayment> payments;

  const CustomerAccount({
    required this.customer,
    required this.sales,
    required this.payments,
  });

  double get onCredit =>
      sales.where((s) => s.isPayLater).fold(0, (sum, s) => sum + s.totalAmount);

  double get paid => payments.fold(0, (sum, p) => sum + p.amount);

  /// What the customer still owes (never below zero on screen; a negative
  /// value means they paid in advance).
  double get balance => onCredit - paid;

  double get totalSpent => sales.fold(0, (sum, s) => sum + s.totalAmount);

  DateTime? get lastActivity {
    final times = [
      if (sales.isNotEmpty) sales.first.dateTime,
      if (payments.isNotEmpty) payments.first.time,
    ]..sort();
    return times.isEmpty ? null : times.last;
  }

  /// Every account, matching sales and payments by customer id.
  static Map<String, CustomerAccount> build(
    List<Customer> customers,
    List<DebtPayment> payments,
    List<SaleTransaction> sales,
  ) {
    final salesBy = <String, List<SaleTransaction>>{};
    for (final s in sales) {
      final id = s.customerId;
      if (id != null) (salesBy[id] ??= []).add(s);
    }
    final paymentsBy = <String, List<DebtPayment>>{};
    for (final p in payments) {
      (paymentsBy[p.customerId] ??= []).add(p);
    }
    return {
      for (final c in customers)
        c.id: CustomerAccount(
          customer: c,
          sales: [...?salesBy[c.id]]
            ..sort((a, b) => b.dateTime.compareTo(a.dateTime)),
          payments: [...?paymentsBy[c.id]]
            ..sort((a, b) => b.time.compareTo(a.time)),
        ),
    };
  }
}
