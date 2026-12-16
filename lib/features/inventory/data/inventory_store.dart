import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/sync/sync_collections.dart';
import '../domain/stock_move.dart';

/// Stock moves and suppliers, as plain maps in the `inventory` Hive box
/// (keys `m:<id>` and `s:<id>`). Keeps working in memory when the box isn't
/// open (e.g. in tests).
class InventoryStore {
  final Box? _box;
  final Map<String, Map> _memory = {};

  InventoryStore([Box? box])
      : _box = box ??
            (Hive.isBoxOpen(HiveDatabase.inventoryBoxName)
                ? Hive.box(HiveDatabase.inventoryBoxName)
                : null);

  Iterable<MapEntry<String, Map>> get _entries sync* {
    final box = _box;
    if (box == null) {
      yield* _memory.entries;
      return;
    }
    for (final key in box.keys) {
      final value = box.get(key);
      if (key is String && value is Map) yield MapEntry(key, value);
    }
  }

  List<StockMove> moves() => [
        for (final e in _entries)
          if (e.key.startsWith('m:')) StockMove.fromMap(e.value),
      ];

  List<Supplier> suppliers() => [
        for (final e in _entries)
          if (e.key.startsWith('s:')) Supplier.fromMap(e.value),
      ];

  Future<void> _put(String key, Map<String, dynamic> value) async {
    final box = _box;
    if (box == null) {
      _memory[key] = value;
    } else {
      await box.put(key, value);
      final target = SyncCollections.forBoxKey(HiveDatabase.inventoryBoxName, key);
      if (target != null) await SyncService.record(target.$1, target.$2, value);
    }
  }

  Future<void> saveMove(StockMove m) => _put('m:${m.id}', m.toMap());

  Future<void> saveSupplier(Supplier s) => _put('s:${s.id}', s.toMap());
}
