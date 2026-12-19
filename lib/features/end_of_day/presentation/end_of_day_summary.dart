import '../../accounts/money_account.dart';
import '../../customers/domain/customer.dart';
import '../../expenses/domain/entities/expense.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import '../../sales/presentation/dashboard_summary.dart';
import '../data/day_book.dart';

/// The selling side of one day: totals, payment methods and profit.
class EndOfDaySummary {
  final double netSales;
  final int orders;
  final int itemsSold;
  final double discounts;

  /// Delivery, packing and other extra charges, part of [netSales].
  final double charges;

  /// Cash, Mobile money, Card and Bank transfer always (even at zero),
  /// then anything else that was used.
  final List<PaymentSplit> payments;

  /// Profit on the items whose cost is known, or null when none is.
  final double? profit;

  /// Units sold without a cost price, left out of [profit].
  final int unitsWithoutCost;

  /// Money customers paid back towards credit that day, by method.
  final Map<String, double> debtPaid;

  /// Money given back on returns that day (positive), already taken off
  /// [netSales] and the payment methods.
  final double refunds;
  final int refundCount;

  /// The part of [refunds] paid out in cash (positive); already taken off
  /// [cashSales].
  final double cashRefunds;

  /// Expenses paid with cash from the drawer that day.
  final double drawerExpenses;
  final int drawerExpenseCount;

  /// Cash put into and taken from the drawer on the accounts page.
  final double movedIn;
  final double movedOut;

  const EndOfDaySummary({
    required this.netSales,
    required this.orders,
    required this.itemsSold,
    required this.discounts,
    this.charges = 0,
    required this.payments,
    required this.profit,
    required this.unitsWithoutCost,
    this.debtPaid = const {},
    this.refunds = 0,
    this.refundCount = 0,
    this.cashRefunds = 0,
    this.drawerExpenses = 0,
    this.drawerExpenseCount = 0,
    this.movedIn = 0,
    this.movedOut = 0,
  });

  static const methods = [
    PaymentSplit.cash,
    PaymentSplit.mobileMoney,
    'Card',
    'Bank transfer',
    SaleTransaction.payLater,
  ];

  double get cashSales => payments
      .firstWhere((p) => p.method == PaymentSplit.cash,
          orElse: () => const PaymentSplit(PaymentSplit.cash, 0, 0))
      .amount;

  /// Sold on credit (Pay later): counted in [netSales] but not collected.
  double get onCredit => payments
      .firstWhere((p) => p.method == SaleTransaction.payLater,
          orElse: () => const PaymentSplit(SaleTransaction.payLater, 0, 0))
      .amount;

  double get debtPaidTotal => debtPaid.values.fold(0, (sum, v) => sum + v);

  /// Credit paid back in cash; it goes into the drawer.
  double get debtPaidCash => debtPaid[PaymentSplit.cash] ?? 0;

  /// Cash that should be in the drawer for [record].
  double expectedCash(DayRecord record) =>
      record.openingFloat +
      cashSales +
      debtPaidCash +
      record.cashIn +
      movedIn -
      record.cashOut -
      movedOut -
      drawerExpenses;

  factory EndOfDaySummary.compute(
    List<SaleTransaction> sales,
    DateTime day, {
    List<DebtPayment> debtPayments = const [],
    List<Expense> expenses = const [],
    List<AccountEntry> moves = const [],
  }) {
    bool sameDay(DateTime d) =>
        d.year == day.year && d.month == day.month && d.day == day.day;
    final debtPaid = <String, double>{};
    for (final p in debtPayments) {
      if (!sameDay(p.time)) continue;
      final method = PaymentSplit.normalize(p.method);
      debtPaid[method] = (debtPaid[method] ?? 0) + p.amount;
    }
    var drawerExpenses = 0.0;
    var drawerExpenseCount = 0;
    for (final e in expenses) {
      if (!e.fromDrawer || !sameDay(e.dateTime)) continue;
      drawerExpenses += e.amount;
      drawerExpenseCount++;
    }

    var movedIn = 0.0, movedOut = 0.0;
    for (final m in moves) {
      if (!sameDay(m.time)) continue;
      final change = m.changeOf(MoneyAccount.cashId);
      change > 0 ? movedIn += change : movedOut -= change;
    }

    var net = 0.0, discounts = 0.0, charges = 0.0, profit = 0.0, refunds = 0.0;
    var cashRefunds = 0.0;
    var orders = 0, items = 0, missing = 0, refundCount = 0;
    var anyCost = false;
    final amounts = <String, double>{};
    final counts = <String, int>{};

    for (final sale in sales) {
      final d = sale.dateTime;
      if (d.year != day.year || d.month != day.month || d.day != day.day) {
        continue;
      }
      net += sale.totalAmount;
      discounts += sale.discountAmount;
      charges += sale.chargesTotal;
      final method = PaymentSplit.normalize(sale.paymentMethod);
      amounts[method] = (amounts[method] ?? 0) + sale.totalAmount;
      // A cash refund comes out of the drawer through the Cash total.
      if (sale.isReturn) {
        refunds -= sale.totalAmount;
        refundCount++;
        if (method == PaymentSplit.cash) cashRefunds -= sale.totalAmount;
      } else {
        orders++;
        counts[method] = (counts[method] ?? 0) + 1;
      }

      // Line totals are before the discount; scale them to what was paid.
      final lines = sale.items.fold<double>(0, (sum, i) => sum + i.total);
      final paidRatio = lines != 0 ? sale.itemsPaid / lines : 1.0;
      for (final item in sale.items) {
        items += item.count;
        if (item.costPrice > 0) {
          anyCost = true;
          profit += item.total * paidRatio - item.costPrice * item.quantity;
        } else {
          missing += item.count;
        }
      }
    }

    final others = amounts.keys.where((m) => !methods.contains(m)).toList()
      ..sort((a, b) => amounts[b]!.compareTo(amounts[a]!));
    return EndOfDaySummary(
      netSales: net,
      orders: orders,
      itemsSold: items,
      discounts: discounts,
      charges: charges,
      payments: [
        for (final m in [...methods, ...others])
          PaymentSplit(m, amounts[m] ?? 0, counts[m] ?? 0),
      ],
      // Charges have no recorded cost, so all of it counts.
      profit: anyCost ? profit + charges : null,
      unitsWithoutCost: missing,
      debtPaid: debtPaid,
      refunds: refunds,
      refundCount: refundCount,
      cashRefunds: cashRefunds,
      drawerExpenses: drawerExpenses,
      drawerExpenseCount: drawerExpenseCount,
      movedIn: movedIn,
      movedOut: movedOut,
    );
  }
}
