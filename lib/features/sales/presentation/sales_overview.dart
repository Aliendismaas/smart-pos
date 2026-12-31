import 'package:intl/intl.dart';

import '../domain/entities/sale_transaction.dart';
import 'dashboard_summary.dart';
import '../../../core/l10n/l10n.dart';
import '../domain/sales_queries.dart';

/// The time windows the Sales tab can show.
enum SalesPeriod {
  today('Today'),
  yesterday('Yesterday'),
  thisWeek('This week'),
  thisMonth('This month'),
  lastMonth('Last month'),
  allTime('All time');

  const SalesPeriod(this._label);

  final String _label;

  String get label => tr(_label);

  /// Start (inclusive) and end (exclusive) of the period around [now], or
  /// null for [allTime]. Weeks start on Monday.
  ({DateTime start, DateTime end})? range(DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    return switch (this) {
      SalesPeriod.today => (
          start: day,
          end: DateTime(day.year, day.month, day.day + 1),
        ),
      SalesPeriod.yesterday => (
          start: DateTime(day.year, day.month, day.day - 1),
          end: day,
        ),
      SalesPeriod.thisWeek => (
          start: DateTime(day.year, day.month, day.day - (day.weekday - 1)),
          end: DateTime(day.year, day.month, day.day + 1),
        ),
      SalesPeriod.thisMonth => (
          start: DateTime(day.year, day.month),
          end: DateTime(day.year, day.month + 1),
        ),
      SalesPeriod.lastMonth => (
          start: DateTime(day.year, day.month - 1),
          end: DateTime(day.year, day.month),
        ),
      SalesPeriod.allTime => null,
    };
  }

  bool contains(DateTime date, DateTime now) {
    final r = range(now);
    return r == null || (!date.isBefore(r.start) && date.isBefore(r.end));
  }
}

/// The sales in [period] around [now].
List<SaleTransaction> salesIn(
    SalesQueries sales, SalesPeriod period, DateTime now) {
  final r = period.range(now);
  return r == null ? sales.all() : sales.between(r.start, r.end);
}

/// How many sales are in [period] around [now].
int countIn(SalesQueries sales, SalesPeriod period, DateTime now) {
  final r = period.range(now);
  return r == null ? sales.count : sales.countIn(r.start, r.end);
}

/// The sales of one calendar day, newest first.
class SalesDay {
  final DateTime date;
  final List<SaleTransaction> sales;

  const SalesDay(this.date, this.sales);

  double get total => sales.fold(0, (sum, s) => sum + s.totalAmount);

  /// "Today", "Yesterday", "Mon, 8 Dec" or "Mon, 8 Dec 2025".
  String label(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final days = today.difference(date).inDays;
    if (days == 0) return tr('Today');
    if (days == 1) return tr('Yesterday');
    return DateFormat(date.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM y')
        .format(date);
  }
}

/// Everything the Sales tab shows, worked out from the full sales list.
class SalesOverview {
  /// Totals for the whole period (search and payment filters don't change
  /// what was collected). Pay later sales aren't collected yet, so they
  /// are counted in [onCredit] instead.
  final double collected;
  final double onCredit;
  final int orders;
  final int items;

  /// Money given back on returns in the period (positive), already taken
  /// off [collected] and [onCredit].
  final double refunds;
  final int returnCount;

  /// Money per payment method in the period (cash and mobile money always
  /// listed, even at zero).
  final List<PaymentSplit> payments;

  /// Sales matching the period, payment method and search, by day.
  final List<SalesDay> days;

  /// How many sales outside the period match the search; lets the screen
  /// offer to look further back.
  final int matchesOutsidePeriod;

  const SalesOverview({
    required this.collected,
    this.onCredit = 0,
    required this.orders,
    required this.items,
    this.refunds = 0,
    this.returnCount = 0,
    required this.payments,
    required this.days,
    required this.matchesOutsidePeriod,
  });

  double? get averageBill =>
      orders > 0 ? (collected + onCredit) / orders : null;

  int get shownCount => days.fold(0, (sum, d) => sum + d.sales.length);

  /// True when [sale] matches the search [query]: its receipt number, the
  /// customer, who served it, or the name of something on it.
  static bool matches(SaleTransaction sale, String query) =>
      SalesQueries.matchesSearch(sale, query);

  factory SalesOverview.compute({
    required List<SaleTransaction> sales,
    required SalesPeriod period,
    String query = '',
    String? method,
    DateTime? now,

    /// How many sales match [query] in all time, when [sales] holds only
    /// the period: the rest are "in other periods".
    int? matchesInAll,
  }) {
    final at = now ?? DateTime.now();

    var collected = 0.0, onCredit = 0.0, refunds = 0.0;
    var orders = 0, items = 0, outside = 0, returns = 0, foundIn = 0;
    final amounts = <String, double>{};
    final counts = <String, int>{};
    final shown = <SaleTransaction>[];

    for (final sale in sales) {
      final inPeriod = period.contains(sale.dateTime, at);
      final found = matches(sale, query);
      if (!inPeriod) {
        if (query.trim().isNotEmpty && found) outside++;
        continue;
      }
      if (found) foundIn++;
      final saleMethod = PaymentSplit.normalize(sale.paymentMethod);
      if (sale.isPayLater) {
        onCredit += sale.totalAmount;
      } else {
        collected += sale.totalAmount;
      }
      items += sale.items.fold<int>(0, (n, i) => n + i.count);
      amounts[saleMethod] = (amounts[saleMethod] ?? 0) + sale.totalAmount;
      if (sale.isReturn) {
        refunds -= sale.totalAmount;
        returns++;
      } else {
        orders++;
        counts[saleMethod] = (counts[saleMethod] ?? 0) + 1;
      }

      if (found && (method == null || method == saleMethod)) shown.add(sale);
    }

    shown.sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final days = <SalesDay>[];
    for (final sale in shown) {
      final d = sale.dateTime;
      final day = DateTime(d.year, d.month, d.day);
      if (days.isEmpty || days.last.date != day) {
        days.add(SalesDay(day, []));
      }
      days.last.sales.add(sale);
    }

    return SalesOverview(
      collected: collected,
      onCredit: onCredit,
      orders: orders,
      items: items,
      refunds: refunds,
      returnCount: returns,
      payments: PaymentSplit.fromTotals(amounts, counts),
      days: days,
      matchesOutsidePeriod: query.trim().isEmpty
          ? 0
          : matchesInAll == null
              ? outside
              : matchesInAll - foundIn,
    );
  }
}
