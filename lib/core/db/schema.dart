import 'package:sqlite3/common.dart';

/// The database's tables, as numbered steps. A database remembers the last
/// step it ran (user_version) and runs only the newer ones, each as one
/// transaction. Never change a step once it has shipped: add a new one.
abstract final class Schema {
  static const steps = <List<String>>[
    // 1: sales and their lines.
    [
      '''
      CREATE TABLE sales (
        id TEXT PRIMARY KEY,
        at INTEGER NOT NULL,           -- milliseconds since 1970 (UTC)
        total REAL NOT NULL,
        payment TEXT NOT NULL,
        discount REAL NOT NULL DEFAULT 0,
        customer_id TEXT,
        customer_name TEXT,
        served_by_id TEXT,
        served_by_name TEXT,
        return_of_id TEXT,
        return_note TEXT,
        charges TEXT,                  -- JSON list, or NULL
        points TEXT                    -- JSON map, or NULL
      )''',
      'CREATE INDEX sales_at ON sales (at)',
      'CREATE INDEX sales_customer ON sales (customer_id) '
          'WHERE customer_id IS NOT NULL',
      'CREATE INDEX sales_return_of ON sales (return_of_id) '
          'WHERE return_of_id IS NOT NULL',
      '''
      CREATE TABLE sale_items (
        sale_id TEXT NOT NULL REFERENCES sales (id) ON DELETE CASCADE,
        line INTEGER NOT NULL,
        product_id TEXT NOT NULL,
        product_name TEXT NOT NULL,
        price REAL NOT NULL,
        quantity REAL NOT NULL,
        total REAL NOT NULL,
        cost_price REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT '',
        per_unit REAL NOT NULL DEFAULT 1,
        PRIMARY KEY (sale_id, line)
      )''',
      'CREATE INDEX sale_items_product ON sale_items (product_id)',
    ],
    // 2: small facts about the database itself, such as what was already
    // moved over from Hive.
    [
      'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    ],
    // 3: boxes of plain maps (stock moves, invoices, customers, the day
    // book), see SqlBox.
    [
      '''
      CREATE TABLE records (
        box TEXT NOT NULL,
        key TEXT NOT NULL,
        value TEXT NOT NULL,           -- JSON
        PRIMARY KEY (box, key)
      ) WITHOUT ROWID''',
    ],
  ];

  static int get version => steps.length;

  static void upgrade(CommonDatabase db) {
    final from = db.userVersion;
    if (from > version) {
      throw StateError('This database is from a newer Trezora '
          '(version $from); update the app.');
    }
    for (var i = from; i < version; i++) {
      db.execute('BEGIN');
      try {
        for (final sql in steps[i]) {
          db.execute(sql);
        }
        db.userVersion = i + 1;
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    }
  }
}
