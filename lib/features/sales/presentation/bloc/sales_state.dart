part of 'sales_bloc.dart';

class TopProduct {
  final String productId;
  final String productName;
  final double totalRevenue;
  final int totalUnits;

  const TopProduct({
    required this.productId,
    required this.productName,
    required this.totalRevenue,
    required this.totalUnits,
  });
}

class SalesState extends Equatable {
  final List<SaleTransaction> allSales;
  final bool isLoading;
  final String? error;
  final DateTime selectedMonth;

  const SalesState({
    this.allSales = const [],
    this.isLoading = false,
    this.error,
    required this.selectedMonth,
  });

  SalesState copyWith({
    List<SaleTransaction>? allSales,
    bool? isLoading,
    String? error,
    DateTime? selectedMonth,
  }) {
    return SalesState(
      allSales: allSales ?? this.allSales,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      selectedMonth: selectedMonth ?? this.selectedMonth,
    );
  }

  // --- Computed Analytics ---

  double get todayTotal {
    final now = DateTime.now();
    return allSales
        .where((s) =>
            s.dateTime.year == now.year &&
            s.dateTime.month == now.month &&
            s.dateTime.day == now.day)
        .fold(0.0, (sum, s) => sum + s.totalAmount);
  }

  int get todayCount {
    final now = DateTime.now();
    return allSales
        .where((s) =>
            s.dateTime.year == now.year &&
            s.dateTime.month == now.month &&
            s.dateTime.day == now.day)
        .length;
  }

  double get monthTotal {
    final now = DateTime.now();
    return allSales
        .where(
            (s) => s.dateTime.year == now.year && s.dateTime.month == now.month)
        .fold(0.0, (sum, s) => sum + s.totalAmount);
  }

  int get monthCount {
    final now = DateTime.now();
    return allSales
        .where(
            (s) => s.dateTime.year == now.year && s.dateTime.month == now.month)
        .length;
  }

  double get yearTotal {
    final now = DateTime.now();
    return allSales
        .where((s) => s.dateTime.year == now.year)
        .fold(0.0, (sum, s) => sum + s.totalAmount);
  }

  int get yearCount {
    final now = DateTime.now();
    return allSales.where((s) => s.dateTime.year == now.year).length;
  }

  double get allTimeTotal =>
      allSales.fold(0.0, (sum, s) => sum + s.totalAmount);

  int get allTimeCount => allSales.length;

  List<TopProduct> get topProducts {
    final Map<String, TopProduct> map = {};
    for (final sale in allSales) {
      // Line totals are before any discount; scale them so revenue matches
      // what was actually paid (also corrects older discounted sales).
      final linesTotal = sale.items.fold<double>(0, (sum, i) => sum + i.total);
      final paidRatio = linesTotal > 0 ? sale.totalAmount / linesTotal : 1.0;
      for (final item in sale.items) {
        final revenue = item.total * paidRatio;
        final existing = map[item.productId];
        if (existing != null) {
          map[item.productId] = TopProduct(
            productId: item.productId,
            productName: item.productName,
            totalRevenue: existing.totalRevenue + revenue,
            totalUnits: existing.totalUnits + item.quantity,
          );
        } else {
          map[item.productId] = TopProduct(
            productId: item.productId,
            productName: item.productName,
            totalRevenue: revenue,
            totalUnits: item.quantity,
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
    for (final sale in allSales) {
      if (sale.dateTime.year == selectedMonth.year &&
          sale.dateTime.month == selectedMonth.month) {
        final day = sale.dateTime.day;
        result[day] = (result[day] ?? 0.0) + sale.totalAmount;
      }
    }
    return result;
  }

  @override
  List<Object?> get props => [allSales, isLoading, error, selectedMonth];
}
