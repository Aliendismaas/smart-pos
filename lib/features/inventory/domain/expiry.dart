import 'dart:math';

import 'package:equatable/equatable.dart';

import '../../../core/utils/qty.dart';
import '../../product/domain/entities/product.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import 'stock_move.dart';

/// Reads an expiry date the way it's printed on packs: "31/12/2027",
/// "31-12-27", "12/2027" or just the digits ("311227", "1227"). Without a
/// day it's the last day of that month. Null when it isn't a date.
DateTime? parseExpiry(String text) {
  final parts =
      text.trim().split(RegExp(r'[^0-9]+')).where((p) => p.isNotEmpty).toList();
  if (parts.length == 1) {
    final d = parts.single;
    switch (d.length) {
      case 4:
        return _date(null, d.substring(0, 2), d.substring(2));
      case 6:
        // 311227, or 122027: no month is 20, so only one can be right.
        return _date(d.substring(0, 2), d.substring(2, 4), d.substring(4)) ??
            _date(null, d.substring(0, 2), d.substring(2));
      case 8:
        return _date(d.substring(0, 2), d.substring(2, 4), d.substring(4));
    }
    return null;
  }
  if (parts.length == 2) return _date(null, parts[0], parts[1]);
  if (parts.length != 3) return null;
  return parts.first.length == 4
      ? _date(parts[2], parts[1], parts[0])
      : _date(parts[0], parts[1], parts[2]);
}

DateTime? _date(String? day, String month, String year) {
  if (year.length != 2 && year.length != 4) return null;
  final y = int.parse(year) + (year.length == 2 ? 2000 : 0);
  final m = int.parse(month);
  if (y < 2000 || y > 2100 || m < 1 || m > 12) return null;
  final last = DateTime(y, m + 1, 0).day;
  final d = day == null ? last : int.parse(day);
  return d < 1 || d > last ? null : DateTime(y, m, d);
}

/// Whole days from [now] to [expiry]: 0 on the day itself, negative once
/// expired. Things can still be sold on their expiry date.
int daysLeft(DateTime expiry, DateTime now) =>
    DateTime.utc(expiry.year, expiry.month, expiry.day)
        .difference(DateTime.utc(now.year, now.month, now.day))
        .inDays;

/// Units of one product with the same expiry date and batch number.
class StockBatch extends Equatable {
  final DateTime expiry;
  final String batchNo;

  /// Units still on the shelf.
  final double quantity;

  const StockBatch({
    required this.expiry,
    this.batchNo = '',
    required this.quantity,
  });

  String get key => StockMove.batchKey(expiry, batchNo)!;

  bool isExpired(DateTime now) => daysLeft(expiry, now) < 0;

  @override
  List<Object?> get props => [expiry, batchNo, quantity];
}

/// What is left of a product, by expiry date.
class ProductBatches {
  final Product product;

  /// Earliest expiry first; only batches with something left.
  final List<StockBatch> batches;

  /// Units without an expiry date.
  final double undated;

  const ProductBatches(this.product, this.batches, this.undated);

  List<StockBatch> expired(DateTime now) =>
      batches.where((b) => b.isExpired(now)).toList();

  /// The batch to sell first.
  StockBatch? next(DateTime now) =>
      batches.where((b) => !b.isExpired(now)).firstOrNull;
}

/// A batch with its product, for lists.
typedef BatchLine = ({Product product, StockBatch batch});

/// How much of each expiry date is left, worked out from the deliveries,
/// sales, returns, counts and write-offs.
///
/// Nothing about "how much is left" is stored, so two phones selling at
/// the same time can't overwrite each other. The rule is that the oldest
/// stock is sold first: units without a date (stock from before dates were
/// used), then the earliest date. Expired units aren't counted as sold
/// while there is anything else, so they stay on the list until someone
/// writes them off.
class ExpiryBook {
  /// Products with dated stock left, by id.
  final Map<String, ProductBatches> byProduct;

  /// Every batch left, earliest expiry first.
  final List<BatchLine> lines;

