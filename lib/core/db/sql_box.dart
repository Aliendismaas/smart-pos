import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:sqlite3/common.dart';

import 'app_db.dart';

/// A box of plain maps kept in SQLite (the `records` table), that works
/// like the Hive box it replaces, so the code using it stays as it was.
///
/// Every write goes to the database straight away, as one transaction, so
/// a crash or power cut never leaves half a change. Values are kept in
/// memory too (as Hive did), so reading stays as fast as before.
///
/// Keys are strings; values are what JSON can hold (maps, lists, text,
/// numbers, true/false, null) plus DateTime.
class SqlBox implements Box<dynamic> {
  SqlBox._(this.name, this._db) {
    _load();
  }

  void _load() {
    _map.clear();
    for (final row in _db.select(
        'SELECT key, value FROM records WHERE box = ?', [name])) {
      _map[row['key'] as String] = decode(row['value'] as String);
    }
  }

  static final Map<String, SqlBox> _boxes = {};
  static CommonDatabase? _boxesOf;

  /// The box [name] in the open database.
  static SqlBox of(String name) {
    final db = AppDb.db;
    if (!identical(db, _boxesOf)) forget();
    _boxesOf = db;
    return _boxes[name] ??= SqlBox._(name, db);
  }

  /// Reads every box again after the table was changed underneath them
  /// (a restore). Anyone watching hears of it.
  static void reloadAll() {
    for (final box in _boxes.values) {
      box._load();
      box._events.add(BoxEvent(null, null, false));
    }
  }

  /// Drops the boxes in memory; the next [of] reads them again.
  static void forget() {
    for (final box in _boxes.values) {
      box._closed = true;
      box._events.close();
    }
    _boxes.clear();
    _boxesOf = null;
  }

  @override
  final String name;
  final CommonDatabase _db;
  // Sorted like Hive keeps its keys.
  final SplayTreeMap<String, dynamic> _map = SplayTreeMap();
  final StreamController<BoxEvent> _events = StreamController.broadcast();
  bool _closed = false;

  // ------------------------------------------------------------ storing

  static String encode(Object? value) => jsonEncode(value,
      toEncodable: (v) => v is DateTime
          ? {r'$time': v.microsecondsSinceEpoch, r'$utc': v.isUtc}
          : throw JsonUnsupportedObjectError(v,
              partialResult: 'Not something a record can hold: '
                  '${v.runtimeType}'));

  static Object? decode(String text) => jsonDecode(text, reviver: (_, v) {
        if (v is Map && v.length == 2 && v[r'$time'] is int) {
          return DateTime.fromMicrosecondsSinceEpoch(v[r'$time'] as int,
              isUtc: v[r'$utc'] == true);
        }
        return v;
      });

  static String _key(dynamic key) {
    if (key is String) return key;
    throw ArgumentError.value(key, 'key', 'Keys of $SqlBox are text');
  }

  void _check() {
    if (_closed) throw HiveError('Box has already been closed.');
  }

  /// Writes [puts] and removes [deletes] together.
  void _write(Map<String, Object?> puts, Iterable<String> deletes) {
    _check();
    // What is kept in memory is read back from the text written, so it is
    // exactly what the next start will see.
    final texts = {for (final e in puts.entries) e.key: encode(e.value)};
    final gone = deletes.where(_map.containsKey).toList();
    if (texts.isEmpty && gone.isEmpty) return;
    AppDb.transaction((db) {
      if (texts.isNotEmpty) {
        final put = db.prepare('INSERT OR REPLACE INTO records '
            '(box, key, value) VALUES (?, ?, ?)');
        try {
          for (final e in texts.entries) {
            put.execute([name, e.key, e.value]);
          }
        } finally {
          put.close();
        }
      }
      if (gone.isNotEmpty) {
        final delete =
            db.prepare('DELETE FROM records WHERE box = ? AND key = ?');
        try {
          for (final key in gone) {
            delete.execute([name, key]);
          }
        } finally {
          delete.close();
        }
      }
    });
    for (final key in gone) {
      _map.remove(key);
      _events.add(BoxEvent(key, null, true));
    }
    for (final e in texts.entries) {
      final value = decode(e.value);
      _map[e.key] = value;
      _events.add(BoxEvent(e.key, value, false));
    }
  }

