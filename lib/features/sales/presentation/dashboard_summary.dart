import '../../expenses/domain/entities/expense.dart';
import '../../inventory/domain/stock_move.dart';
import '../../profit_loss/profit_loss.dart';
import '../domain/entities/sale_transaction.dart';
import 'bloc/sales_bloc.dart';

/// How the money for a period came in, per payment method.
class PaymentSplit {
  final String method;
  final double amount;
  final int count;

  const PaymentSplit(this.method, this.amount, this.count);

  static const cash = 'Cash';
  static const mobileMoney = 'Mobile money';

  /// Groups the labels stored on sales ('Cash', 'Mobile Money', and
  /// whatever older versions saved) into the two methods the till offers.
  static String normalize(String raw) {
    final m = raw.trim().toLowerCase();
    if (m.isEmpty || m == 'cash') return cash;
    if (m.contains('mobile') ||
        m.contains('m-pesa') ||
        m.contains('mpesa') ||
        m.contains('tigo') ||
        m.contains('airtel') ||
        m.contains('halo')) {
      return mobileMoney;
    }
    return raw.trim();
  }

  /// Cash and mobile money always appear (even at zero), then any other
  /// method, largest first.
  static List<PaymentSplit> fromTotals(
      Map<String, double> amounts, Map<String, int> counts) {
    final others = amounts.keys
        .where((k) => k != cash && k != mobileMoney)
        .toList()
      ..sort((a, b) => amounts[b]!.compareTo(amounts[a]!));
    return [
      for (final method in [cash, mobileMoney, ...others])
        PaymentSplit(method, amounts[method] ?? 0, counts[method] ?? 0),
    ];
  }
}

/// Every figure the dashboard shows, worked out in one pass over the sales
/// and expenses instead of re-scanning the lists for each number.
class DashboardSummary {
  final DateTime month;
  final bool isCurrentMonth;

  final double sales;
  final int saleCount;
  final int unitsSold;
  final double expenses;
  final int expenseCount;
  final double previousMonthSales;

  final double todaySales;
  final int todaySaleCount;
  final double todayExpenses;

  /// Day of month → sales total, for [month].
  final Map<int, double> dailySales;
  final List<TopProduct> topProducts;

  /// Sales per payment method for [month] and for today.
  final List<PaymentSplit> monthPayments;
  final List<PaymentSplit> todayPayments;

  /// The month's profit and loss, the same figures as the Profit & loss
  /// page: sales less the cost of what was sold, expenses and write-offs.
  final ProfitLoss profitLoss;

  const DashboardSummary({
    required this.month,
    required this.isCurrentMonth,
    required this.sales,
    required this.saleCount,
    required this.unitsSold,
    required this.expenses,
    required this.expenseCount,
    required this.previousMonthSales,
    required this.todaySales,
    required this.todaySaleCount,
    required this.todayExpenses,
    required this.dailySales,
    required this.topProducts,
    required this.monthPayments,
    required this.todayPayments,
    required this.profitLoss,
  });

  /// Net profit for the month, as on the Profit & loss page.
  double get net => profitLoss.netProfit;
  double get todayNet => todaySales - todayExpenses;
  double get averageSale => saleCount > 0 ? sales / saleCount : 0;

  /// Net profit as a share of sales, or null when nothing was sold.
  double? get marginPercent {
    final margin = profitLoss.margin;
    return margin == null ? null : margin * 100;
  }

  /// Change in sales against the month before, or null when there is
  /// nothing to compare with.
  double? get changeVsPreviousPercent => previousMonthSales > 0
      ? (sales - previousMonthSales) / previousMonthSales * 100
      : null;

  /// The day with the highest sales, or null for a month without sales.
  MapEntry<int, double>? get bestDay {
    MapEntry<int, double>? best;
    for (final entry in dailySales.entries) {
      if (best == null || entry.value > best.value) best = entry;
    }
    return best;
  }

