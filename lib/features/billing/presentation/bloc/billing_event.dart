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

class AddProductToCartEvent extends BillingEvent {
  final Product product;
  const AddProductToCartEvent(this.product);
  @override
  List<Object> get props => [product];
}

class RemoveProductFromCartEvent extends BillingEvent {
  final String productId;
  const RemoveProductFromCartEvent(this.productId);
  @override
  List<Object> get props => [productId];
}

class UpdateQuantityEvent extends BillingEvent {
  final String productId;
  final int quantity;
  const UpdateQuantityEvent(this.productId, this.quantity);
  @override
  List<Object> get props => [productId, quantity];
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
  const CompleteSaleEvent({this.paymentMethod = 'Cash'});
  @override
  List<Object> get props => [paymentMethod];
}

class PrintReceiptEvent extends BillingEvent {
  final String shopName;
  final String address1;
  final String address2;
  final String phone;
  final String footer;
  final String paymentMethod;

  const PrintReceiptEvent({
    required this.shopName,
    required this.address1,
    required this.address2,
    required this.phone,
    required this.footer,
    required this.paymentMethod,
  });

  @override
  List<Object> get props =>
      [shopName, address1, address2, phone, footer, paymentMethod];
}

class ReprintReceiptEvent extends BillingEvent {
  final String shopName;
  final String address1;
  final String address2;
  final String phone;
  final String footer;
  final SaleTransaction sale;

  const ReprintReceiptEvent({
    required this.shopName,
    required this.address1,
    required this.address2,
    required this.phone,
    required this.footer,
    required this.sale,
  });

  @override
  List<Object> get props => [shopName, address1, address2, phone, footer, sale];
}
