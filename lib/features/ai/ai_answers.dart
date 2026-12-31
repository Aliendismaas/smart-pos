import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../customers/domain/customer.dart';
import '../expenses/domain/entities/expense.dart';
import '../inventory/domain/stock_move.dart';
import '../product/domain/entities/product.dart';
import '../profit_loss/profit_loss.dart';
import '../sales/presentation/dashboard_summary.dart';
import '../sales/domain/sales_queries.dart';

/// What Trezora AI can answer on the device, from the shop's own data.
/// Other questions need the server (see [AiChat]).
enum AiTopic {
  owes(AppIcons.userCheck),
  low(AppIcons.boxes),
  best(AppIcons.star),
  profit(AppIcons.wallet),
  bill(AppIcons.receipt);

  final IconData icon;
  const AiTopic(this.icon);

  /// The question as it is offered.
  String get question => switch (this) {
        owes => tr('Who owes me money?'),
        low => tr("What's running low?"),
        best => tr('Best sellers this month'),
        profit => tr('Profit this month?'),
        bill => tr('How do I make a bill?'),
      };

  /// Shown while the answer is worked out.
  String get working => switch (this) {
        owes => tr('Checking who owes what…'),
        low => tr('Looking at your stock…'),
        best => tr("Adding up this month's sales…"),
        profit => tr("Working out this month's profit…"),
        bill => tr('Finding the steps…'),
      };

  /// The topic a typed question is about, in English or Swahili; null when
  /// it isn't one of these.
  static AiTopic? match(String question) {
    final q = ' ${question.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')} ';
    bool has(List<String> words) => words.any(q.contains);
    if (has([' bill', ' receipt', 'risiti', ' bili', 'make a sale',
          'kuuza', 'how do i sell', 'new sale'])) {
      return bill;
    }
    if (has([' owe', 'debt', ' credit', ' deni', 'madeni', 'daiwa',
          'pay later'])) {
      return owes;
    }
    if (has([' profit', ' margin', ' loss', ' faida', 'hasara',
          ' earn'])) {
      return profit;
    }
    if (has(['best sell', 'top sell', 'sells most', 'sold most', 'popular',
          'inayouzwa', 'zinazouzwa', 'best seller', 'top product'])) {
      return best;
    }
    if (has(['running low', ' low ', 'out of stock', 'restock', 'kuisha',
          'zinaisha', 'imeisha', 'stock', 'stoku'])) {
      return low;
    }
    return null;
  }
}

/// One line of an answer: a customer, a product, a step.
class AiRow {
  final String title;
  final String subtitle;
  final String value;

  /// Money owed or nothing left: shown in red.
  final bool warn;

  /// Opens this customer or product.
  final String? route;

  const AiRow(this.title,
      {this.subtitle = '', this.value = '', this.warn = false, this.route});
}

class AiAnswer {
  /// The question answered on this device; null for the server's answers.
  final AiTopic? topic;
  final String text;
  final List<AiRow> rows;

  /// Numbered rows instead of a list (steps).
  final bool steps;

  /// A link to the page with everything.
  final String? moreLabel;
  final String? moreRoute;

  /// What to ask next, from the server.
  final List<String> suggestions;

  const AiAnswer({
    this.topic,
    required this.text,
    this.rows = const [],
    this.steps = false,
    this.moreLabel,
    this.moreRoute,
    this.suggestions = const [],
  });

  /// What to ask next on this device: the other questions.
  List<AiTopic> get followUps => topic == null
      ? const []
      : AiTopic.values.where((t) => t != topic && t != AiTopic.bill).toList();
}

/// The shop's data an answer is worked out from.
class AiShopData {
  final List<Customer> customers;
  final List<DebtPayment> payments;
  final SalesQueries sales;
  final List<Expense> expenses;
  final List<StockMove> moves;
  final List<Product> products;
  final DateTime now;

  /// On a computer the steps for a bill differ.
  final bool onComputer;

  const AiShopData({
    required this.customers,
    required this.payments,
    required this.sales,
    required this.expenses,
    required this.moves,
    required this.products,
    required this.now,
    this.onComputer = false,
  });
}

/// Works out answers from [AiShopData]. Only lists the first few; the
/// page linked under the answer has the rest.
abstract final class AiAnswers {
  static const shown = 5;

  static AiAnswer answer(AiTopic topic, AiShopData d) => switch (topic) {
        AiTopic.owes => _owes(d),
        AiTopic.low => _low(d),
        AiTopic.best => _best(d),
        AiTopic.profit => _profit(d),
        AiTopic.bill => _bill(d),
      };

  static AiAnswer _owes(AiShopData d) {
    final owing = CustomerAccount.build(
            d.customers, d.payments, d.sales.withCustomer())
        .values
        .where((a) => a.balance >= 0.5)
        .toList()
      ..sort((a, b) => b.balance.compareTo(a.balance));
    if (owing.isEmpty) {
      return AiAnswer(
        topic: AiTopic.owes,
        text: tr('Nobody owes you money right now. All credit has been paid '
            'back.'),
      );
    }
    final total = owing.fold<double>(0, (s, a) => s + a.balance);
    return AiAnswer(
      topic: AiTopic.owes,
      text: trn(
          owing.length,
          '{n} customer owes you {amount} in total.',
          '{n} customers owe you {amount} in total.',
          {'amount': formatTzs(total)}),
      rows: [
        for (final a in owing.take(shown))
          AiRow(
            a.customer.name,
            subtitle: switch (a.owingSince) {
              final since? => tr('Owing since {date}',
                  {'date': DateFormat('d MMM').format(since)}),
              null => a.customer.phone,
            },
            value: formatTzs(a.balance),
            warn: true,
            route: '/customers/${a.customer.id}',
          ),
      ],
      moreLabel: tr('See all customers'),
      moreRoute: '/customers',
    );
  }

