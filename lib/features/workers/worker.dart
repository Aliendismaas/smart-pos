import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

import '../../core/l10n/l10n.dart';

/// "2026-12", how months are written in pay records.
String monthKey(DateTime month) =>
    '${'${month.year}'.padLeft(4, '0')}-${'${month.month}'.padLeft(2, '0')}';

/// "2026-12-18", how days are written in attendance records.
String dayKey(DateTime day) =>
    '${monthKey(day)}-${'${day.day}'.padLeft(2, '0')}';

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

int daysInMonth(DateTime month) => DateTime(month.year, month.month + 1, 0).day;

enum PayKind {
  monthly,
  daily;

  static PayKind byName(Object? name) =>
      values.where((k) => k.name == name).firstOrNull ?? monthly;
}

/// What someone earns: [amount] a month or a day.
class PayRate extends Equatable {
  final PayKind kind;
  final double amount;

  const PayRate(this.kind, this.amount);

  Map<String, dynamic> toMap() => {'kind': kind.name, 'amount': amount};

  factory PayRate.fromMap(Map map) => PayRate(
      PayKind.byName(map['kind']), (map['amount'] as num?)?.toDouble() ?? 0);

  @override
  List<Object?> get props => [kind, amount];
}

/// Someone who works in the shop and is paid. Not the same as a PIN login
/// ([staffId]): a cleaner is paid but never uses the till.
class Worker extends Equatable {
  final String id;
  final String name;
  final String phone;

  /// Pay by the month it started in ("2026-12"), so a raise doesn't change
  /// what earlier months came to.
  final Map<String, PayRate> rates;

  /// Days of leave a month that are still paid.
  final int leaveDays;
  final DateTime joinedOn;

  /// The last day, once they have left.
  final DateTime? leftOn;

  /// The PIN login they clock in with, if any.
  final String? staffId;

  /// Pay is worked out from this month on, not from [joinedOn], which can
  /// be years before the shop started using the app.
  final DateTime createdAt;

  const Worker({
    required this.id,
    required this.name,
    this.phone = '',
    required this.rates,
    this.leaveDays = 0,
    required this.joinedOn,
    this.leftOn,
    this.staffId,
    required this.createdAt,
  });

  factory Worker.create({
    required String name,
    String phone = '',
    required PayRate rate,
    int leaveDays = 0,
    DateTime? joinedOn,
    String? staffId,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final joined = dayOf(joinedOn ?? at);
    return Worker(
      id: const Uuid().v4(),
      name: name.trim(),
      phone: phone.trim(),
      rates: {monthKey(joined.isAfter(at) ? joined : at): rate},
      leaveDays: leaveDays,
      joinedOn: joined,
      staffId: staffId,
      createdAt: at,
    );
  }

  Worker copyWith({
    String? name,
    String? phone,
    Map<String, PayRate>? rates,
    int? leaveDays,
    DateTime? joinedOn,
    DateTime? leftOn,
    bool back = false,
    String? staffId,
    bool unlink = false,
  }) =>
      Worker(
        id: id,
        name: name?.trim() ?? this.name,
        phone: phone?.trim() ?? this.phone,
        rates: rates ?? this.rates,
        leaveDays: leaveDays ?? this.leaveDays,
        joinedOn: joinedOn ?? this.joinedOn,
        leftOn: back ? null : leftOn ?? this.leftOn,
        staffId: unlink ? null : staffId ?? this.staffId,
        createdAt: createdAt,
      );

  /// The same person earning [rate] from [month] on.
  Worker withRate(PayRate rate, DateTime month) {
    final key = monthKey(month);
    return copyWith(rates: {
      for (final e in rates.entries)
        if (e.key.compareTo(key) < 0) e.key: e.value,
      key: rate,
    });
  }

  PayRate rateFor(DateTime month) {
    final key = monthKey(month);
    final keys = rates.keys.toList()..sort();
    if (keys.isEmpty) return const PayRate(PayKind.monthly, 0);
    return rates[keys.lastWhere((k) => k.compareTo(key) <= 0,
        orElse: () => keys.first)]!;
  }

  /// First month that counts for pay.
  DateTime get payFrom {
    final first = joinedOn.isAfter(createdAt) ? joinedOn : createdAt;
    return DateTime(first.year, first.month);
  }

  bool worksOn(DateTime day) {
    final d = dayOf(day);
    final left = leftOn;
    return !d.isBefore(dayOf(joinedOn)) &&
        (left == null || !d.isAfter(dayOf(left)));
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'rates': {for (final e in rates.entries) e.key: e.value.toMap()},
        'leave_days': leaveDays,
        'joined': dayKey(joinedOn),
        if (leftOn != null) 'left': dayKey(leftOn!),
        if (staffId != null) 'staff_id': staffId,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Worker.fromMap(Map map) {
    final rates = map['rates'];
    final created = DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as num?)?.toInt() ?? 0);
    return Worker(
      id: '${map['id']}',
      name: '${map['name'] ?? ''}',
      phone: '${map['phone'] ?? ''}',
      rates: {
        if (rates is Map)
          for (final e in rates.entries)
            if (e.value is Map) '${e.key}': PayRate.fromMap(e.value as Map),
      },
      leaveDays: (map['leave_days'] as num?)?.toInt() ?? 0,
      joinedOn: DateTime.tryParse('${map['joined']}') ?? dayOf(created),
      leftOn: DateTime.tryParse('${map['left']}'),
      staffId: map['staff_id'] as String?,
      createdAt: created,
    );
  }

