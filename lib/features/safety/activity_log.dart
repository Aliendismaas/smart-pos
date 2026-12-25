import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../staff/staff.dart';

/// Filters on the activity page.
enum ActivityGroup {
  money('Money'),
  stock('Products & stock'),
  deleted('Deleted'),
  people('Staff & settings');

  final String _label;

  const ActivityGroup(this._label);

  String get label => tr(_label);
}

/// Things worth knowing about later. Ordinary sales aren't here: they are
/// on the Sales tab, with who served.
enum ActivityKind {
  refund('Refund', ActivityGroup.money),
  discount('Discount given', ActivityGroup.money),
  debtPaid('Credit payment', ActivityGroup.money),
  expenseAdded('Expense added', ActivityGroup.money),
  expenseChanged('Expense changed', ActivityGroup.money),
  cashIn('Cash put in the drawer', ActivityGroup.money),
  cashOut('Cash taken from the drawer', ActivityGroup.money),
  cashMoveRemoved('Cash entry removed', ActivityGroup.money),
  floatChanged('Opening float changed', ActivityGroup.money),
  dayClosed('Day closed', ActivityGroup.money),
  dayReopened('Day reopened', ActivityGroup.money),
  moneyIn('Money put in', ActivityGroup.money),
  moneyOut('Money taken out', ActivityGroup.money),
  moneyMoved('Money moved', ActivityGroup.money),
  balanceSet('Balance corrected', ActivityGroup.money),
  bonusGiven('Bonus given', ActivityGroup.money),
  payTakenOff('Taken off pay', ActivityGroup.money),
  pointsGiven('Points given', ActivityGroup.money),
  pointsTaken('Points taken off', ActivityGroup.money),

  productAdded('Product added', ActivityGroup.stock),
  productChanged('Product changed', ActivityGroup.stock),
  stockReceived('Stock received', ActivityGroup.stock),
  stockCounted('Stock counted', ActivityGroup.stock),
  stockWrittenOff('Stock written off', ActivityGroup.stock),
  stockMoved('Stock moved', ActivityGroup.stock),
  orderMade('Order made', ActivityGroup.stock),
  orderCancelled('Order cancelled', ActivityGroup.stock),
  productsImported('Products imported', ActivityGroup.stock),
  importUndone('Import undone', ActivityGroup.stock),

  deleted('Deleted', ActivityGroup.deleted),
  restored('Restored', ActivityGroup.deleted),
  erased('Deleted for good', ActivityGroup.deleted),

  staffAdded('Staff added', ActivityGroup.people),
  staffChanged('Staff changed', ActivityGroup.people),
  staffRemoved('Staff removed', ActivityGroup.people),
  workerAdded('Worker added', ActivityGroup.people),
  workerChanged('Worker changed', ActivityGroup.people),
  attendanceChanged('Attendance changed', ActivityGroup.people),
  wrongPins('Wrong PIN many times', ActivityGroup.people),
  loyaltyChanged('Loyalty rules changed', ActivityGroup.people),
  shopChanged('Shop details changed', ActivityGroup.people),
  dataExported('Data exported', ActivityGroup.people),
  backupRestored('Backup restored', ActivityGroup.people),
  phonesSignedOut('Phones signed out', ActivityGroup.people);

  final String _label;
  final ActivityGroup group;

  const ActivityKind(this._label, this.group);

  String get label => tr(_label);
}

/// One value that changed, e.g. ('Price', 3500, 4000). [field] is an
/// English label, shown translated.
typedef ActivityChange = ({String field, Object? from, Object? to});

/// One line of the activity log.
class ActivityEntry extends Equatable {
  final String id;
  final DateTime time;
  final ActivityKind kind;

  /// What it was about: a product, customer or staff name, a receipt.
  final String subject;
  final double? amount;
  final List<ActivityChange> changes;

  /// Text typed by someone, or built from names; shown as it is.
  final String note;

  /// Who did it; empty when PIN login was off.
  final String byName;

  /// The phone it was done on.
  final String device;

