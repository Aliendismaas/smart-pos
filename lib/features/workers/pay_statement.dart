import '../expenses/domain/entities/expense.dart';
import 'worker.dart';

/// What one person earned in a month, what they got, and what is left.
///
/// Nothing here is stored: it is worked out from attendance, bonuses and
/// the salary payments, which are ordinary expenses with
/// [Expense.workerId] set. Two phones can't disagree about it.
class PayStatement {
  final DateTime month;
  final PayRate rate;

  /// Left over from earlier months; below zero when too much was paid.
  final double carried;

  /// The month's salary before days off, or the days' wages.
  final double base;

  /// Taken off a monthly salary for days not worked.
  final double daysOff;

  /// Days [daysOff] is for; a half day is 0.5.
  final double unpaidDays;

  /// Days worked (a half day is 0.5).
  final double daysWorked;
  final int present;
  final int half;
  final int absent;
  final int leave;

  final double bonus;
  final double takenOff;
  final double advances;
  final double paid;

  /// Part of [left] that was paid with a later month's salary.
  final double paidLater;

  const PayStatement({
    required this.month,
    required this.rate,
    this.carried = 0,
    this.base = 0,
    this.daysOff = 0,
    this.unpaidDays = 0,
    this.daysWorked = 0,
    this.present = 0,
    this.half = 0,
    this.absent = 0,
    this.leave = 0,
    this.bonus = 0,
    this.takenOff = 0,
    this.advances = 0,
    this.paid = 0,
    this.paidLater = 0,
  });

  double get earned => base - daysOff;

  /// What the month ended with and the next one starts with; below zero
  /// when they got more than they earned.
  double get left => carried + earned + bonus - takenOff - advances - paid;

  /// Still to pay today for this month and the ones before it.
  double get owed => left - paidLater;

  /// [month]'s statement for [worker], with what earlier months left over.
  factory PayStatement.compute({
    required Worker worker,
    required DateTime month,
    required Iterable<Attendance> attendance,
    Iterable<PayAdjustment> adjustments = const [],
    Iterable<Expense> payments = const [],
  }) {
    final marks = <String, List<Attendance>>{};
    for (final a in attendance) {
      if (a.workerId == worker.id && worker.worksOn(a.day)) {
        (marks[monthKey(a.day)] ??= []).add(a);
      }
    }
    final extra = <String, List<double>>{};
    for (final a in adjustments) {
      if (a.workerId == worker.id) (extra[a.month] ??= []).add(a.amount);
    }
    final paid = <String, double>{}, advances = <String, double>{};
    for (final p in payments) {
      if (p.workerId != worker.id) continue;
      final key = p.payMonth ?? monthKey(p.dateTime);
      final into = p.isAdvance ? advances : paid;
      into[key] = (into[key] ?? 0) + p.amount;
    }

    PayStatement of(DateTime m, double carried, {double later = 0}) {
      final key = monthKey(m);
      return _month(
        worker,
        m,
        marks[key] ?? const [],
        counts: !m.isBefore(worker.payFrom),
        carried: carried,
        adjustments: extra[key] ?? const [],
        advances: advances[key] ?? 0,
        paid: paid[key] ?? 0,
        later: later,
      );
    }

    final wanted = DateTime(month.year, month.month);
    var carried = 0.0;
    for (var m = worker.payFrom;
        m.isBefore(wanted);
        m = DateTime(m.year, m.month + 1)) {
      carried = of(m, carried).left;
    }
    final key = monthKey(wanted);
    return of(wanted, carried,
        later: paid.entries
            .where((e) => e.key.compareTo(key) > 0)
            .fold(0, (sum, e) => sum + e.value));
  }

  static PayStatement _month(
    Worker worker,
    DateTime month,
    List<Attendance> marks, {
    required bool counts,
    required double carried,
    required List<double> adjustments,
    required double advances,
    required double paid,
    required double later,
  }) {
    int count(DayStatus s) => marks.where((m) => m.status == s).length;
    final present = count(DayStatus.present);
    final half = count(DayStatus.half);
    final absent = count(DayStatus.absent);
    final leave = count(DayStatus.leave);
    final paidLeave = leave < worker.leaveDays ? leave : worker.leaveDays;
    final rate = worker.rateFor(month);
    final days = daysInMonth(month);

    var base = 0.0, off = 0.0, offDays = 0.0;
    if (counts && rate.kind == PayKind.daily) {
      base = rate.amount * (present + half * 0.5 + paidLeave);
    } else if (counts) {
      // Joining or leaving part way pays for the days in between.
      var employed = 0;
      for (var d = 1; d <= days; d++) {
        if (worker.worksOn(DateTime(month.year, month.month, d))) employed++;
      }
      base = rate.amount * employed / days;
      offDays = absent + half * 0.5 + (leave - paidLeave);
      off = rate.amount / days * offDays;
      if (off > base) off = base;
    }
    var bonus = 0.0, takenOff = 0.0;
    for (final a in adjustments) {
      a > 0 ? bonus += a : takenOff -= a;
    }
    final s = PayStatement(
      month: month,
      rate: rate,
      carried: carried,
      base: base.roundToDouble(),
      daysOff: off.roundToDouble(),
      unpaidDays: offDays,
      daysWorked: present + half * 0.5,
      present: present,
      half: half,
      absent: absent,
      leave: leave,
      bonus: bonus,
      takenOff: takenOff,
      advances: advances,
      paid: paid,
    );
    if (later <= 0 || s.left <= 0) return s;
    return s._settled(later < s.left ? later : s.left);
  }

  PayStatement _settled(double amount) => PayStatement(
        month: month,
        rate: rate,
        carried: carried,
        base: base,
        daysOff: daysOff,
        unpaidDays: unpaidDays,
        daysWorked: daysWorked,
        present: present,
        half: half,
        absent: absent,
        leave: leave,
        bonus: bonus,
        takenOff: takenOff,
        advances: advances,
        paid: paid,
        paidLater: amount,
      );
}
