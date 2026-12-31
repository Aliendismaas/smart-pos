part of 'sales_bloc.dart';

class TopProduct {
  final String productId;
  final String productName;
  final double totalRevenue;

  /// In product units (a box of 24 counts 24).
  final double totalUnits;

  const TopProduct({
    required this.productId,
    required this.productName,
    required this.totalRevenue,
    required this.totalUnits,
  });
}

class SalesState extends Equatable {
  /// Ask this for sales; it reads them from storage when asked.
  final SalesQueries queries;

  /// Goes up whenever the sales may have changed, so screens that ask
  /// [queries] while building rebuild (select it).
  final int revision;
  final bool isLoading;
  final String? error;
  final DateTime selectedMonth;

  const SalesState({
    this.queries = ListSales.empty,
    this.revision = 0,
    this.isLoading = false,
    this.error,
    required this.selectedMonth,
  });

  SalesState copyWith({
    SalesQueries? queries,
    int? revision,
    bool? isLoading,
    String? error,
    DateTime? selectedMonth,
  }) {
    return SalesState(
      queries: queries ?? this.queries,
      revision: revision ?? this.revision,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      selectedMonth: selectedMonth ?? this.selectedMonth,
    );
  }

  /// What the dashboard for [selectedMonth] needs: that month, the one
  /// before (to compare), and today.
  List<SaleTransaction> dashboardSales({DateTime? now}) {
    final m = selectedMonth;
    final from = DateTime(m.year, m.month - 1), to = DateTime(m.year, m.month + 1);
    final today = now ?? DateTime.now();
    final months = queries.between(from, to);
    if (!today.isBefore(from) && today.isBefore(to)) return months;
    return [...months, ...queries.day(today)];
  }

  // --- Computed Analytics ---

  double get todayTotal => queries
      .day(DateTime.now())
      .fold(0.0, (sum, s) => sum + s.totalAmount);

  int get todayCount =>
      queries.day(DateTime.now()).where((s) => !s.isReturn).length;

  double get monthTotal => queries
      .month(DateTime.now())
      .fold(0.0, (sum, s) => sum + s.totalAmount);

  int get monthCount =>
      queries.month(DateTime.now()).where((s) => !s.isReturn).length;

  List<SaleTransaction> get _thisYear {
    final now = DateTime.now();
    return queries.between(DateTime(now.year), DateTime(now.year + 1));
  }

  double get yearTotal => _thisYear.fold(0.0, (sum, s) => sum + s.totalAmount);

  int get yearCount => _thisYear.where((s) => !s.isReturn).length;

  double get allTimeTotal =>
      queries.all().fold(0.0, (sum, s) => sum + s.totalAmount);

  /// Sales only; returns lower the totals but aren't orders.
  int get allTimeCount => queries.all().where((s) => !s.isReturn).length;

  /// Over every sale (slow with years of sales; the dashboard has its own).
  List<TopProduct> get topProducts {
    final Map<String, TopProduct> map = {};
    for (final sale in queries.all()) {
      // Line totals are before any discount; scale them so revenue matches
      // what was actually paid (also corrects older discounted sales).
      final linesTotal = sale.items.fold<double>(0, (sum, i) => sum + i.total);
      final paidRatio = linesTotal != 0 ? sale.itemsPaid / linesTotal : 1.0;
      for (final item in sale.items) {
        final revenue = item.total * paidRatio;
        final existing = map[item.productId];
        if (existing != null) {
          map[item.productId] = TopProduct(
            productId: item.productId,
            productName: item.productName,
            totalRevenue: existing.totalRevenue + revenue,
            totalUnits: existing.totalUnits + item.stockUnits,
          );
        } else {
          map[item.productId] = TopProduct(
            productId: item.productId,
            productName: item.productName,
            totalRevenue: revenue,
            totalUnits: item.stockUnits,
          );
        }
      }
    }
    final list = map.values.toList()
      ..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
    return list.take(5).toList();
  }

  /// Returns a map of day → total for the selectedMonth
  Map<int, double> get dailySalesForMonth {
    final Map<int, double> result = {};
    for (final sale in queries.month(selectedMonth)) {
      final day = sale.dateTime.day;
      result[day] = (result[day] ?? 0.0) + sale.totalAmount;
    }
    return result;
  }

  @override
  List<Object?> get props =>
      [queries, revision, isLoading, error, selectedMonth];
}