  // ------------------------------------------------------------ reading

  @override
  bool get isOpen => !_closed;

  @override
  String? get path => AppDb.path;

  @override
  bool get lazy => false;

  @override
  Iterable<dynamic> get keys => List.unmodifiable(_map.keys);

  @override
  Iterable<dynamic> get values => List.unmodifiable(_map.values);

  @override
  int get length => _map.length;

  @override
  bool get isEmpty => _map.isEmpty;

  @override
  bool get isNotEmpty => _map.isNotEmpty;

  @override
  dynamic keyAt(int index) => _map.keys.elementAt(index);

  @override
  dynamic getAt(int index) => _map.values.elementAt(index);

  @override
  bool containsKey(dynamic key) => _map.containsKey(key);

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _map.containsKey(key) ? _map[key] : defaultValue;

  @override
  Map<dynamic, dynamic> toMap() => Map.of(_map);

  @override
  Iterable<dynamic> valuesBetween({dynamic startKey, dynamic endKey}) sync* {
    var on = startKey == null;
    for (final e in _map.entries) {
      if (!on && e.key == startKey) on = true;
      if (on) yield e.value;
      if (endKey != null && e.key == endKey) return;
    }
  }

  @override
  Stream<BoxEvent> watch({dynamic key}) => key == null
      ? _events.stream
      : _events.stream.where((e) => e.key == key);

  // ------------------------------------------------------------ writing

  @override
  Future<void> put(dynamic key, dynamic value) async =>
      _write({_key(key): value}, const []);

  @override
  Future<void> putAll(Map<dynamic, dynamic> entries) async => _write(
      {for (final e in entries.entries) _key(e.key): e.value}, const []);

  @override
  Future<void> putAt(int index, dynamic value) => put(keyAt(index), value);

  @override
  Future<void> delete(dynamic key) async =>
      _write(const {}, [if (key is String) key]);

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async =>
      _write(const {}, keys.whereType<String>().toList());

  @override
  Future<void> deleteAt(int index) => delete(keyAt(index));

  @override
  Future<int> clear() async {
    final count = _map.length;
    _write(const {}, _map.keys.toList());
    return count;
  }

  @override
  Future<int> add(dynamic value) =>
      throw UnsupportedError('$SqlBox needs a key: use put.');

  @override
  Future<Iterable<int>> addAll(Iterable<dynamic> values) =>
      throw UnsupportedError('$SqlBox needs a key: use putAll.');

  /// Nothing to do: the data is always written straight away.
  @override
  Future<void> compact() async {}

  @override
  Future<void> flush() async {}

  /// The box stays usable: it is the database that closes.
  @override
  Future<void> close() async {}

  @override
  Future<void> deleteFromDisk() async => clear();

  // ------------------------------------------------------------ moving

  /// Copies the maps in the Hive [box] here, all or nothing. A key already
  /// here is kept: it was written after the move began. Returns how many.
  static int copyFromHive(String name, Box box) {
    final rows = <String, String>{
      for (final key in box.keys)
        if (box.get(key) != null) _key(key): encode(box.get(key)),
    };
    AppDb.transaction((db) {
      final put = db.prepare('INSERT OR IGNORE INTO records '
          '(box, key, value) VALUES (?, ?, ?)');
      try {
        for (final e in rows.entries) {
          put.execute([name, e.key, e.value]);
        }
      } finally {
        put.close();
      }
      final have = {
        for (final r
            in db.select('SELECT key FROM records WHERE box = ?', [name]))
          r['key'] as String,
      };
      final missing = rows.keys.where((k) => !have.contains(k)).length;
      if (missing > 0) {
        throw StateError('$missing records of $name did not copy over.');
      }
    });
    _boxes.remove(name)?._closed = true;
    return rows.length;
  }
}
