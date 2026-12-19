import 'dart:io';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/sync/sync_collections.dart';
import '../expenses/data/models/expense_model.dart';
import '../product/data/models/product_model.dart';
import '../staff/staff.dart';
import 'activity_log.dart';

/// An item couldn't be restored; [message] is for the shopkeeper.
class RestoreException implements Exception {
  final String message;

  const RestoreException(this.message);

  @override
  String toString() => message;
}

/// Something deleted that can still come back.
class TrashItem extends Equatable {
  /// `<collection>-<item id>`, so deleting the same thing on two phones
  /// makes one entry.
  final String id;
  final String collection;
  final String itemId;

  /// The item as it is synced.
  final Map<String, dynamic> data;
  final String name;
  final double? amount;
  final DateTime deletedAt;
  final String byName;

  /// Set on things deleted together with another item (a customer's
  /// payments): they come back, or go for good, with it.
  final String? parentId;

  const TrashItem({
    required this.id,
    required this.collection,
    required this.itemId,
    required this.data,
    required this.name,
    required this.deletedAt,
    this.amount,
    this.byName = '',
    this.parentId,
  });

  /// What kind of thing it is, in the app's language.
  String get typeLabel => labelOf(collection);

  static String labelOf(String collection) => switch (collection) {
        'products' => tr('Product'),
        'customers' => tr('Customer'),
        'debt_payments' => tr('Credit payment'),
        'expenses' => tr('Expense'),
        'invoices' => tr('Estimate'),
        'purchase_orders' => tr('Purchase order'),
        'stock_places' => tr('Stock place'),
        'workers' => tr('Worker'),
        'pay_adjustments' => tr('Bonus or deduction'),
        'accounts' => tr('Account'),
        'account_entries' => tr('Money moved'),
        _ => tr('Item'),
      };

  Map<String, dynamic> toMap() => {
        'id': id,
        'collection': collection,
        'item_id': itemId,
        'data': data,
        'name': name,
        if (amount != null) 'amount': amount,
        'deleted_at': deletedAt.millisecondsSinceEpoch,
        'by': byName,
        if (parentId != null) 'parent': parentId,
      };

  factory TrashItem.fromMap(Map map) => TrashItem(
        id: '${map['id']}',
        collection: '${map['collection']}',
        itemId: '${map['item_id']}',
        data: map['data'] is Map ? _plain(map['data'] as Map) : const {},
        name: '${map['name'] ?? ''}',
        amount: (map['amount'] as num?)?.toDouble(),
        deletedAt: DateTime.fromMillisecondsSinceEpoch(
            (map['deleted_at'] as num?)?.toInt() ?? 0),
        byName: '${map['by'] ?? ''}',
        parentId: map['parent'] as String?,
      );

  static Map<String, dynamic> _plain(Map map) => {
        for (final e in map.entries) '${e.key}': _value(e.value),
      };

  static Object? _value(Object? v) => switch (v) {
        final Map m => _plain(m),
        final List l => [for (final e in l) _value(e)],
        _ => v,
      };

  @override
  List<Object?> get props => [id, name, amount, deletedAt, byName, parentId];
}

/// Deleted products, customers, payments, expenses and estimates, kept for
/// [keepDays] in the `safety` box (keys `t:<id>`) and synced to the shop's
/// other phones. A photo stays as a file on the phone that deleted the item
/// (its path is under `f:<id>`, not synced).
abstract final class RecycleBin {
  static const prefix = 't:';
  static const _filePrefix = 'f:';
  static const keepDays = 30;

  /// Clock (replaced in tests).
  static DateTime Function() now = DateTime.now;

  static Box? get _box => Hive.isBoxOpen(HiveDatabase.safetyBoxName)
      ? Hive.box(HiveDatabase.safetyBoxName)
      : null;

  static Listenable? get changes => _box?.listenable();

  /// Set while an import is undone: what it added was never wanted.
  static bool paused = false;

  /// Keeps a deleted item. [data] is its synced form; [filePath] its photo.
  /// Returns the entry's id (for [parentId] of things deleted with it).
  static Future<String> put({
    required String collection,
    required String itemId,
    required Map<String, dynamic> data,
    required String name,
    double? amount,
    String? filePath,
    String? parentId,
  }) async {
    final item = TrashItem(
      id: '$collection-$itemId',
      collection: collection,
      itemId: itemId,
      data: {...data, 'id': itemId}..remove('stock_delta'),
      name: name,
      amount: amount,
      deletedAt: now(),
      byName: StaffSession.instance.current?.name ?? '',
      parentId: parentId,
    );
    final box = _box;
    if (box == null || paused) return item.id;
    final map = item.toMap();
    await box.put('$prefix${item.id}', map);
    if (filePath != null) await box.put('$_filePrefix${item.id}', filePath);
    await SyncService.record('trash', item.id, map);
    if (parentId == null) {
      await ActivityLog.add(ActivityKind.deleted,
          subject: name, amount: amount, note: item.collection);
    }
    return item.id;
  }

  static List<TrashItem> _all() {
    final box = _box;
    if (box == null) return const [];
    return [
      for (final key in box.keys)
        if (key is String && key.startsWith(prefix) && box.get(key) is Map)
          TrashItem.fromMap(box.get(key) as Map),
    ];
  }