  const ExpiryBook._(this.byProduct, this.lines);

  static const empty = ExpiryBook._({}, []);

  static (
    List<Product>,
    List<StockMove>,
    List<SaleTransaction>,
    ExpiryBook
  )? _last;

  /// [compute], remembered while the lists stay the same.
  factory ExpiryBook.of(List<Product> products, List<StockMove> moves,
      List<SaleTransaction> sales) {
    final last = _last;
    if (last != null &&
        identical(last.$1, products) &&
        identical(last.$2, moves) &&
        identical(last.$3, sales)) {
      return last.$4;
    }
    final book = ExpiryBook.compute(products, moves, sales);
    _last = (products, moves, sales, book);
    return book;
  }

  factory ExpiryBook.compute(List<Product> products, List<StockMove> moves,
      List<SaleTransaction> sales) {
    final dated = {
      for (final m in moves)
        if (m.addsDatedStock) m.productId,
    };
    if (dated.isEmpty) return empty;

    final events = {for (final id in dated) id: <_Event>[]};
    for (final s in sales) {
      for (final i in s.items) {
        events[i.productId]?.add(_Event.sale(s, -i.stockUnits));
      }
    }
    for (final m in moves) {
      events[m.productId]?.add(_Event.move(m));
    }

    final byProduct = <String, ProductBatches>{};
    final lines = <BatchLine>[];
    for (final p in products) {
      final list = events[p.id];
      if (list == null || !p.trackStock) continue;
      final result = _replay(p, list);
      if (result.batches.isEmpty) continue;
      byProduct[p.id] = result;
      lines.addAll([for (final b in result.batches) (product: p, batch: b)]);
    }
    lines.sort((a, b) {
      final d = a.batch.expiry.compareTo(b.batch.expiry);
      return d != 0
          ? d
          : a.product.name
              .toLowerCase()
              .compareTo(b.product.name.toLowerCase());
    });
    return ExpiryBook._(byProduct, lines);
  }

  static ProductBatches _replay(Product p, List<_Event> events) {
    events.sort((a, b) {
      final d = a.time.compareTo(b.time);
      // A return that is written off comes back first.
      return d != 0 ? d : a.order.compareTo(b.order);
    });
    final start = events.indexWhere((e) => e.move?.addsDatedStock ?? false);
    final since = events.sublist(start);

    // Whatever was there before the first date has no date.
    final stock = max(p.stock, 0.0);
    final change = since.fold<double>(0, (sum, e) => sum + e.quantity);
    final shelf = _Shelf(max(roundQty(stock - change), 0));
    final soldFrom = <String, List<(String?, double)>>{};

    for (final e in since) {
      final m = e.move;
      if (m == null) {
        final sale = e.sale!;
        if (e.quantity < 0) {
          (soldFrom[sale.id] ??= []).addAll(shelf.take(-e.quantity, e.time));
        } else {
          // Returned units go back to the batch they were sold from.
          shelf.putBack(e.quantity, soldFrom[sale.returnOfId] ?? []);
        }
      } else if (m.kind == StockMoveKind.dated) {
        final q = min(m.datedQuantity, shelf.undated);
        if (m.expiry != null && q > 0) {
          shelf.undated = roundQty(shelf.undated - q);
          shelf.add(m.batch, q, expiry: m.expiry, batchNo: m.batchNo);
        }
      } else if (e.quantity > 0) {
        shelf.add(m.batch, e.quantity, expiry: m.expiry, batchNo: m.batchNo);
      } else if (e.quantity < 0) {
        shelf.take(-e.quantity, e.time,
            from: m.batch, earliest: m.kind == StockMoveKind.expired);
      }
    }

    // Stock typed over on the product, or sold below zero, isn't an event.
    final gap = roundQty(stock - shelf.total);
    if (gap > 0) shelf.undated = roundQty(shelf.undated + gap);
    if (gap < 0) shelf.take(-gap, since.last.time);

    return ProductBatches(
      p,
      [
        for (final b in shelf.sorted)
          if (b.left > 0)
            StockBatch(expiry: b.expiry, batchNo: b.batchNo, quantity: b.left),
      ],
      shelf.undated,
    );
  }

