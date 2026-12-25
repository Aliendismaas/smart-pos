import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../safety/activity_log.dart';

/// Money put into or taken out of the drawer by hand (not a sale).
class CashMove {
  final String id;
  final bool isIn;
  final double amount;
  final String reason;
  final DateTime time;

  /// The money account it was put into or came from (bank, mobile money),
  /// or null when it left or joined the shop's money.
  final String? accountId;

  const CashMove({
    required this.id,
    required this.isIn,
    required this.amount,
    required this.reason,
    required this.time,
    this.accountId,
  });

  factory CashMove.create({
    required bool isIn,
    required double amount,
    required String reason,
    DateTime? time,
    String? accountId,
  }) =>
      CashMove(
        id: const Uuid().v4(),
        isIn: isIn,
        amount: amount,
        reason: reason,
        time: time ?? DateTime.now(),
        accountId: accountId,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'in': isIn,
        'amount': amount,
        'reason': reason,
        'time': time.millisecondsSinceEpoch,
        if (accountId != null) 'account': accountId,
      };

  factory CashMove.fromMap(Map map) => CashMove(
        id: map['id'] as String? ?? const Uuid().v4(),
        isIn: map['in'] as bool? ?? false,
        amount: (map['amount'] as num?)?.toDouble() ?? 0,
        reason: map['reason'] as String? ?? '',
        time: DateTime.fromMillisecondsSinceEpoch(
            (map['time'] as num?)?.toInt() ?? 0),
        accountId: map['account'] as String?,
      );
}

/// What was recorded when the day was closed.
class DayClose {
  final DateTime closedAt;
  final double expected;

  /// Cash counted in the drawer, or null when it wasn't counted.
  final double? counted;
  final String note;

  const DayClose({
    required this.closedAt,
    required this.expected,
    required this.counted,
    this.note = '',
  });

  double? get difference => counted == null ? null : counted! - expected;

  Map<String, dynamic> toMap() => {
        'closedAt': closedAt.millisecondsSinceEpoch,
        'expected': expected,
        'counted': counted,
        'note': note,
      };

  factory DayClose.fromMap(Map map) => DayClose(
        closedAt: DateTime.fromMillisecondsSinceEpoch(
            (map['closedAt'] as num?)?.toInt() ?? 0),
        expected: (map['expected'] as num?)?.toDouble() ?? 0,
        counted: (map['counted'] as num?)?.toDouble(),
        note: map['note'] as String? ?? '',
      );
}

/// Tanzanian shilling notes and coins, largest first.
const tzsDenominations = [10000, 5000, 2000, 1000, 500, 200, 100, 50];

bool isCoin(int value) => value < 1000;

/// One day's cash drawer: the float it started with, cash added or taken
/// out by hand, the count at the end, and the close.
class DayRecord {
  final DateTime day;
  final double openingFloat;
  final List<CashMove> moves;

  /// Denomination → how many were counted.
  final Map<int, int> noteCounts;

  /// True to count note by note, false to type the total.
  final bool countByNotes;
  final double? enteredTotal;
  final DayClose? close;

  DayRecord({
    required DateTime day,
    this.openingFloat = 0,
    this.moves = const [],
    this.noteCounts = const {},
    this.countByNotes = true,
    this.enteredTotal,
    this.close,
  }) : day = DateTime(day.year, day.month, day.day);

  bool get isClosed => close != null;

  double get cashIn =>
      moves.where((m) => m.isIn).fold(0, (sum, m) => sum + m.amount);

  double get cashOut =>
      moves.where((m) => !m.isIn).fold(0, (sum, m) => sum + m.amount);

  double get notesTotal =>
      noteCounts.entries.fold(0, (sum, e) => sum + e.key * e.value);

  /// Cash counted, or null until something has been counted.
  double? get counted {
    if (!countByNotes) return enteredTotal;
    return noteCounts.values.any((n) => n > 0) ? notesTotal : null;
  }