  @override
  List<Object?> get props => [
        id,
        name,
        phone,
        rates,
        leaveDays,
        joinedOn,
        leftOn,
        staffId,
        createdAt,
      ];
}

enum DayStatus {
  present('Present'),
  half('Half day'),
  leave('Leave'),
  absent('Absent');

  /// The English word, as kept in the activity log.
  final String stored;

  const DayStatus(this.stored);

  String get label => tr(stored);
}

/// One person's day. There is one per person per day, so marking the same
/// day on two phones doesn't count twice.
class Attendance extends Equatable {
  final String workerId;
  final DateTime day;
  final DayStatus status;
  final DateTime? inAt;
  final DateTime? outAt;

  /// Who marked it.
  final String byName;

  Attendance({
    required this.workerId,
    required DateTime day,
    this.status = DayStatus.present,
    this.inAt,
    this.outAt,
    this.byName = '',
  }) : day = dayOf(day);

  static String idFor(String workerId, DateTime day) =>
      '${workerId}_${dayKey(day)}';

  String get id => idFor(workerId, day);

  /// Clocked in and not out yet.
  bool get isOpen => inAt != null && outAt == null;

  Duration? get worked {
    final start = inAt, end = outAt;
    if (start == null || end == null || end.isBefore(start)) return null;
    return end.difference(start);
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'worker_id': workerId,
        'day': dayKey(day),
        'status': status.name,
        if (inAt != null) 'in': inAt!.millisecondsSinceEpoch,
        if (outAt != null) 'out': outAt!.millisecondsSinceEpoch,
        'by': byName,
      };

  static Attendance? fromMap(Map map) {
    final day = DateTime.tryParse('${map['day']}');
    if (day == null) return null;
    DateTime? at(Object? v) =>
        v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    return Attendance(
      workerId: '${map['worker_id']}',
      day: day,
      status:
          DayStatus.values.where((s) => s.name == map['status']).firstOrNull ??
              DayStatus.present,
      inAt: at(map['in']),
      outAt: at(map['out']),
      byName: '${map['by'] ?? ''}',
    );
  }

  @override
  List<Object?> get props => [workerId, day, status, inAt, outAt, byName];
}

/// A bonus, or money taken off someone's pay. No cash moves: it changes
/// what is owed for [month].
class PayAdjustment extends Equatable {
  final String id;
  final String workerId;

  /// "2026-12".
  final String month;

  /// Above zero for a bonus, below for money taken off.
  final double amount;
  final String note;
  final DateTime time;
  final String byName;

  const PayAdjustment({
    required this.id,
    required this.workerId,
    required this.month,
    required this.amount,
    this.note = '',
    required this.time,
    this.byName = '',
  });

  bool get isBonus => amount > 0;

  Map<String, dynamic> toMap() => {
        'id': id,
        'worker_id': workerId,
        'month': month,
        'amount': amount,
        'note': note,
        'at': time.millisecondsSinceEpoch,
        'by': byName,
      };

  factory PayAdjustment.fromMap(Map map) => PayAdjustment(
        id: '${map['id']}',
        workerId: '${map['worker_id']}',
        month: '${map['month']}',
        amount: (map['amount'] as num?)?.toDouble() ?? 0,
        note: '${map['note'] ?? ''}',
        time: DateTime.fromMillisecondsSinceEpoch(
            (map['at'] as num?)?.toInt() ?? 0),
        byName: '${map['by'] ?? ''}',
      );

  @override
  List<Object?> get props => [id, workerId, month, amount, note, time, byName];
}
