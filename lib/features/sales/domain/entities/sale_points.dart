import 'package:equatable/equatable.dart';

/// Loyalty points on one sale. The numbers are kept on the sale, so
/// changing the shop's rules later doesn't change what people already
/// have. On a return they are negative: points earned are taken back and
/// points used are given back.
class SalePoints extends Equatable {
  final int earned;
  final int used;

  /// Money taken off for [used]; part of the sale's discount.
  final double value;

  /// What the customer had after the sale, as their receipt says. Only for
  /// showing: the real balance adds up all their sales.
  final int? balance;

  const SalePoints({
    this.earned = 0,
    this.used = 0,
    this.value = 0,
    this.balance,
  });

  bool get isEmpty => earned == 0 && used == 0;

  /// What the sale adds to the customer's points.
  int get change => earned - used;

  Map<String, dynamic> toMap() => {
        'earned': earned,
        'used': used,
        'value': value,
        if (balance != null) 'balance': balance,
      };

  /// Null for anything that isn't points, so old sales stay as they were.
  static SalePoints? tryParse(Object? v) {
    if (v is! Map) return null;
    int whole(String key) => (v[key] as num?)?.round() ?? 0;
    final points = SalePoints(
      earned: whole('earned'),
      used: whole('used'),
      value: (v['value'] as num?)?.toDouble() ?? 0,
      balance: (v['balance'] as num?)?.round(),
    );
    return points.isEmpty ? null : points;
  }

  @override
  List<Object?> get props => [earned, used, value, balance];
}
