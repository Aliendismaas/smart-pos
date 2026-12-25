import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../services/sync_service.dart';
import '../sync/sync_collections.dart';
import 'hive_database.dart';

/// Records kept next to the days in the `day_book` box, each kind under its
/// own prefix (attendance, pay, money accounts). Saving and removing also
/// syncs. Keeps working in memory when the box isn't open (tests).
abstract final class DayBox {
  static final Map<String, Map> _memory = {};
  static final ValueNotifier<int> _version = ValueNotifier(0);

  /// Anything here changed, on this phone or another.
  static final Listenable changes =
      Listenable.merge([_version, SyncService.dataVersion]);

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.dayBookBoxName)
      ? HiveDatabase.box(HiveDatabase.dayBookBoxName)
      : null;

  /// False when nothing is written to the phone (tests).
  static bool get saves => _box != null;

  @visibleForTesting
  static void clearMemory() => _memory.clear();

  static Iterable<Map> all(String prefix) sync* {
    final box = _box;
    for (final key in (box?.keys ?? _memory.keys).toList()) {
      if (key is! String || !key.startsWith(prefix)) continue;
      final value = get(key);
      if (value != null) yield value;
    }
  }

  static Map? get(String key) {
    final box = _box;
    final value = box == null ? _memory[key] : box.get(key);
    return value is Map ? value : null;
  }

  static Future<void> put(String key, Map<String, dynamic> value) async {
    final box = _box;
    if (box == null) {
      _memory[key] = value;
    } else {
      await box.put(key, value);
      final (collection, id) = _target(key);
      await SyncService.record(collection, id, value);
    }
    _version.value++;
  }

  static Future<void> remove(String key) async {
    final box = _box;
    if (box == null) {
      _memory.remove(key);
    } else {
      await box.delete(key);
      final (collection, id) = _target(key);
      await SyncService.remove(collection, id);
    }
    _version.value++;
  }

  static (String, String) _target(String key) =>
      SyncCollections.forBoxKey(HiveDatabase.dayBookBoxName, key)!;
}
