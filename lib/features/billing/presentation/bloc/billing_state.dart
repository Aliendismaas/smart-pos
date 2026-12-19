part of 'billing_bloc.dart';

class BillingState extends Equatable {
  final List<CartItem> cartItems;
  final String? error;
  final bool isPrinting;
  final bool isSaving;
  final bool printSuccess;
  final bool saleCompleted;
  final double discountPercent;

  /// Sales parked with Hold, oldest first. Kept in memory only.
  final List<HeldCart> heldCarts;

  /// Who is buying; needed for Pay later.
  final Customer? customer;

  /// Priced at wholesale (products without a wholesale price keep theirs).
  final bool wholesale;

  /// Delivery, packing and the like, added after the discount.
  final List<SaleCharge> charges;

  /// Loyalty points the customer wants to use, each worth [pointValue].
  final int pointsToUse;
  final double pointValue;

  /// The sale just recorded, so its bill can be sent; kept when the cart
  /// is cleared.
  final SaleTransaction? lastSale;

  const BillingState({
    this.cartItems = const [],
    this.error,
    this.isPrinting = false,
    this.isSaving = false,
    this.printSuccess = false,
    this.saleCompleted = false,
    this.discountPercent = 0,
    this.heldCarts = const [],
    this.customer,
    this.wholesale = false,
    this.charges = const [],
    this.pointsToUse = 0,
    this.pointValue = 0,
    this.lastSale,
  });

  double get subtotalAmount =>
      roundMoney(cartItems.fold(0.0, (sum, item) => sum + item.total));
  double get discountAmount => roundMoney(subtotalAmount * discountPercent / 100);
  double get chargesAmount => roundMoney(SaleCharge.total(charges));

  /// What the items cost after the discount, before points.
  double get itemsPayable => roundMoney(subtotalAmount - discountAmount);

  /// Money taken off for points; never more than the items cost.
  double get pointsDiscount =>
      roundMoney(min(pointsToUse * pointValue, itemsPayable));

  /// The points that pay for [pointsDiscount]: fewer than [pointsToUse]
  /// when the cart became smaller.
  int get pointsUsed => pointsDiscount <= 0
      ? 0
      : min(pointsToUse, (pointsDiscount / pointValue - 1e-9).ceil());

  double get totalAmount => itemsPayable - pointsDiscount + chargesAmount;

  BillingState copyWith({
    List<CartItem>? cartItems,
    String? error,
    bool clearError = false,
    bool? isPrinting,
    bool? isSaving,
    bool? printSuccess,
    bool? saleCompleted,
    double? discountPercent,
    List<HeldCart>? heldCarts,
    Customer? customer,
    bool clearCustomer = false,
    bool? wholesale,
    List<SaleCharge>? charges,
    int? pointsToUse,
    double? pointValue,
    SaleTransaction? lastSale,
  }) {
    return BillingState(
      cartItems: cartItems ?? this.cartItems,
      error: clearError ? null : (error ?? this.error),
      isPrinting: isPrinting ?? this.isPrinting,
      isSaving: isSaving ?? this.isSaving,
      printSuccess: printSuccess ?? this.printSuccess,
      saleCompleted: saleCompleted ?? this.saleCompleted,
      discountPercent: discountPercent ?? this.discountPercent,
      heldCarts: heldCarts ?? this.heldCarts,
      customer: clearCustomer ? null : customer ?? this.customer,
      wholesale: wholesale ?? this.wholesale,
      charges: charges ?? this.charges,
      pointsToUse: pointsToUse ?? this.pointsToUse,
      pointValue: pointValue ?? this.pointValue,
      lastSale: lastSale ?? this.lastSale,
    );
  }

  @override
  List<Object?> get props => [
        cartItems,
        error,
        isPrinting,
        isSaving,
        printSuccess,
        saleCompleted,
        discountPercent,
        heldCarts,
        customer,
        wholesale,
        charges,
        pointsToUse,
        pointValue,
        lastSale,
      ];
}
