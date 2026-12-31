import 'dart:convert';

import 'package:sqlite3/common.dart';

import '../../features/sales/data/models/sale_item_model.dart';
import '../../features/sales/data/models/sale_transaction_model.dart';
import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../features/sales/domain/sales_queries.dart';
import 'app_db.dart';

/// Sales in SQLite: one row per sale in `sales`, one per line in
/// `sale_items`. Reads give the same SaleTransactionModel Hive gave.
abstract final class SaleTable {
  static CommonDatabase get _db => AppDb.db;

  /// Saves [sale], replacing one with the same id.
  static void put(SaleTransaction sale) => putAll([sale]);

  static void putAll(Iterable<SaleTransaction> sales) {
    AppDb.transaction((db) {
      final sale = db.prepare('''
        INSERT OR REPLACE INTO sales (id, at, total, payment, discount,
          customer_id, customer_name, served_by_id, served_by_name,
          return_of_id, return_note, charges, points)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)''');
      final clear = db.prepare('DELETE FROM sale_items WHERE sale_id = ?');
      final line = db.prepare('''
        INSERT INTO sale_items (sale_id, line, product_id, product_name,
          price, quantity, total, cost_price, unit, per_unit)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)''');
      try {
        for (final s in sales) {
          sale.execute([
            s.id,
            s.dateTime.millisecondsSinceEpoch,
            s.totalAmount,
            s.paymentMethod,
            s.discountAmount,
            s.customerId,
            s.customerName,
            s.servedById,
            s.servedByName,
            s.returnOfId,
            s.returnNote,
            s.charges.isEmpty
                ? null
                : jsonEncode([for (final c in s.charges) c.toMap()]),
            s.points == null ? null : jsonEncode(s.points!.toMap()),
          ]);
          clear.execute([s.id]);
          var n = 0;
          for (final i in s.items) {
            line.execute([
              s.id,
              n++,
              i.productId,
              i.productName,
              i.price,
              i.quantity,
              i.total,
              i.costPrice,
              i.unit,
              i.perUnit,
            ]);
          }
        }
      } finally {
        sale.close();
        clear.close();
        line.close();
      }
    });
  }

  static int get count => _memo('count', () =>
      _db.select('SELECT count(*) AS n FROM sales').first['n'] as int);

  static bool get isEmpty => _memo('empty',
      () => _db.select('SELECT 1 FROM sales LIMIT 1').isEmpty);

  static SaleTransactionModel? byId(String id) {
    final list = _memo('id:$id', () => _read('WHERE s.id = ?', [id]));
    return list.isEmpty ? null : list.first;
  }

  /// Every sale, oldest first. Slow with years of sales: only for exports
  /// and backups, and the Sales tab's "All time".
  static List<SaleTransactionModel> all() =>
      _memo('all', () => _read('', const []));

  /// Sales from [from] up to, not including, [to]; oldest first.
  static List<SaleTransactionModel> between(DateTime from, DateTime to) {
    final a = from.millisecondsSinceEpoch, b = to.millisecondsSinceEpoch;
    return _memo('between:$a:$b',
        () => _read('WHERE s.at >= ? AND s.at < ?', [a, b]));
  }

  static int countBetween(DateTime from, DateTime to) {
    final a = from.millisecondsSinceEpoch, b = to.millisecondsSinceEpoch;
    return _memo(
        'countBetween:$a:$b',
        () => _db.select(
            'SELECT count(*) AS n FROM sales WHERE at >= ? AND at < ?',
            [a, b]).first['n'] as int);
  }

  /// Sales from [from] on; oldest first.
  static List<SaleTransactionModel> since(DateTime from) {
    final a = from.millisecondsSinceEpoch;
    return _memo('since:$a', () => _read('WHERE s.at >= ?', [a]));
  }

  /// The calendar month [month] is in.
  static List<SaleTransactionModel> month(DateTime month) =>
      between(DateTime(month.year, month.month),
          DateTime(month.year, month.month + 1));

  /// The newest [n] sales, oldest first (like the others).
  static List<SaleTransactionModel> latest(int n) => _memo(
      'latest:$n',
      () => _read(
          'WHERE s.id IN (SELECT id FROM sales ORDER BY at DESC, id DESC '
          'LIMIT ?)',
          [n]));

  /// Every sale with a customer: all a customer account needs.
  static List<SaleTransactionModel> withCustomer() => _memo('customers',
      () => _read('WHERE s.customer_id IS NOT NULL', const []));

  /// One customer's sales.
  static List<SaleTransactionModel> ofCustomer(String id) => _memo(
      'customer:$id', () => _read('WHERE s.customer_id = ?', [id]));

  /// Sales that gave or used loyalty points.
  static List<SaleTransactionModel> withPoints() => _memo('points',
      () => _read('WHERE s.points IS NOT NULL AND s.customer_id IS NOT NULL',
          const []));

  /// Sales with [productId] on them (all their lines come along).
  static List<SaleTransactionModel> withProduct(String productId) =>
      withProducts({productId});

  static List<SaleTransactionModel> withProducts(Set<String> productIds) {
    if (productIds.isEmpty) return const [];
    final ids = productIds.toList()..sort();
    return _memo(
        'products:${ids.join(',')}',
        () => _read(
            'WHERE s.id IN (SELECT sale_id FROM sale_items WHERE product_id '
            'IN (${List.filled(ids.length, '?').join(',')}))',
            ids));
  }

