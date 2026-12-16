import 'package:equatable/equatable.dart';

import '../../../customers/domain/customer.dart';
import 'cart_item.dart';

/// A cart put aside with Hold so the next customer can be served.
class HeldCart extends Equatable {
  final String id;
  final List<CartItem> items;
  final double discountPercent;
  final DateTime heldAt;
  final Customer? customer;

  const HeldCart({
    required this.id,
    required this.items,
    required this.heldAt,
    this.discountPercent = 0,
    this.customer,
  });

  int get itemCount => items.fold(0, (sum, item) => sum + item.quantity);

  double get subtotal => items.fold(0, (sum, item) => sum + item.total);

  double get total => subtotal - subtotal * discountPercent / 100;

  @override
  List<Object?> get props => [id, items, discountPercent, heldAt, customer];
}
