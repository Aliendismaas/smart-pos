import 'package:equatable/equatable.dart';

import '../../../customers/domain/customer.dart';
import '../../../sales/domain/entities/sale_charge.dart';
import 'cart_item.dart';

/// A cart put aside with Hold so the next customer can be served.
class HeldCart extends Equatable {
  final String id;
  final List<CartItem> items;
  final double discountPercent;
  final DateTime heldAt;

  /// Priced at wholesale.
  final bool wholesale;
  final Customer? customer;
  final List<SaleCharge> charges;

  /// Points the customer wanted to use, and what one was worth.
  final int pointsToUse;
  final double pointValue;

  const HeldCart({
    required this.id,
    required this.items,
    required this.heldAt,
    this.discountPercent = 0,
    this.customer,
    this.wholesale = false,
    this.charges = const [],
    this.pointsToUse = 0,
    this.pointValue = 0,
  });

  /// Lines in the cart (1.5 kg of sugar is one item).
  int get itemCount => items.length;

  double get subtotal => items.fold(0, (sum, item) => sum + item.total);

  double get total {
    final items = subtotal - subtotal * discountPercent / 100;
    final points = pointsToUse * pointValue;
    return items - (points < items ? points : items) + SaleCharge.total(charges);
  }

  @override
  List<Object?> get props => [
        id,
        items,
        discountPercent,
        heldAt,
        customer,
        wholesale,
        charges,
        pointsToUse,
        pointValue,
      ];
}