  List<BatchLine> expired(DateTime now) =>
      lines.where((l) => l.batch.isExpired(now)).toList();

  /// Not expired yet, but will be within [days].
  List<BatchLine> soon(DateTime now, int days) => lines.where((l) {
        final left = daysLeft(l.batch.expiry, now);
        return left >= 0 && left <= days;
      }).toList();

  List<BatchLine> later(DateTime now, int days) =>
      lines.where((l) => daysLeft(l.batch.expiry, now) > days).toList();

  /// What [lines] cost the shop; products without a cost count 0.
  static double cost(Iterable<BatchLine> lines) =>
      lines.fold(0, (sum, l) => sum + l.batch.quantity * l.product.costPrice);
}

class _Event {
  final StockMove? move;
  final SaleTransaction? sale;

  /// Change in stock.
  final double quantity;

  _Event.move(StockMove this.move)
      : sale = null,
        quantity = move.quantity;

  _Event.sale(SaleTransaction this.sale, this.quantity) : move = null;

  DateTime get time => move?.time ?? sale!.dateTime;
  int get order => move == null ? 0 : 1;
}

class _Bin {
  final DateTime expiry;
  final String batchNo;
  double left = 0;

  _Bin(this.expiry, this.batchNo);
}

/// One product's stock while its history is replayed.
class _Shelf {
  double undated;
  final Map<String, _Bin> _bins = {};

  _Shelf(this.undated);

  List<_Bin> get sorted =>
      _bins.values.toList()..sort((a, b) => a.expiry.compareTo(b.expiry));

  double get total =>
      roundQty(_bins.values.fold(undated, (sum, b) => sum + b.left));

  void add(String? key, double q, {DateTime? expiry, String batchNo = ''}) {
    final bin = key == null
        ? null
        : _bins[key] ??= _Bin(expiry ?? DateTime(2100), batchNo);
    if (bin == null) {
      undated = roundQty(undated + q);
    } else {
      bin.left = roundQty(bin.left + q);
    }
  }

  /// Takes [q] units, from the batch [from] first when given, and returns
  /// which batches they came from (null: without a date). [earliest] takes
  /// the earliest dates before units without one.
  List<(String?, double)> take(double q, DateTime at,
      {String? from, bool earliest = false}) {
    final taken = <(String?, double)>[];
    var left = q;

    void takeBin(MapEntry<String, _Bin> e) {
      final n = min(left, e.value.left);
      if (n <= 0) return;
      e.value.left = roundQty(e.value.left - n);
      left = roundQty(left - n);
      taken.add((e.key, n));
    }

    void takeUndated() {
      final n = min(left, undated);
      if (n <= 0) return;
      undated = roundQty(undated - n);
      left = roundQty(left - n);
      taken.add((null, n));
    }

    final bins = _bins.entries.toList()
      ..sort((a, b) => a.value.expiry.compareTo(b.value.expiry));
    if (from != null) bins.where((e) => e.key == from).forEach(takeBin);
    if (earliest) {
      bins.forEach(takeBin);
      takeUndated();
      return taken;
    }
    takeUndated();
    bins.where((e) => daysLeft(e.value.expiry, at) >= 0).forEach(takeBin);
    bins.forEach(takeBin);
    return taken;
  }

  /// Puts [q] returned units back where [soldFrom] says they came from.
  void putBack(double q, List<(String?, double)> soldFrom) {
    var left = q;
    while (left > 0 && soldFrom.isNotEmpty) {
      final (key, n) = soldFrom.removeLast();
      final back = min(left, n);
      add(key, back);
      left = roundQty(left - back);
      if (n > back) soldFrom.add((key, roundQty(n - back)));
    }
    if (left > 0) undated = roundQty(undated + left);
  }
}
