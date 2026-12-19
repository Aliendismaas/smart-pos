import 'package:equatable/equatable.dart';

import '../../../../core/l10n/l10n.dart';

/// Money added to a sale that isn't for an item: delivery, packing, a
/// service fee. On a return the [amount] is negative.
class SaleCharge extends Equatable {
  /// One of [common] (stored in English) or the cashier's own words.
  final String label;
  final double amount;

  const SaleCharge(this.label, this.amount);

  /// Offered as quick choices.
  static const common = ['Delivery', 'Packing', 'Service fee', 'Transport'];

  /// [label] as it reads on screen.
  String get name => trData(label);

  Map<String, dynamic> toMap() => {'label': label, 'amount': amount};

  static SaleCharge fromMap(Map map) => SaleCharge(
      '${map['label'] ?? ''}', (map['amount'] as num?)?.toDouble() ?? 0);

  /// Reads a stored or synced list; anything else is no charges.
  static List<SaleCharge> listFrom(dynamic value) => value is List
      ? [for (final c in value.whereType<Map>()) fromMap(c)]
      : const [];

  static double total(Iterable<SaleCharge> charges) =>
      charges.fold(0, (sum, c) => sum + c.amount);

  @override
  List<Object?> get props => [label, amount];
}