  /// Sales with something on them whose name contains [query].
  static List<SaleTransaction> withProductNamed(String query) {
    final q = query.trim().toLowerCase();
    return _memo(
        'named:$q',
        () => _read(
            "WHERE s.id IN (SELECT sale_id FROM sale_items WHERE "
            "lower(product_name) LIKE ? ESCAPE '\\')",
            [_like(q)]));
  }

  static String _like(String q) =>
      '%${q.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';

  /// The returns made on the sale [id].
  static List<SaleTransactionModel> returnsOf(String id) => _memo(
      'returns:$id', () => _read('WHERE s.return_of_id = ?', [id]));

  /// When, how and how much, for every sale: what money accounts need,
  /// without the lines. Oldest first.
  static List<SaleMoney> money() => _memo(
      'money',
      () => List.unmodifiable([
            for (final r in _db.select('SELECT at, payment, total, '
                'return_of_id IS NOT NULL AS ret FROM sales ORDER BY at, id'))
              (
                at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
                payment: r['payment'] as String,
                total: (r['total'] as num).toDouble(),
                isReturn: r['ret'] == 1,
              ),
          ]));

  /// How many sales match [query] the way the Sales tab searches: receipt
  /// number, customer, who served, or a product on it.
  static int countMatching(String query) {
    final q = query.trim().toLowerCase().replaceFirst('#', '');
    if (q.isEmpty) return count;
    final like = _like(q);
    return _memo(
        'match:$q',
        () => _db.select(r"""
          SELECT count(*) AS n FROM sales s
          WHERE lower(substr(replace(s.id, '-', ''), 1, 8)) LIKE ?1 ESCAPE '\'
             OR lower(coalesce(s.customer_name, '')) LIKE ?1 ESCAPE '\'
             OR lower(coalesce(s.served_by_name, '')) LIKE ?1 ESCAPE '\'
             OR EXISTS (SELECT 1 FROM sale_items i WHERE i.sale_id = s.id
                AND lower(i.product_name) LIKE ?1 ESCAPE '\')""",
            [like]).first['n'] as int);
  }

  static void delete(String id) {
    _db.execute('DELETE FROM sales WHERE id = ?', [id]);
    AppDb.changed();
  }

  static void clear() {
    _db.execute('DELETE FROM sales');
    AppDb.changed();
  }

  // Answers are remembered until the data changes (see AppDb.generation),
  // so screens can ask while building. Only a few are kept.
  static final _cache = <String, Object?>{};
  static int _cacheGeneration = -1;

  static T _memo<T>(String key, T Function() read) {
    if (_cacheGeneration != AppDb.generation) {
      _cache.clear();
      _cacheGeneration = AppDb.generation;
    }
    if (_cache.containsKey(key)) {
      // Most recently used last.
      final value = _cache.remove(key) as T;
      _cache[key] = value;
      return value;
    }
    final value = read();
    _cache[key] = value;
    if (_cache.length > 24) _cache.remove(_cache.keys.first);
    return value;
  }

  /// Sales matching [where] (on `sales s`) with their lines, in two
  /// queries: the sales, then all their lines in one go.
  static List<SaleTransactionModel> _read(String where, List<Object?> args) {
    final rows = _db.select(
        'SELECT * FROM sales s $where ORDER BY s.at, s.id', args);
    if (rows.isEmpty) return const [];
    final lines = <String, List<SaleItemModel>>{};
    final items = _db.select('''
      SELECT i.* FROM sale_items i JOIN sales s ON s.id = i.sale_id
      $where ORDER BY i.sale_id, i.line''', args);
    for (final r in items) {
      (lines[r['sale_id'] as String] ??= []).add(SaleItemModel(
        productId: r['product_id'] as String,
        productName: r['product_name'] as String,
        price: (r['price'] as num).toDouble(),
        quantity: (r['quantity'] as num).toDouble(),
        total: (r['total'] as num).toDouble(),
        costPrice: (r['cost_price'] as num).toDouble(),
        unit: r['unit'] as String,
        perUnit: (r['per_unit'] as num).toDouble(),
      ));
    }
    // Shared between callers (remembered), so nobody may change it.
    return List.unmodifiable([
      for (final r in rows)
        SaleTransactionModel(
          id: r['id'] as String,
          dateTime:
              DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
          itemModels: lines[r['id']] ?? const [],
          totalAmount: (r['total'] as num).toDouble(),
          paymentMethod: r['payment'] as String,
          discountAmount: (r['discount'] as num).toDouble(),
          customerId: r['customer_id'] as String?,
          customerName: r['customer_name'] as String?,
          servedById: r['served_by_id'] as String?,
          servedByName: r['served_by_name'] as String?,
          returnOfId: r['return_of_id'] as String?,
          returnNote: r['return_note'] as String?,
          chargeMaps: r['charges'] == null
              ? const []
              : (jsonDecode(r['charges'] as String) as List).cast<Map>(),
          pointsMap: r['points'] == null
              ? null
              : jsonDecode(r['points'] as String) as Map,
        ),
    ]);
  }
}