  static AiAnswer _low(AiShopData d) {
    final out = d.products.where((p) => p.isOutOfStock).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final low = d.products.where((p) => p.isLowStock).toList()
      ..sort((a, b) => a.stock.compareTo(b.stock));
    if (out.isEmpty && low.isEmpty) {
      return AiAnswer(
        topic: AiTopic.low,
        text: tr('Stock is healthy: nothing is running low.'),
      );
    }
    final parts = [
      if (out.isNotEmpty)
        trn(out.length, '{n} product is out of stock',
            '{n} products are out of stock'),
      if (low.isNotEmpty)
        trn(low.length, '{n} product is running low',
            '{n} products are running low'),
    ];
    return AiAnswer(
      topic: AiTopic.low,
      text: '${parts.join(' ${tr('and')} ')}.',
      rows: [
        for (final p in [...out, ...low].take(shown))
          AiRow(
            p.name,
            subtitle: p.isOutOfStock
                ? tr('Out of stock')
                : tr('Alert at {n}', {'n': plainQty(p.alertLevel)}),
            value: tr('{n} left', {'n': plainQty(p.stock)}),
            warn: p.isOutOfStock,
            route: '/products/view/${p.id}',
          ),
      ],
      moreLabel: tr('Open stock alerts'),
      moreRoute: '/inventory/alerts',
    );
  }

  static AiAnswer _best(AiShopData d) {
    final month = DateTime(d.now.year, d.now.month);
    final top = DashboardSummary.compute(
            // The month and the one before, as the dashboard compares.
            sales: d.sales.between(DateTime(month.year, month.month - 1),
                DateTime(month.year, month.month + 1)),
            expenses: const [],
            month: month,
            now: d.now,
            topProductCount: shown)
        .topProducts;
    if (top.isEmpty) {
      return AiAnswer(
        topic: AiTopic.best,
        text: tr('Nothing has been sold yet this month.'),
      );
    }
    return AiAnswer(
      topic: AiTopic.best,
      text: tr('{name} is your best seller in {month}, with {amount}.', {
        'name': top.first.productName,
        'month': DateFormat('MMMM').format(month),
        'amount': formatTzs(top.first.totalRevenue),
      }),
      rows: [
        for (final t in top)
          AiRow(
            t.productName,
            subtitle: tr('{n} sold', {'n': plainQty(t.totalUnits)}),
            value: formatTzs(t.totalRevenue),
            route: d.products.any((p) => p.id == t.productId)
                ? '/products/view/${t.productId}'
                : null,
          ),
      ],
      moreLabel: tr('Open reports'),
      moreRoute: '/dashboard',
    );
  }

  static AiAnswer _profit(AiShopData d) {
    final month = DateTime(d.now.year, d.now.month);
    final pl = ProfitLoss.compute(
        sales: d.sales.month(month),
        expenses: d.expenses,
        month: month,
        stockMoves: d.moves);
    final name = DateFormat('MMMM').format(month);
    if (pl.sales.abs() < 0.5 && pl.expenses < 0.5) {
      return AiAnswer(
        topic: AiTopic.profit,
        text: tr('No sales or expenses in {month} yet.', {'month': name}),
      );
    }
    final net = pl.netProfit;
    final margin = pl.margin;
    return AiAnswer(
      topic: AiTopic.profit,
      text: net < -0.5
          ? tr('{month} is at a loss of {amount} so far.',
              {'month': name, 'amount': formatTzs(-net)})
          : margin == null
              ? tr('Your profit in {month} so far is {amount}.',
                  {'month': name, 'amount': formatTzs(net)})
              : tr('Your profit in {month} so far is {amount}, {margin}% of '
                  'sales.', {
                  'month': name,
                  'amount': formatTzs(net),
                  'margin': (margin * 100).toStringAsFixed(0),
                }),
      rows: [
        AiRow(tr('Sales'), value: formatTzs(pl.sales)),
        AiRow(tr('Cost of items sold'), value: '−${formatTzs(pl.costOfItems)}'),
        AiRow(tr('Expenses'), value: '−${formatTzs(pl.expenses)}'),
        if (pl.writeOffs >= 0.5)
          AiRow(tr('Stock written off'), value: '−${formatTzs(pl.writeOffs)}'),
        AiRow(net < -0.5 ? tr('Net loss') : tr('Net profit'),
            value: formatTzs(net.abs()), warn: net < -0.5),
      ],
      moreLabel: tr('Open profit & loss'),
      moreRoute: '/profit-loss',
    );
  }

  static AiAnswer _bill(AiShopData d) => AiAnswer(
        topic: AiTopic.bill,
        text: tr('A bill takes three steps:'),
        steps: true,
        rows: d.onComputer
            ? [
                AiRow(tr('Click New sale at the top of the menu, or press '
                    'Ctrl+N.')),
                AiRow(tr('Scan the barcodes, or type a product name and press '
                    'Enter.')),
                AiRow(tr('Choose how the customer pays and click Save. The '
                    'receipt can be printed or sent on WhatsApp.')),
              ]
            : [
                AiRow(tr('Tap the round button in the middle of the bottom '
                    'bar.')),
                AiRow(tr('Scan the barcodes, or search for products and add '
                    'them.')),
                AiRow(tr('Open the cart, choose how the customer pays and tap '
                    'Save. The receipt can be printed or sent on WhatsApp.')),
              ],
        moreLabel: tr('Start a sale'),
        moreRoute: '/scan',
      );
}
