import 'entities/sale_transaction.dart';

/// A sale as money: when, how it was paid, how much (negative for a return).
typedef SaleMoney = ({
  DateTime at,
  String payment,
  double total,
  bool isReturn,
});

/// The questions screens ask about sales, so nothing has to hold every sale
/// in memory. Answers are oldest first and must not be changed.
///
/// On phones and computers they come from SQLite ([SqliteSales]); in a
/// browser, and in tests, from a plain list ([ListSales]).
abstract class SalesQueries {
  const SalesQueries();

  /// Every sale. Slow with years of sales: only for exports, backups and
  /// the Sales tab's "All time".
  List<SaleTransaction> all();

  /// From [from] up to, not including, [to].
  List<SaleTransaction> between(DateTime from, DateTime to);

  List<SaleTransaction> since(DateTime from);

  /// The calendar month [month] is in.
  List<SaleTransaction> month(DateTime month) => between(
      DateTime(month.year, month.month), DateTime(month.year, month.month + 1));

  /// The calendar day [day] is in.
  List<SaleTransaction> day(DateTime day) => between(
      DateTime(day.year, day.month, day.day),
      DateTime(day.year, day.month, day.day + 1));

  /// The newest [n].
  List<SaleTransaction> latest(int n);

  /// Every sale with a customer: all customer accounts need.
  List<SaleTransaction> withCustomer();

  List<SaleTransaction> ofCustomer(String id);

  /// Sales that gave or used loyalty points (with a customer).
  List<SaleTransaction> withPoints();

  /// Sales with any of [productIds] on them, with all their lines.
  List<SaleTransaction> withProducts(Set<String> productIds);

  List<SaleTransaction> withProduct(String productId) =>
      withProducts({productId});

  /// Sales with something on them whose name contains [query].
  List<SaleTransaction> withProductNamed(String query);

  /// The returns made on the sale [id].
  List<SaleTransaction> returnsOf(String id);

  SaleTransaction? byId(String id);

  /// When, how and how much, for every sale; for money accounts.
  List<SaleMoney> money();

  /// How many sales there are from [from] up to, not including, [to].
  int countIn(DateTime from, DateTime to) => between(from, to).length;

  /// How many sales match [query] (see [matchesSearch]).
  int countMatching(String query);

  int get count;

  bool get isEmpty;

  /// The Sales tab's search: receipt number, customer, who served it, or
  /// the name of something on it.
  static bool matchesSearch(SaleTransaction sale, String query) {
    final q = query.trim().toLowerCase().replaceFirst('#', '');
    if (q.isEmpty) return true;
    if (sale.receiptNumber.toLowerCase().contains(q)) return true;
    if ((sale.customerName ?? '').toLowerCase().contains(q)) return true;
    if ((sale.servedByName ?? '').toLowerCase().contains(q)) return true;
    return sale.items.any((i) => i.productName.toLowerCase().contains(q));
  }
}

/// [SalesQueries] over a list, read fresh each time from [source].
class ListSales extends SalesQueries {
  final Iterable<SaleTransaction> Function() source;

  const ListSales(this.source);

  static List<SaleTransaction> _none() => const [];

  /// No sales at all.
  static const empty = ListSales(_none);

  List<SaleTransaction> _where(bool Function(SaleTransaction s) test) =>
      List.unmodifiable(source().where(test).toList()
        ..sort((a, b) => a.dateTime.compareTo(b.dateTime)));

  @override
  List<SaleTransaction> all() => _where((_) => true);

  @override
  List<SaleTransaction> between(DateTime from, DateTime to) => _where(
      (s) => !s.dateTime.isBefore(from) && s.dateTime.isBefore(to));

  @override
  List<SaleTransaction> since(DateTime from) =>
      _where((s) => !s.dateTime.isBefore(from));

  @override
  List<SaleTransaction> latest(int n) {
    final list = all();
    return list.length <= n ? list : list.sublist(list.length - n);
  }

  @override
  List<SaleTransaction> withCustomer() => _where((s) => s.customerId != null);

  @override
  List<SaleTransaction> ofCustomer(String id) =>
      _where((s) => s.customerId == id);

  @override
  List<SaleTransaction> withPoints() =>
      _where((s) => s.points != null && s.customerId != null);

  @override
  List<SaleTransaction> withProducts(Set<String> productIds) =>
      productIds.isEmpty
          ? const []
          : _where(
              (s) => s.items.any((i) => productIds.contains(i.productId)));

  @override
  List<SaleTransaction> withProductNamed(String query) {
    final q = query.trim().toLowerCase();
    return _where((s) =>
        s.items.any((i) => i.productName.toLowerCase().contains(q)));
  }

  @override
  List<SaleTransaction> returnsOf(String id) =>
      _where((s) => s.returnOfId == id);

  @override
  SaleTransaction? byId(String id) =>
      source().where((s) => s.id == id).firstOrNull;

  @override
  List<SaleMoney> money() => [
        for (final s in all())
          (
            at: s.dateTime,
            payment: s.paymentMethod,
            total: s.totalAmount,
            isReturn: s.isReturn,
          ),
      ];

  @override
  int countMatching(String query) =>
      source().where((s) => SalesQueries.matchesSearch(s, query)).length;

  @override
  int get count => source().length;

  @override
  bool get isEmpty => source().isEmpty;
}
