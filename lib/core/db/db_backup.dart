import 'dart:typed_data';

import 'app_db.dart';
import 'db_open.dart' if (dart.library.js_interop) 'db_open_web.dart';
import 'schema.dart';
import 'sql_box.dart';

/// The open database inside a backup file: copied out whole, and put back
/// whole.
abstract final class DbBackup {
  /// The whole database as it is at this moment, as one file.
  static Uint8List snapshot() {
    final path = AppDb.tempPath();
    try {
      AppDb.db.execute('VACUUM INTO ?', [path]);
      return AppDb.readFile(path);
    } finally {
      AppDb.deleteFile(path);
    }
  }

  /// Checks that [bytes] is a Trezora database this app can read, and
  /// brings a copy of it up to date, ready for [restore]. Throws
  /// [FormatException] if it is damaged, [StateError] if it is from a newer
  /// app. Changes nothing on this phone.
  static DbCopy prepare(Uint8List bytes) {
    final copy = DbCopy._(AppDb.tempPath());
    try {
      AppDb.writeFile(copy.path, bytes);
      final db = openDatabaseFile(copy.path);
      try {
        final check = db.select('PRAGMA quick_check');
        if (check.length != 1 || check.first.values.first != 'ok') {
          throw const FormatException('The database is damaged.');
        }
        Schema.upgrade(db);
        for (final table in ['sales', 'sale_items', 'records']) {
          db.select('SELECT 1 FROM $table LIMIT 1');
        }
      } on StateError {
        rethrow;
      } on FormatException {
        rethrow;
      } catch (e) {
        throw FormatException('Not a Trezora database: $e');
      } finally {
        db.close();
      }
      return copy;
    } catch (_) {
      copy.dispose();
      rethrow;
    }
  }

  /// Replaces this phone's sales (when [sales]) and the [boxes] with the
  /// ones in [copy], all in one go.
  static void restore(DbCopy copy,
      {required bool sales, required Set<String> boxes}) {
    final db = AppDb.db;
    db.execute('ATTACH DATABASE ? AS backup', [copy.path]);
    try {
      AppDb.transaction((db) {
        if (sales) {
          db.execute('DELETE FROM sale_items');
          db.execute('DELETE FROM sales');
          db.execute('INSERT INTO sales SELECT * FROM backup.sales');
          db.execute('INSERT INTO sale_items SELECT * FROM backup.sale_items');
        }
        if (boxes.isNotEmpty) {
          final names = boxes.toList();
          final marks = List.filled(names.length, '?').join(', ');
          db.execute('DELETE FROM records WHERE box IN ($marks)', names);
          db.execute(
              'INSERT INTO records SELECT * FROM backup.records '
              'WHERE box IN ($marks)',
              names);
        }
      });
    } finally {
      db.execute('DETACH DATABASE backup');
    }
    SqlBox.reloadAll();
  }

}

/// A checked copy of a backup's database, waiting to be restored.
class DbCopy {
  DbCopy._(this.path);

  final String path;

  /// Removes the copy (always call this once done).
  void dispose() => AppDb.deleteFile(path);
}
