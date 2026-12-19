import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/day_box.dart';
import '../safety/activity_log.dart';
import '../safety/recycle_bin.dart';
import '../staff/staff.dart';
import 'worker.dart';

/// Workers (`w:`), their days (`d:`) and bonuses (`y:`), as maps in the
/// `day_book` box and synced.
abstract final class WorkStore {
  /// Clock (replaced in tests).
  static DateTime Function() now = DateTime.now;

  /// After this long, an open day was never clocked out of: the next tap is
  /// a new day. Long enough for a night shift.
  static const longestShift = Duration(hours: 14);

  /// Anything here changed, on this phone or another.
  static Listenable get changes => DayBox.changes;

  static String get _me => StaffSession.instance.current?.name ?? '';

  // ── Workers ──

  /// By name; people who left come last.
  static List<Worker> workers() => DayBox.all('w:').map(Worker.fromMap).toList()
    ..sort((a, b) {
      if ((a.leftOn == null) != (b.leftOn == null)) {
        return a.leftOn == null ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  static Worker? worker(String id) {
    final map = DayBox.get('w:$id');
    return map == null ? null : Worker.fromMap(map);
  }

  /// The worker signed in at the till now, if they clock in.
  static Worker? get mine {
    final me = StaffSession.instance.current;
    if (me == null) return null;
    final today = now();
    return workers()
        .where((w) => w.staffId == me.id && w.worksOn(today))
        .firstOrNull;
  }

  static Future<void> saveWorker(Worker w) async {
    final before = worker(w.id);
    await DayBox.put('w:${w.id}', w.toMap());
    final month = now();
    final was = before?.rateFor(month), rate = w.rateFor(month);
    String day(DateTime? d) => d == null ? '' : dayKey(d);
    await ActivityLog.add(
      before == null ? ActivityKind.workerAdded : ActivityKind.workerChanged,
      subject: w.name,
      changes: [
        if (before != null && before.name != w.name)
          (field: 'Name', from: before.name, to: w.name),
        if (was != rate) (field: 'Pay', from: was?.amount, to: rate.amount),
        if (before != null && before.leaveDays != w.leaveDays)
          (
            field: 'Paid leave days a month',
            from: before.leaveDays,
            to: w.leaveDays
          ),
        if (before != null && before.leftOn != w.leftOn)
          (field: 'Last day', from: day(before.leftOn), to: day(w.leftOn)),
      ],
    );
  }

  /// Their days and payments stay, and count again after a restore.
  static Future<void> deleteWorker(Worker w) async {
    if (DayBox.saves) {
      await RecycleBin.put(
          collection: 'workers', itemId: w.id, data: w.toMap(), name: w.name);
    }
    await DayBox.remove('w:${w.id}');
  }

  // ── Days ──

  static List<Attendance> attendance() =>
      DayBox.all('d:').map(Attendance.fromMap).nonNulls.toList();

  static Attendance? dayFor(String workerId, DateTime day) {
    final map = DayBox.get('d:${Attendance.idFor(workerId, day)}');
    return map == null ? null : Attendance.fromMap(map);
  }

  /// Marks [day], or clears it when [status] is null. Changing a day that
  /// is over, or one that was already marked, goes in the activity log.
  static Future<void> mark(
    Worker w,
    DateTime day,
    DayStatus? status, {
    DateTime? inAt,
    DateTime? outAt,
  }) async {
    final before = dayFor(w.id, day);
    final here = status == DayStatus.present || status == DayStatus.half;
    final after = status == null
        ? null
        : Attendance(
            workerId: w.id,
            day: day,
            status: status,
            inAt: here ? inAt : null,
            outAt: here && inAt != null ? outAt : null,
            byName: _me,
          );
    final sameTimes =
        before?.inAt == after?.inAt && before?.outAt == after?.outAt;
    if (before?.status == after?.status && sameTimes) return;
    if (after == null) {
      await DayBox.remove('d:${before!.id}');
    } else {
      await DayBox.put('d:${after.id}', after.toMap());
    }
    if (before == null && !dayOf(day).isBefore(dayOf(now()))) return;
    await ActivityLog.add(
      ActivityKind.attendanceChanged,
      subject: w.name,
      changes: [
        if (before?.status != after?.status)
          (
            field: 'Attendance',
            from: before?.status.stored ?? '',
            to: after?.status.stored ?? ''
          ),
        if (before?.inAt != after?.inAt)
          (
            field: 'Clocked in',
            from: _clock(before?.inAt),
            to: _clock(after?.inAt)
          ),
        if (before?.outAt != after?.outAt)
          (
            field: 'Clocked out',
            from: _clock(before?.outAt),
            to: _clock(after?.outAt)
          ),
      ],
      note: dayKey(day),
    );
  }

  static String _clock(DateTime? t) => t == null
      ? ''
      : '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';

  /// The day [workerId] is in the middle of: today's, or last night's when
  /// the shift ran past midnight. Null when not clocked in.
  static Attendance? openDay(String workerId) {
    final at = now();
    final today = dayFor(workerId, at);
    if (today?.inAt != null) return today!.isOpen ? today : null;
    final before = dayFor(workerId, DateTime(at.year, at.month, at.day - 1));
    if (before == null || !before.isOpen) return null;
    return at.difference(before.inAt!) < longestShift ? before : null;
  }

  static Future<Attendance> clockIn(Worker w) async {
    final open = openDay(w.id);
    if (open != null) return open;
    final at = now();
    final today = dayFor(w.id, at);
    final day = Attendance(
      workerId: w.id,
      day: at,
      status:
          today?.status == DayStatus.half ? DayStatus.half : DayStatus.present,
      // Coming back after clocking out keeps the first time in.
      inAt: today?.inAt ?? at,
      byName: _me,
    );
    await DayBox.put('d:${day.id}', day.toMap());
    return day;
  }

  static Future<Attendance?> clockOut(Worker w) async {
    final open = openDay(w.id);
    if (open == null) return null;
    final day = Attendance(
      workerId: w.id,
      day: open.day,
      status: open.status,
      inAt: open.inAt,
      outAt: now(),
      byName: _me,
    );
    await DayBox.put('d:${day.id}', day.toMap());
    return day;
  }

  // ── Bonuses and money taken off ──

  static List<PayAdjustment> adjustments() =>
      DayBox.all('y:').map(PayAdjustment.fromMap).toList()
        ..sort((a, b) => b.time.compareTo(a.time));

  static Future<void> adjust(Worker w, DateTime month, double amount,
      {String note = ''}) async {
    final a = PayAdjustment(
      id: const Uuid().v4(),
      workerId: w.id,
      month: monthKey(month),
      amount: amount,
      note: note.trim(),
      time: now(),
      byName: _me,
    );
    await DayBox.put('y:${a.id}', a.toMap());
    await ActivityLog.add(
        a.isBonus ? ActivityKind.bonusGiven : ActivityKind.payTakenOff,
        subject: w.name,
        amount: amount.abs(),
        note: a.note);
  }

  static Future<void> deleteAdjustment(PayAdjustment a) async {
    if (DayBox.saves) {
      await RecycleBin.put(
          collection: 'pay_adjustments',
          itemId: a.id,
          data: a.toMap(),
          name: worker(a.workerId)?.name ?? '',
          amount: a.amount.abs());
    }
    await DayBox.remove('y:${a.id}');
  }
}
