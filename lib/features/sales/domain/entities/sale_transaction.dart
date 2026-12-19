import 'package:equatable/equatable.dart';
import 'sale_charge.dart';
import 'sale_item.dart';
import 'sale_points.dart';

class SaleTransaction extends Equatable {
  final String id;
  final DateTime dateTime;
  final List<SaleItem> items;

  /// Amount paid, after [discountAmount] and with [charges].
  final double totalAmount;
  final String paymentMethod;

  /// Discount given on the whole sale (0 for sales without a discount).
  final double discountAmount;

  /// Delivery, packing and the like, on top of the items.
  final List<SaleCharge> charges;

  /// Who bought, when a customer was picked (required for [payLater]).
  final String? customerId;

  /// The customer's name at the time of sale, so it still shows if the
  /// customer is later renamed or deleted.
  final String? customerName;

  /// Who made the sale, when staff PIN login is on (null otherwise). The
  /// name is kept as it was at the time of sale.
  final String? servedById;
  final String? servedByName;

  /// For a return: the id of the sale it gives money back on. Returns are
  /// stored like sales with negative quantities and amounts, so totals,
  /// cash, credit and profit net out on their own.
  final String? returnOfId;

  /// Why the items came back (returns only).
  final String? returnNote;

  /// Loyalty points earned and used, when the shop gives them and a
  /// customer was picked.
  final SalePoints? points;

  /// Payment method for sales on credit.
  static const payLater = 'Pay later';

  const SaleTransaction({
    required this.id,
    required this.dateTime,
    required this.items,
    required this.totalAmount,
    this.paymentMethod = 'Cash',
    this.discountAmount = 0,
    this.charges = const [],
    this.customerId,
    this.customerName,
    this.servedById,
    this.servedByName,
    this.returnOfId,
    this.returnNote,
    this.points,
  });

  bool get isReturn => returnOfId != null;

  /// The discount without what was paid with points.
  double get plainDiscount {
    final rest = discountAmount - (points?.value ?? 0);
    return rest.abs() < 0.02 ? 0 : rest;
  }

  bool get isPayLater => paymentMethod == payLater;

  double get chargesTotal => SaleCharge.total(charges);

  /// What was paid for the items alone, after the discount. Use this, not
  /// [totalAmount], to share the money out over the items.
  double get itemsPaid => totalAmount - chargesTotal;

  /// Sum of the line items, before the discount and [charges].
  double get subtotal => itemsPaid + discountAmount;

  /// Short human-readable receipt number derived from the sale id.
  String get receiptNumber => receiptNumberOf(id);

  /// Receipt number of the sale a return was made on, or null for sales.
  String? get returnOfReceipt =>
      returnOfId == null ? null : receiptNumberOf(returnOfId!);

  static String receiptNumberOf(String id) {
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
        charges,
        customerId,
        customerName,
        servedById,
        servedByName,
        returnOfId,
        returnNote,
        points,
      ];
}
