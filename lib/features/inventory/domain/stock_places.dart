import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/utils/qty.dart';
import '../../product/domain/entities/product.dart';
import 'stock_move.dart';

/// Somewhere stock is kept besides the shop: a store room, a godown, a
/// second branch. The shop itself is "no place" (null) everywhere, so
/// shops with one room never see any of this.
class StockPlace extends Equatable {
  final String id;
  final String name;

  const StockPlace({required this.id, required this.name});

  factory StockPlace.create(String name) =>
      StockPlace(id: const Uuid().v4(), name: name.trim());

  /// How a place reads on screen; null is the shop.
  static String label(String? name) =>
      name == null || name.isEmpty ? tr('Shop') : name;

  Map<String, dynamic> toMap() => {'id': id, 'name': name};

  factory StockPlace.fromMap(Map map) =>
      StockPlace(id: '${map['id']}', name: '${map['name'] ?? ''}');

  @override
  List<Object?> get props => [id, name];
}

/// How many units of each product are in each place, worked out from the
/// stock moves.
///
/// A product's `stock` stays the total everywhere. What is in a place is
/// what was received, moved, counted and written off there; the shop has
/// the rest, because sales always come out of the shop. Nothing is stored,
/// so two phones moving stock at the same time can't overwrite each other.
class PlacesBook {
  final List<StockPlace> places;

  /// place id → product id → units.
  final Map<String, Map<String, double>> _at;

  const PlacesBook._(this.places, this._at);

  static (List<StockPlace>, List<StockMove>, PlacesBook)? _last;

  /// [compute], remembered while the lists stay the same.
  factory PlacesBook.of(List<StockPlace> places, List<StockMove> moves) {
    final last = _last;
    if (last != null &&
        identical(last.$1, places) &&
        identical(last.$2, moves)) {
      return last.$3;
    }
    final book = PlacesBook.compute(places, moves);
    _last = (places, moves, book);
    return book;
  }

  factory PlacesBook.compute(List<StockPlace> places, List<StockMove> moves) {
    final at = {for (final p in places) p.id: <String, double>{}};
    // Never below 0 on the way: two phones can take the last units of a
    // place at the same time, and the next count must still come out right.
    void add(String? place, String product, double q) {
      final stock = at[place];
      // A place that was removed: its units are back in the shop.
      if (stock == null) return;
      stock[product] = max(0.0, roundQty((stock[product] ?? 0) + q));
    }

    if (places.isNotEmpty) {
      final oldestFirst = moves
          .where((m) => m.placeId != null || m.toPlaceId != null)
          .toList()
        ..sort((a, b) {
          final byTime = a.time.compareTo(b.time);
          if (byTime != 0) return byTime;
          // Into a place before out of it.
          final byQuantity = b.quantity.compareTo(a.quantity);
          return byQuantity != 0 ? byQuantity : a.id.compareTo(b.id);
        });
      for (final m in oldestFirst) {
        if (m.kind == StockMoveKind.moved) {
          add(m.placeId, m.productId, -m.movedQuantity);
          add(m.toPlaceId, m.productId, m.movedQuantity);
        } else if (m.placeId != null) {
          add(m.placeId, m.productId, m.quantity);
        }
      }
    }
    return PlacesBook._(places, at);
  }

  bool get isEmpty => places.isEmpty;

  /// Units of [product] in [placeId] (null: the shop), never below 0.
  double quantity(Product product, String? placeId) {
    if (placeId != null) return _at[placeId]?[product.id] ?? 0;
    return max(0.0, roundQty(product.stock - elsewhere(product)));
  }

  /// Units of [product] outside the shop.
  double elsewhere(Product product) => roundQty(
      places.fold(0.0, (sum, p) => sum + quantity(product, p.id)));

  /// How many more the places should hold than there are: sold in the shop
  /// without recording that they were brought over.
  double missing(Product product) => product.trackStock
      ? max(0.0, roundQty(elsewhere(product) - product.stock))
      : 0;

  /// What finding [counted] units in [placeId] does to the product's total.
  double countChange(Product product, String? placeId, double counted) {
    final difference = roundQty(counted - quantity(product, placeId));
    final missing = this.missing(product);
    if (placeId == null) return roundQty(difference + missing);
    // Units gone from a store that were sold in the shop are not lost.
    return difference < 0
        ? min(0.0, roundQty(difference + missing))
        : difference;
  }

  /// What is in [placeId], by product name.
  List<({Product product, double quantity})> stockIn(
      String? placeId, List<Product> products) {
    return [
      for (final p in products)
        if (p.trackStock)
          if (quantity(p, placeId) case final q when q > 0)
            (product: p, quantity: q),
    ]..sort((a, b) =>
        a.product.name.toLowerCase().compareTo(b.product.name.toLowerCase()));
  }

  /// Low or out in the shop while another place has some: the place with
  /// the most, and how many it has.
  List<({Product product, StockPlace from, double there})> toBring(
      List<Product> products) {
    final result = <({Product product, StockPlace from, double there})>[];
    for (final p in products) {
      if (!p.trackStock || quantity(p, null) > p.alertLevel) continue;
      StockPlace? best;
      var most = 0.0;
      for (final place in places) {
        final q = min(quantity(p, place.id), p.stock);
        if (q > most) (best, most) = (place, q);
      }
      if (best != null) result.add((product: p, from: best, there: most));
    }
    return result
      ..sort((a, b) => a.product.name
          .toLowerCase()
          .compareTo(b.product.name.toLowerCase()));
  }
}