  const ActivityEntry({
    required this.id,
    required this.time,
    required this.kind,
    this.subject = '',
    this.amount,
    this.changes = const [],
    this.note = '',
    this.byName = '',
    this.device = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'at': time.millisecondsSinceEpoch,
        'kind': kind.name,
        'subject': subject,
        if (amount != null) 'amount': amount,
        if (changes.isNotEmpty)
          'changes': [
            for (final c in changes) [c.field, c.from, c.to],
          ],
        if (note.isNotEmpty) 'note': note,
        'by': byName,
        'device': device,
      };

  /// Null when a newer version of the app wrote a kind we don't know.
  static ActivityEntry? fromMap(Map map) {
    final kind =
        ActivityKind.values.where((k) => k.name == map['kind']).firstOrNull;
    if (kind == null) return null;
    return ActivityEntry(
      id: '${map['id']}',
      time: DateTime.fromMillisecondsSinceEpoch(
          (map['at'] as num?)?.toInt() ?? 0),
      kind: kind,
      subject: '${map['subject'] ?? ''}',
      amount: (map['amount'] as num?)?.toDouble(),
      changes: [
        for (final c in (map['changes'] as List? ?? const []))
          if (c is List && c.length == 3)
            (field: '${c[0]}', from: c[1], to: c[2]),
      ],
      note: '${map['note'] ?? ''}',
      byName: '${map['by'] ?? ''}',
      device: '${map['device'] ?? ''}',
    );
  }

  @override
  List<Object?> get props =>
      [id, time, kind, subject, amount, changes, note, byName, device];
}

/// Who did what, kept for [keepDays] in the `safety` box (keys `a:<id>`)
/// and synced, so the owner sees every phone. The app only ever adds lines.
abstract final class ActivityLog {
  static const prefix = 'a:';
  static const keepDays = 180;

  /// Clock (replaced in tests).
  static DateTime Function() now = DateTime.now;

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.safetyBoxName)
      ? HiveDatabase.box(HiveDatabase.safetyBoxName)
      : null;

  static Listenable? get changes => _box?.listenable();

  static int _quiet = 0;

  /// Runs [work] without adding a line for each thing it does, for jobs
  /// that change hundreds of products and are one line themselves.
  static Future<T> quietly<T>(Future<T> Function() work) async {
    _quiet++;
    try {
      return await work();
    } finally {
      _quiet--;
    }
  }

  /// Adds a line. Never throws: the work it describes is already done.
  static Future<void> add(
    ActivityKind kind, {
    String subject = '',
    double? amount,
    List<ActivityChange> changes = const [],
    String note = '',
    String? byName,
  }) async {
    try {
      final box = _box;
      if (box == null || _quiet > 0) return;
      final entry = ActivityEntry(
        id: const Uuid().v4(),
        time: now(),
        kind: kind,
        subject: subject,
        amount: amount,
        changes: changes,
        note: note.trim(),
        byName: byName ?? StaffSession.instance.current?.name ?? '',
        device: SyncService.deviceName,
      );
      final map = entry.toMap();
      await box.put('$prefix${entry.id}', map);
      await SyncService.record('activity', entry.id, map);
    } catch (e) {
      debugPrint('Activity not saved: $e');
    }
  }

  /// Newest first.
  static List<ActivityEntry> all() {
    final box = _box;
    if (box == null) return const [];
    return [
      for (final key in box.keys)
        if (key is String && key.startsWith(prefix) && box.get(key) is Map)
          ActivityEntry.fromMap(box.get(key) as Map),
    ].nonNulls.toList()
      ..sort((a, b) => b.time.compareTo(a.time));
  }

  /// Drops lines older than [keepDays]. Every phone and the server do this
  /// by themselves, so nothing is sent.
  static Future<void> prune() async {
    final box = _box;
    if (box == null) return;
    final edge =
        now().subtract(const Duration(days: keepDays)).millisecondsSinceEpoch;
    await box.deleteAll([
      for (final key in box.keys)
        if (key is String && key.startsWith(prefix))
          if (box.get(key) case final Map m
              when ((m['at'] as num?) ?? 0) < edge)
            key,
    ]);
  }
}
