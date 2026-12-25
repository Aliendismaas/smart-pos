import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/sync/sync_collections.dart';
import '../../safety/activity_log.dart';
import '../../safety/recycle_bin.dart';
import '../domain/purchase_order.dart';
import '../domain/stock_move.dart';
import '../domain/stock_places.dart';

/// Stock moves, suppliers, stock places and purchase orders, as plain maps in
/// the `inventory` Hive box (keys `m:`, `s:`, `l:` and `o:` + id). Keeps working in memory when the box isn't
/// open (e.g. in tests).
class InventoryStore {
  final Box? _box;
  final Map<String, Map> _memory = {};

  InventoryStore([Box? box])
      : _box = box ??
            (HiveDatabase.isOpen(HiveDatabase.inventoryBoxName)
                ? HiveDatabase.box(HiveDatabase.inventoryBoxName)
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

  List<StockPlace> places() => [
        for (final e in _entries)
          if (e.key.startsWith('l:')) StockPlace.fromMap(e.value),
      ];

  List<PurchaseOrder> orders() => [
        for (final e in _entries)
          if (e.key.startsWith('o:')) PurchaseOrder.fromMap(e.value),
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

  Future<void> savePlace(StockPlace p) => _put('l:${p.id}', p.toMap());

  Future<void> saveOrder(PurchaseOrder o) => _put('o:${o.id}', o.toMap());

  Future<void> _delete(String key) async {
    final box = _box;
    if (box == null) {
      _memory.remove(key);
      return;
    }
    await box.delete(key);
    final target =
        SyncCollections.forBoxKey(HiveDatabase.inventoryBoxName, key);
    if (target != null) await SyncService.remove(target.$1, target.$2);
  }

  /// Only for places without stock.
  Future<void> deletePlace(StockPlace p) async {
    await _delete('l:${p.id}');
    if (_box == null) return;
    await ActivityLog.add(ActivityKind.deleted,
        subject: p.name, note: 'stock_places');
  }

  /// To the recycle bin.
  Future<void> deleteOrder(PurchaseOrder o) async {
    if (_box != null) {
      await RecycleBin.put(
        collection: 'purchase_orders',
        itemId: o.id,
        data: o.toMap(),
        name: [o.number, o.supplierName].where((s) => s.isNotEmpty).join(' · '),
        amount: o.total > 0 ? o.total : null,
      );
    }
    await _delete('o:${o.id}');
  }
}