  factory DashboardSummary.compute({
    required List<SaleTransaction> sales,
    required List<Expense> expenses,
    required DateTime month,
    DateTime? now,
    int topProductCount = 5,
    List<StockMove> stockMoves = const [],
  }) {
    final today = now ?? DateTime.now();
    final previous = DateTime(month.year, month.month - 1);

    bool inMonth(DateTime d, DateTime m) =>
        d.year == m.year && d.month == m.month;
    bool isToday(DateTime d) =>
        d.year == today.year && d.month == today.month && d.day == today.day;

    var salesTotal = 0.0, previousTotal = 0.0, todayTotal = 0.0;
    var saleCount = 0, units = 0, todayCount = 0;
    final daily = <int, double>{};
    final revenue = <String, double>{};
    final unitsByProduct = <String, double>{};
    final names = <String, String>{};
    final monthByMethod = <String, double>{},
        todayByMethod = <String, double>{};
    final monthCountByMethod = <String, int>{},
        todayCountByMethod = <String, int>{};

    for (final sale in sales) {
      final date = sale.dateTime;
      final method = PaymentSplit.normalize(sale.paymentMethod);
      if (isToday(date)) {
        todayTotal += sale.totalAmount;
        todayByMethod[method] = (todayByMethod[method] ?? 0) + sale.totalAmount;
        // Returns lower the totals but aren't sales.
        if (!sale.isReturn) {
          todayCount++;
          todayCountByMethod[method] = (todayCountByMethod[method] ?? 0) + 1;
        }
      }
      if (inMonth(date, previous)) previousTotal += sale.totalAmount;
      if (!inMonth(date, month)) continue;

      salesTotal += sale.totalAmount;
      monthByMethod[method] = (monthByMethod[method] ?? 0) + sale.totalAmount;
      if (!sale.isReturn) {
        saleCount++;
        monthCountByMethod[method] = (monthCountByMethod[method] ?? 0) + 1;
      }
      daily[date.day] = (daily[date.day] ?? 0) + sale.totalAmount;

      // Line totals are before any discount; scale them so product revenue
      // matches what was actually paid.
      final linesTotal = sale.items.fold<double>(0, (sum, i) => sum + i.total);
      final paidRatio = linesTotal != 0 ? sale.itemsPaid / linesTotal : 1.0;
      for (final item in sale.items) {
        units += item.count;
        revenue[item.productId] =
            (revenue[item.productId] ?? 0) + item.total * paidRatio;
        unitsByProduct[item.productId] =
            (unitsByProduct[item.productId] ?? 0) + item.stockUnits;
        names[item.productId] = item.productName;
      }
    }

    var expenseTotal = 0.0, todayExpenseTotal = 0.0;
    var expenseCount = 0;
    for (final expense in expenses) {
      if (isToday(expense.dateTime)) todayExpenseTotal += expense.amount;
      if (inMonth(expense.dateTime, month)) {
        expenseTotal += expense.amount;
        expenseCount++;
      }
    }

    final top = revenue.entries
        .map((e) => TopProduct(
              productId: e.key,
              productName: names[e.key] ?? '',
              totalRevenue: e.value,
              totalUnits: unitsByProduct[e.key] ?? 0,
            ))
        .toList()
      ..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));

    return DashboardSummary(
      month: DateTime(month.year, month.month),
      isCurrentMonth: inMonth(today, month),
      sales: salesTotal,
      saleCount: saleCount,
      unitsSold: units,
      expenses: expenseTotal,
      expenseCount: expenseCount,
      previousMonthSales: previousTotal,
      todaySales: todayTotal,
      todaySaleCount: todayCount,
      todayExpenses: todayExpenseTotal,
      dailySales: daily,
      topProducts: top.take(topProductCount).toList(),
      monthPayments: PaymentSplit.fromTotals(monthByMethod, monthCountByMethod),
      todayPayments: PaymentSplit.fromTotals(todayByMethod, todayCountByMethod),
      profitLoss: ProfitLoss.compute(
          sales: sales,
          expenses: expenses,
          month: month,
          stockMoves: stockMoves),
    );
  }
}
