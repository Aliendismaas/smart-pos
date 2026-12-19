import '../expenses/domain/entities/expense.dart';
import '../inventory/domain/stock_move.dart';
import '../sales/domain/entities/sale_transaction.dart';

/// One expense type's share of a month.
class ExpenseShare {
  final String type;
  final double amount;
  final int count;

  const ExpenseShare(this.type, this.amount, this.count);
}

/// Profit and loss for one month.
///
/// Sales are counted when made, including Pay later sales not yet paid.
/// Cost of items sold uses the cost price saved on each sale line; lines
/// without one are left out and reported in [unitsWithoutCost].
class ProfitLoss {
  final DateTime month;
  final double sales;
  final int bills;
  final double costOfItems;
  final double expenses;
  final int expenseCount;

  /// Expenses by type, largest first.
  final List<ExpenseShare> byType;

  /// Sold on credit and counted in [sales].
  final double onCredit;

  final int unitsWithoutCost;

  /// What the lines without a cost price sold for (after discounts).
  final double salesWithoutCost;

  /// Cost of stock damaged, expired, lost or used by the shop.
  final double writeOffs;

  /// Money given back on returns (positive), already taken off [sales].
  final double returns;

  const ProfitLoss({
    required this.month,
    required this.sales,
    required this.bills,
    required this.costOfItems,
    required this.expenses,
    required this.expenseCount,
    required this.byType,
    required this.onCredit,
    required this.unitsWithoutCost,
    required this.salesWithoutCost,
    this.writeOffs = 0,
    this.returns = 0,
  });

  double get grossProfit => sales - costOfItems;

  double get netProfit => grossProfit - expenses - writeOffs;

  /// Net profit as a share of sales, or null without sales.
  double? get margin => sales > 0 ? netProfit / sales : null;

  static bool _inMonth(DateTime d, DateTime month) =>
      d.year == month.year && d.month == month.month;

  factory ProfitLoss.compute({
    required List<SaleTransaction> sales,
    required List<Expense> expenses,
    required DateTime month,
    List<StockMove> stockMoves = const [],
  }) {
    var total = 0.0, cost = 0.0, credit = 0.0, uncostedSales = 0.0;
    var returned = 0.0;
    var bills = 0, uncosted = 0;
    for (final sale in sales) {
      if (!_inMonth(sale.dateTime, month)) continue;
      total += sale.totalAmount;
      // Returns come off sales and cost; they aren't bills.
      if (sale.isReturn) {
        returned -= sale.totalAmount;
      } else {
        bills++;
      }
      if (sale.isPayLater) credit += sale.totalAmount;
      // Line totals are before the discount; scale them to what was paid.
      final lines = sale.items.fold<double>(0, (sum, i) => sum + i.total);
      final paidRatio = lines != 0 ? sale.itemsPaid / lines : 1.0;
      for (final item in sale.items) {
        if (item.costPrice > 0) {
          cost += item.costPrice * item.quantity;
        } else {
          uncosted += item.count;
          uncostedSales += item.total * paidRatio;
        }
      }
    }

    var spent = 0.0;
    var count = 0;
    final amounts = <String, double>{};
    final counts = <String, int>{};
    for (final e in expenses) {
      if (!_inMonth(e.dateTime, month)) continue;
      spent += e.amount;
      count++;
      final type = e.category.trim().isEmpty ? 'Other' : e.category.trim();
      amounts[type] = (amounts[type] ?? 0) + e.amount;
      counts[type] = (counts[type] ?? 0) + 1;
    }
    final byType = [
      for (final t in amounts.keys) ExpenseShare(t, amounts[t]!, counts[t]!),
    ]..sort((a, b) => b.amount.compareTo(a.amount));

    var writeOffs = 0.0;
    for (final m in stockMoves) {
      if (m.kind.isWriteOff && _inMonth(m.time, month)) writeOffs += m.value;
    }

    return ProfitLoss(
      month: DateTime(month.year, month.month),
      writeOffs: writeOffs,
      returns: returned,
      sales: total,
      bills: bills,
      costOfItems: cost,
      expenses: spent,
      expenseCount: count,
      byType: byType,
      onCredit: credit,
      unitsWithoutCost: uncosted,
      salesWithoutCost: uncostedSales,
    );
  }
}
