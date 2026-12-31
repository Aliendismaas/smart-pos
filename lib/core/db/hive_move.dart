import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../../features/sales/data/models/sale_transaction_model.dart';
import 'app_db.dart';
import 'sale_table.dart';
import 'sql_box.dart';

/// Moves a business's data from Hive into SQLite the first time the new
/// app opens it. The Hive files stay as they were, as a safety copy; once a
/// kind of data is moved (noted in `meta`) the app only uses SQLite for it.
abstract final class HiveMove {
  static const salesKey = 'moved_sales';

  /// Where it is noted that the box [name] was moved.
  static String boxKey(String name) => 'moved_$name';

  static bool moved(String key) =>
      AppDb.db.select('SELECT 1 FROM meta WHERE key = ?', [key]).isNotEmpty;

  static void _mark(String key, int count) => AppDb.db.execute(
      'INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)',
      [key, '$count ${DateTime.now().toIso8601String()}']);

  /// Copies the sales in [hive] into SQLite, all or nothing. Sales already
  /// in SQLite with the same id are kept (they can only be the same sale).
  /// Returns how many were copied, or null when this was done before.
  static int? sales(Box<SaleTransactionModel> hive) {
    if (moved(salesKey)) return null;
    final list = hive.values.toList();
    AppDb.transaction((db) {
      Set<String> ids() => {
            for (final r in db.select('SELECT id FROM sales'))
              r['id'] as String,
          };
      final have = ids();
      SaleTable.putAll(list.where((s) => !have.contains(s.id)));
      // Every sale must have arrived before Hive stops being used.
      final now = ids();
      final missing = list.where((s) => !now.contains(s.id));
      if (missing.isNotEmpty) {
        throw StateError('${missing.length} sales did not copy over.');
      }
      _mark(salesKey, list.length);
    });
    if (list.isNotEmpty) debugPrint('Moved ${list.length} sales to SQLite.');
    return list.length;
  }

  /// Copies the Hive box [hive] of plain maps into the SqlBox [name], all
  /// or nothing. Returns how many, or null when this was done before.
  static int? box(String name, Box hive) {
    final key = boxKey(name);
    if (moved(key)) return null;
    final count = AppDb.transaction((_) {
      final n = SqlBox.copyFromHive(name, hive);
      _mark(key, n);
      return n;
    });
    if (count > 0) debugPrint('Moved $count records of $name to SQLite.');
    return count;
  }
}
