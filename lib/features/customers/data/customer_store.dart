import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/sync/sync_collections.dart';
import '../../safety/activity_log.dart';
import '../../safety/recycle_bin.dart';
import '../domain/customer.dart';

/// Customers and their debt payments, as plain maps in the `customers`
/// Hive box (keys `c:<id>` and `p:<id>`). Keeps working in memory when
/// the box isn't open (e.g. in tests).
class CustomerStore {
  final Box? _box;
  final Map<String, Map> _memory = {};

  CustomerStore([Box? box])
      : _box = box ??
            (HiveDatabase.isOpen(HiveDatabase.customersBoxName)
                ? HiveDatabase.box(HiveDatabase.customersBoxName)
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

  /// Deletes a customer and their payments, which go to the recycle bin as
  /// one item.
  Future<void> deleteCustomer(String id) async {
    final customer = customers().where((c) => c.id == id).firstOrNull;
    final theirs = payments().where((p) => p.customerId == id).toList();
    String? parent;
    if (_box != null && customer != null) {
      parent = await RecycleBin.put(
          collection: 'customers',
          itemId: id,
          data: customer.toMap(),
          name: customer.name);
    }
    await _delete('c:$id');
    for (final p in theirs) {
      if (_box != null) {
        await RecycleBin.put(
            collection: 'debt_payments',
            itemId: p.id,
            data: p.toMap(),
            name: customer?.name ?? '',
            amount: p.amount,
            parentId: parent);
      }
      await _delete('p:${p.id}');
    }
  }

  String _nameOf(String customerId) =>
      customers().where((c) => c.id == customerId).firstOrNull?.name ?? '';

  Future<void> savePayment(DebtPayment p) async {
    await _put('p:${p.id}', p.toMap());
    if (_box == null) return;
    await ActivityLog.add(ActivityKind.debtPaid,
        subject: _nameOf(p.customerId), amount: p.amount, note: p.note);
  }

  Future<void> deletePayment(String id) async {
    final p = payments().where((p) => p.id == id).firstOrNull;
    if (_box != null && p != null) {
      await RecycleBin.put(
          collection: 'debt_payments',
          itemId: id,
          data: p.toMap(),
          name: _nameOf(p.customerId),
          amount: p.amount);
    }
    await _delete('p:$id');
  }
}
