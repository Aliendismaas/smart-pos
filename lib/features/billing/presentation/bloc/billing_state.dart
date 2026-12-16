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
  });

  double get subtotalAmount => cartItems.fold(0, (sum, item) => sum + item.total);
  double get discountAmount => subtotalAmount * discountPercent / 100;
  double get totalAmount => subtotalAmount - discountAmount;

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
      ];
}