  DayRecord copyWith({
    double? openingFloat,
    List<CashMove>? moves,
    Map<int, int>? noteCounts,
    bool? countByNotes,
    double? enteredTotal,
    bool clearEnteredTotal = false,
    DayClose? close,
    bool reopen = false,
  }) =>
      DayRecord(
        day: day,
        openingFloat: openingFloat ?? this.openingFloat,
        moves: moves ?? this.moves,
        noteCounts: noteCounts ?? this.noteCounts,
        countByNotes: countByNotes ?? this.countByNotes,
        enteredTotal:
            clearEnteredTotal ? null : enteredTotal ?? this.enteredTotal,
        close: reopen ? null : close ?? this.close,
      );

  Map<String, dynamic> toMap() => {
        'float': openingFloat,
        'moves': [for (final m in moves) m.toMap()],
        'notes': {
          for (final e in noteCounts.entries)
            if (e.value > 0) '${e.key}': e.value,
        },
        'byNotes': countByNotes,
        'entered': enteredTotal,
        'close': close?.toMap(),
      };

  factory DayRecord.fromMap(DateTime day, Map map) {
    final notes = map['notes'];
    final close = map['close'];
    return DayRecord(
      day: day,
      openingFloat: (map['float'] as num?)?.toDouble() ?? 0,
      moves: [
        for (final m in (map['moves'] as List? ?? const []))
          if (m is Map) CashMove.fromMap(m),
      ],
      noteCounts: {
        if (notes is Map)
          for (final e in notes.entries)
            if (int.tryParse('${e.key}') != null && e.value is num)
              int.parse('${e.key}'): (e.value as num).toInt(),
      },
      countByNotes: map['byNotes'] as bool? ?? true,
      enteredTotal: (map['entered'] as num?)?.toDouble(),
      close: close is Map ? DayClose.fromMap(close) : null,
    );
  }
}

/// Saves one [DayRecord] per calendar day in the `day_book` Hive box.
/// Works (without saving) when the box isn't open, e.g. in tests.
class DayBookStore {
  static const boxName = HiveDatabase.dayBookBoxName;

  final Box? _box;

  DayBookStore([Box? box])
      : _box = box ?? (HiveDatabase.isOpen(boxName) ? HiveDatabase.box(boxName) : null);

  static String keyFor(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

  DayRecord load(DateTime day) {
    final raw = _box?.get(keyFor(day));
    return raw is Map ? DayRecord.fromMap(day, raw) : DayRecord(day: day);
  }

  /// Every day something was written down for, oldest first.
  List<DayRecord> all() {
    final days = <DayRecord>[];
    for (final key in _box?.keys ?? const []) {
      final day = '$key'.length == 10 ? DateTime.tryParse('$key') : null;
      final raw = _box!.get(key);
      if (day != null && raw is Map) days.add(DayRecord.fromMap(day, raw));
    }
    return days..sort((a, b) => a.day.compareTo(b.day));
  }

  Future<void> save(DayRecord record) async {
    final box = _box;
    if (box == null) return;
    final key = keyFor(record.day);
    final before = load(record.day);
    final map = record.toMap();
    await box.put(key, map);
    await SyncService.record('day_book', key, map);
    await _log(before, record, key);
  }

  static Future<void> _log(DayRecord old, DayRecord now, String day) async {
    final had = {for (final m in old.moves) m.id};
    final has = {for (final m in now.moves) m.id};
    for (final m in now.moves.where((m) => !had.contains(m.id))) {
      await ActivityLog.add(m.isIn ? ActivityKind.cashIn : ActivityKind.cashOut,
          amount: m.amount, note: m.reason);
    }
    for (final m in old.moves.where((m) => !has.contains(m.id))) {
      await ActivityLog.add(ActivityKind.cashMoveRemoved,
          amount: m.amount, note: m.reason);
    }
    if (old.openingFloat != now.openingFloat) {
      await ActivityLog.add(ActivityKind.floatChanged, subject: day, changes: [
        (field: 'Amount', from: old.openingFloat, to: now.openingFloat),
      ]);
    }
    if (!old.isClosed && now.isClosed) {
      await ActivityLog.add(
        ActivityKind.dayClosed,
        subject: day,
        changes: [
          if (now.close!.counted != null)
            (
              field: 'Expected and counted',
              from: now.close!.expected,
              to: now.close!.counted
            ),
        ],
        note: now.close!.note,
      );
    } else if (old.isClosed && !now.isClosed) {
      await ActivityLog.add(ActivityKind.dayReopened, subject: day);
    }
  }
}
