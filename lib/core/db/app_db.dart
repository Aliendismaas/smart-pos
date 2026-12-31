import 'dart:typed_data';

import 'package:sqlite3/common.dart';

import 'db_open.dart' if (dart.library.js_interop) 'db_open_web.dart';
import 'schema.dart';

/// The open business's SQLite database: the data that keeps growing
/// (sales first; more moves here step by step from Hive). Small settings
/// stay in Hive.
///
/// One file per business, `trezora.db` in the business's own folder, so
/// switching business switches database (see HiveDatabase.openBusiness).
/// SQLite answers straight away (no waiting), like Hive did, so callers
/// stay as they are.
abstract final class AppDb {
  static const fileName = 'trezora.db';

  /// Gets SQLite ready; once, before the first business opens. Instant on
  /// phones and computers; a browser loads web/sqlite3.wasm.
  static Future<void> load() => loadSqlite();

  /// Waits until everything written is safely stored (in a browser,
  /// writes reach IndexedDB a moment later).
  static Future<void> flush() => flushDatabases();

  /// Files for copies of a database, such as in backups.
  static String tempPath() => tempDatabasePath(fileName);
  static void writeFile(String path, Uint8List bytes) =>
      writeDatabaseFile(path, bytes);
  static Uint8List readFile(String path) => readDatabaseFile(path);
  static void deleteFile(String path) => deleteDatabaseFile(path);

  static CommonDatabase? _db;
  static String? _path;

  /// Where the open database lives; null when it is in memory.
  static String? get path => _path;

  static bool get isOpen => _db != null;

  /// Goes up whenever the data may have changed: a write, or another
  /// database opened. Remembered answers older than this are thrown away.
  static int get generation => _generation;
  static int _generation = 0;

  /// Called after every write.
  static void changed() => _generation++;

  /// The open database. Inside tests a database nobody opened starts empty
  /// in memory, so tests that never think about storage keep working.
  static CommonDatabase get db {
    final open = _db;
    if (open != null) return open;
    if (runningTests) {
      _generation++;
      return _db = _prepared(openDatabaseInMemory());
    }
    throw StateError('The database is not open yet.');
  }

  /// Opens the database in [folder] (made by the caller), closing any
  /// other first.
  static void openIn(String folder) {
    close();
    final path = '$folder/$fileName';
    _db = _prepared(openDatabaseFile(path), file: true);
    _path = path;
  }

  /// An empty database in memory (tests).
  static void openInMemory() {
    close();
    _db = _prepared(openDatabaseInMemory());
  }

  static void close() {
    _generation++;
    _db?.close();
    _db = null;
    _path = null;
  }

  static CommonDatabase _prepared(CommonDatabase db, {bool file = false}) {
    try {
      _setUp(db, file: file);
    } catch (_) {
      db.close();
      rethrow;
    }
    return db;
  }

  static void _setUp(CommonDatabase db, {required bool file}) {
    if (file && canUseWal) {
      // Faster writes, and readers never wait for a writer. NORMAL is
      // safe with WAL: a power cut can lose at most the last moment, never
      // break the file.
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('PRAGMA synchronous = NORMAL');
    }
    db.execute('PRAGMA foreign_keys = ON');
    Schema.upgrade(db);
  }

  /// Runs [body] as one transaction: all of it is saved, or none. Inside
  /// another transaction it simply joins it.
  static T transaction<T>(T Function(CommonDatabase db) body) {
    final d = db;
    if (!d.autocommit) return body(d);
    d.execute('BEGIN');
    try {
      final result = body(d);
      d.execute('COMMIT');
      return result;
    } catch (_) {
      d.execute('ROLLBACK');
      rethrow;
    } finally {
      changed();
    }
  }
}
