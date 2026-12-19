part of 'billing_bloc.dart';

abstract class BillingEvent extends Equatable {
  const BillingEvent();
  @override
  List<Object> get props => [];
}

class ScanBarcodeEvent extends BillingEvent {
  final String barcode;
  const ScanBarcodeEvent(this.barcode);
  @override
  List<Object> get props => [barcode];
}

/// Adds [quantity] of the product (or of its pack when [asPack]) to the
/// cart, joining the line that is already there.
class AddProductToCartEvent extends BillingEvent {
  final Product product;
  final bool asPack;
  final double quantity;
  const AddProductToCartEvent(this.product,
      {this.asPack = false, this.quantity = 1});
  @override
  List<Object> get props => [product, asPack, quantity];
}

/// [key] is the line's [CartItem.key] (the product id for unit lines).
class RemoveProductFromCartEvent extends BillingEvent {
  final String key;
  const RemoveProductFromCartEvent(this.key);
  @override
  List<Object> get props => [key];
}

/// Sets a line's quantity; 0 or less removes it. [key] is [CartItem.key].
/// With [amount], the line was sold by money ("TZS 2,000 of sugar") and
/// costs exactly that.
class UpdateQuantityEvent extends BillingEvent {
  final String key;
  final double quantity;
  final double? amount;
  const UpdateQuantityEvent(this.key, this.quantity, {this.amount});
  @override
  List<Object> get props => [key, quantity, if (amount != null) amount!];
}

/// Switches a line between selling by the unit and by the pack.
class SetLinePackEvent extends BillingEvent {
  final String key;
  final bool asPack;
  const SetLinePackEvent(this.key, this.asPack);
  @override
  List<Object> get props => [key, asPack];
}

/// Prices the whole cart at wholesale (or back to retail).
class SetWholesaleEvent extends BillingEvent {
  final bool wholesale;
  const SetWholesaleEvent(this.wholesale);
  @override
  List<Object> get props => [wholesale];
}

class ClearCartEvent extends BillingEvent {}

/// Parks the current cart (e.g. the customer went to fetch money) and
/// empties it for the next customer.
class HoldCartEvent extends BillingEvent {}

class ResumeHeldCartEvent extends BillingEvent {
  final String id;
  const ResumeHeldCartEvent(this.id);
  @override
  List<Object> get props => [id];
}

class DiscardHeldCartEvent extends BillingEvent {
  final String id;
  const DiscardHeldCartEvent(this.id);
  @override
  List<Object> get props => [id];
}

class ApplyDiscountEvent extends BillingEvent {
  final double percent;
  const ApplyDiscountEvent(this.percent);
  @override
  List<Object> get props => [percent];
}

/// Attaches a customer to the cart, or removes it when [customer] is null.
class SetCustomerEvent extends BillingEvent {
  final Customer? customer;
  const SetCustomerEvent(this.customer);
  @override
  List<Object> get props => [if (customer != null) customer!];
}

/// Records the current cart as a sale. Items, discount and total are taken
/// from the bloc state, so the UI can't send a stale copy.
class CompleteSaleEvent extends BillingEvent {
  final String paymentMethod;

  /// The customer's points before this sale, for the receipt and so they
  /// can't use more than they have.
  final int pointsBalance;
  const CompleteSaleEvent({this.paymentMethod = 'Cash', this.pointsBalance = 0});
  @override
  List<Object> get props => [paymentMethod, pointsBalance];
}

/// Pays part of the cart with the customer's points; 0 uses none.
class UsePointsEvent extends BillingEvent {
  final int points;
  const UsePointsEvent(this.points);
  @override
  List<Object> get props => [points];
}

/// Sets the extra charges (delivery, packing…) on the cart.
class SetChargesEvent extends BillingEvent {
  final List<SaleCharge> charges;
  const SetChargesEvent(this.charges);
  @override
  List<Object> get props => [charges];
}

/// Prints the cart as it is now, before the sale is recorded.
class PrintReceiptEvent extends BillingEvent {
  final Shop shop;
  final String paymentMethod;

  const PrintReceiptEvent({required this.shop, required this.paymentMethod});

  @override
  List<Object> get props => [shop, paymentMethod];
}

class ReprintReceiptEvent extends BillingEvent {
  final Shop shop;
  final SaleTransaction sale;

  const ReprintReceiptEvent({required this.shop, required this.sale});

  @override
  List<Object> get props => [shop, sale];
}