  static bool _tooOld(TrashItem i) =>
      now().difference(i.deletedAt) >= const Duration(days: keepDays);

  /// Salaries and bank balances stay hidden from people who can't open
  /// those screens.
  static bool _mayOpen(TrashItem i) => switch (i.collection) {
        'workers' ||
        'pay_adjustments' =>
          StaffSession.instance.can(Permission.managePay),
        'accounts' ||
        'account_entries' =>
          StaffSession.instance.can(Permission.manageAccounts),
        _ => true,
      };

  /// What can be restored, newest first.
  static List<TrashItem> items() => _all()
      .where((i) => i.parentId == null && !_tooOld(i) && _mayOpen(i))
      .toList()
        ..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));

  /// Days until [item] is deleted for good (at least 1).
  static int daysLeft(TrashItem item) {
    final gone = now().difference(item.deletedAt).inDays;
    return (keepDays - gone).clamp(1, keepDays);
  }

  /// How many other things come back with [item].
  static int childrenOf(TrashItem item) =>
      _all().where((i) => i.parentId == item.id).length;

  /// Puts [item] back where it was. Returns something the person should
  /// know about, or null.
  static Future<String?> restore(TrashItem item) async {
    final box = _box;
    if (box == null || !box.containsKey('$prefix${item.id}')) {
      throw RestoreException(tr('It is no longer in the recycle bin.'));
    }
    String? notice;
    if (item.collection == 'debt_payments') {
      final customers = Hive.box(HiveDatabase.customersBoxName);
      if (!customers.containsKey('c:${item.data['customerId']}')) {
        throw RestoreException(
            tr('Restore the customer first, then this payment.'));
      }
    }
    if (item.collection == 'products') {
      final barcode = '${item.data['barcode'] ?? ''}';
      final taken = barcode.isEmpty
          ? null
          : HiveDatabase.productBox.values
              .where((p) => p.barcode == barcode && p.id != item.itemId)
              .firstOrNull;
      if (taken != null) {
        item.data['barcode'] = '';
        notice = tr(
            '{name} uses the same barcode now, so it was left off. Add '
            'another one to scan this product.',
            {'name': taken.name});
      }
    }
    final children = _all().where((i) => i.parentId == item.id).toList();
    for (final i in [item, ...children]) {
      final collection = SyncCollections.byName(i.collection);
      if (collection == null) continue;
      await collection.apply(i.itemId, i.data);
      await _attachFile(i, box.get('$_filePrefix${i.id}') as String?);
      await SyncService.record(i.collection, i.itemId, i.data);
      await _forget(i);
    }
    await ActivityLog.add(ActivityKind.restored,
        subject: item.name, amount: item.amount, note: item.collection);
    SyncService.dataVersion.value++;
    return notice;
  }

  /// The photo on the restored item again, when this phone still has it.
  static Future<void> _attachFile(TrashItem item, String? path) async {
    if (path == null || !File(path).existsSync()) return;
    if (item.collection == 'products') {
      final p = HiveDatabase.productBox.get(item.itemId);
      if (p == null || p.imagePath != null) return;
      await HiveDatabase.productBox.put(
          p.id,
          ProductModel.fromEntity(
              p.toEntity().copyWith(imagePath: path, photoId: p.photoId)));
    } else if (item.collection == 'expenses') {
      final e = HiveDatabase.expensesBox.get(item.itemId);
      if (e == null) return;
      await HiveDatabase.expensesBox
          .put(e.id, ExpenseModel.fromEntity(e, photoPath: path));
    }
  }

  static Future<void> _forget(TrashItem item) async {
    await _box?.deleteAll(['$prefix${item.id}', '$_filePrefix${item.id}']);
    await SyncService.remove('trash', item.id);
  }

  /// Deletes [item] and what was deleted with it, for good.
  static Future<void> erase(TrashItem item) async {
    for (final i in [item, ..._all().where((i) => i.parentId == item.id)]) {
      await _deleteFile('$_filePrefix${i.id}');
      await _forget(i);
    }
    await ActivityLog.add(ActivityKind.erased,
        subject: item.name, amount: item.amount, note: item.collection);
  }

  static Future<void> eraseAll() async {
    for (final item in items()) {
      await erase(item);
    }
  }

  /// Deletes the kept photo, unless something still shows it.
  static Future<void> _deleteFile(String key) async {
    final box = _box;
    final path = box?.get(key);
    if (box == null || path is! String) return;
    await box.delete(key);
    final used =
        HiveDatabase.productBox.values.any((p) => p.imagePath == path) ||
            HiveDatabase.expensesBox.values.any((e) => e.photoPath == path);
    if (used) return;
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }

  /// Drops items older than [keepDays], and photos of items another phone
  /// restored or deleted. Every phone and the server do this by themselves,
  /// so nothing is sent.
  static Future<void> prune() async {
    final box = _box;
    if (box == null) return;
    await box.deleteAll([
      for (final i in _all())
        if (_tooOld(i)) '$prefix${i.id}',
    ]);
    for (final key in box.keys.toList()) {
      if (key is! String || !key.startsWith(_filePrefix)) continue;
      final id = key.substring(_filePrefix.length);
      if (!box.containsKey('$prefix$id')) await _deleteFile(key);
    }
  }
}
