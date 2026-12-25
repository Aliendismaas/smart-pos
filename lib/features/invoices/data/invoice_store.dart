import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../safety/recycle_bin.dart';
import '../domain/invoice.dart';

/// Invoices and estimates as plain maps in the `invoices` Hive box (keys
/// `i:<id>`), synced as the `invoices` collection. Keeps working in
/// memory when the box isn't open (e.g. in tests).
class InvoiceStore {
  static const prefix = 'i:';

  final Box? _box;
  final Map<String, Map> _memory = {};

  InvoiceStore([Box? box])
      : _box = box ??
            (HiveDatabase.isOpen(HiveDatabase.invoicesBoxName)
                ? HiveDatabase.box(HiveDatabase.invoicesBoxName)
                : null);

  List<Invoice> all() {
    final box = _box;
    final maps = box == null
        ? _memory.values
        : [
            for (final key in box.keys)
              if (key is String &&
                  key.startsWith(prefix) &&
                  box.get(key) is Map)
                box.get(key) as Map,
          ];
    return [for (final m in maps) Invoice.fromMap(m)];
  }

  Invoice? byId(String id) {
    final box = _box;
    final raw = box == null ? _memory['$prefix$id'] : box.get('$prefix$id');
    return raw is Map ? Invoice.fromMap(raw) : null;
  }

  Future<void> save(Invoice invoice) async {
    final key = '$prefix${invoice.id}';
    final map = invoice.toMap();
    final box = _box;
    if (box == null) {
      _memory[key] = map;
      return;
    }
    await box.put(key, map);
    await SyncService.record('invoices', invoice.id, map);
  }

  Future<void> delete(String id) async {
    final key = '$prefix$id';
    final box = _box;
    if (box == null) {
      _memory.remove(key);
      return;
    }
    final raw = box.get(key);
    if (raw is Map) {
      final invoice = Invoice.fromMap(raw);
      await RecycleBin.put(
          collection: 'invoices',
          itemId: id,
          data: invoice.toMap(),
          name: [invoice.number, invoice.customerName]
              .where((s) => s.isNotEmpty)
              .join(' · '),
          amount: invoice.total);
    }
    await box.delete(key);
    await SyncService.remove('invoices', id);
  }
}
