import 'package:equatable/equatable.dart';
import 'sale_item.dart';

class SaleTransaction extends Equatable {
  final String id;
  final DateTime dateTime;
  final List<SaleItem> items;

  /// Amount paid, after [discountAmount].
  final double totalAmount;
  final String paymentMethod;

  /// Discount given on the whole sale (0 for sales without a discount).
  final double discountAmount;

  /// Who bought, when a customer was picked (required for [payLater]).
  final String? customerId;

  /// The customer's name at the time of sale, so it still shows if the
  /// customer is later renamed or deleted.
  final String? customerName;

  /// Who made the sale, when staff PIN login is on (null otherwise). The
  /// name is kept as it was at the time of sale.
  final String? servedById;
  final String? servedByName;

  /// Payment method for sales on credit.
  static const payLater = 'Pay later';

  const SaleTransaction({
    required this.id,
    required this.dateTime,
    required this.items,
    required this.totalAmount,
    this.paymentMethod = 'Cash',
    this.discountAmount = 0,
    this.customerId,
    this.customerName,
    this.servedById,
    this.servedByName,
  });

  bool get isPayLater => paymentMethod == payLater;

  /// Sum of the line items, before the discount.
  double get subtotal => totalAmount + discountAmount;

  /// Short human-readable receipt number derived from the sale id.
  String get receiptNumber {
    final clean = id.replaceAll('-', '');
    return clean.substring(0, clean.length < 8 ? clean.length : 8).toUpperCase();
  }

  @override
  List<Object?> get props => [
        id,
        dateTime,
        items,
        totalAmount,
        paymentMethod,
        discountAmount,
        customerId,
        customerName,
        servedById,
        servedByName,
      ];
}
