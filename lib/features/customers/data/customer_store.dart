import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/sync/sync_collections.dart';
import '../domain/customer.dart';

/// Customers and their debt payments, as plain maps in the `customers`
/// Hive box (keys `c:<id>` and `p:<id>`). Keeps working in memory when
/// the box isn't open (e.g. in tests).
class CustomerStore {
  final Box? _box;
  final Map<String, Map> _memory = {};

  CustomerStore([Box? box])
      : _box = box ??
            (Hive.isBoxOpen(HiveDatabase.customersBoxName)
                ? Hive.box(HiveDatabase.customersBoxName)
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

  List<Customer> customers() => [
        for (final e in _entries)
          if (e.key.startsWith('c:')) Customer.fromMap(e.value),
      ];

  List<DebtPayment> payments() => [
        for (final e in _entries)
          if (e.key.startsWith('p:')) DebtPayment.fromMap(e.value),
      ];

  Future<void> _put(String key, Map<String, dynamic> value) async {
    final box = _box;
    if (box == null) {
      _memory[key] = value;
    } else {
      await box.put(key, value);
      final target = SyncCollections.forBoxKey(HiveDatabase.customersBoxName, key);
      if (target != null) await SyncService.record(target.$1, target.$2, value);
    }
  }

  Future<void> _delete(String key) async {
    final box = _box;
    if (box == null) {
      _memory.remove(key);
    } else {
      await box.delete(key);
      final target = SyncCollections.forBoxKey(HiveDatabase.customersBoxName, key);
      if (target != null) await SyncService.remove(target.$1, target.$2);
    }
  }

  Future<void> saveCustomer(Customer c) => _put('c:${c.id}', c.toMap());

  Future<void> deleteCustomer(String id) => _delete('c:$id');

  Future<void> savePayment(DebtPayment p) => _put('p:${p.id}', p.toMap());

  Future<void> deletePayment(String id) => _delete('p:$id');
}
