import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/qty.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../work_store.dart';
import '../worker.dart';

/// Icon and colours of a day's mark.
(IconData, Color, Color) dayStyle(PosColors colors, DayStatus? status) =>
    switch (status) {
      DayStatus.present => (
          Icons.check_rounded,
          colors.success,
          colors.successSoft
        ),
      DayStatus.half => (
          Icons.timelapse_rounded,
          colors.warning,
          colors.warningSoft
        ),
      DayStatus.leave => (
          Icons.beach_access_outlined,
          colors.accent,
          colors.accentSoft
        ),
      DayStatus.absent => (
          Icons.close_rounded,
          colors.danger,
          colors.dangerSoft
        ),
      null => (Icons.remove_rounded, colors.textMuted, colors.stepperBg),
    };

/// Above a calendar column; 0 is Monday. Swahili day names are long, so
/// the short forms people write are used.
String _weekday(int i) => L10n.isSwahili
    ? const ['J3', 'J4', 'J5', 'Alh', 'Ij', 'J1', 'J2'][i]
    // 1 January 2024 was a Monday.
    : DateFormat('E').format(DateTime(2024, 1, 1 + i));

String clockLabel(DateTime t) => DateFormat('HH:mm').format(t);

/// "8 h 30 min".
String hoursLabel(Duration d) {
  final h = d.inMinutes ~/ 60, m = d.inMinutes % 60;
  if (h == 0) return tr('{m} min', {'m': m});
  return m == 0 ? tr('{h} h', {'h': h}) : tr('{h} h {m} min', {'h': h, 'm': m});
}

/// "22 days", "1 day", "2.5 days".
String daysLabel(double days) => trnQty(days, '{n} day', '{n} days');

/// "08:02 – 17:30 · 9 h 28 min" or "In since 08:02"; null without times.
String? timesLabel(Attendance a) {
  final start = a.inAt;
  if (start == null) return null;
  final end = a.outAt;
  if (end == null) return tr('In since {time}', {'time': clockLabel(start)});
  final worked = a.worked;
  return [
    '${clockLabel(start)} – ${clockLabel(end)}',
    if (worked != null) hoursLabel(worked),
  ].join(' · ');
}

/// "TZS 300,000 a month".
String rateLabel(PayRate rate) => rate.kind == PayKind.monthly
    ? tr('{amount} a month', {'amount': formatTzs(rate.amount)})
    : tr('{amount} a day', {'amount': formatTzs(rate.amount)});

/// Present, half day, leave and absent next to each other. Tapping the
/// chosen one again clears it.
class StatusPicker extends StatelessWidget {
  final DayStatus? value;
  final ValueChanged<DayStatus?> onChanged;

  /// Tells the rows of a list apart in tests.
  final String name;

  const StatusPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.name = 'day',
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      children: [
        for (final (i, s) in DayStatus.values.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _option(context, colors, s)),
        ],
      ],
    );
  }

  Widget _option(BuildContext context, PosColors colors, DayStatus s) {
    final on = s == value;
    final (icon, color, soft) = dayStyle(colors, s);
    return Semantics(
      button: true,
      selected: on,
      label: s.label,
      excludeSemantics: true,
      child: Material(
        key: ValueKey('$name-${s.name}'),
        color: on ? soft : colors.stepperBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          side: BorderSide(color: on ? color : Colors.transparent, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Haptics.select();
            onChanged(on ? null : s);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              children: [
                Icon(icon, size: 20, color: on ? color : colors.textSecondary),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    s.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: on ? color : colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A month of days coloured by how they were marked.
class MonthGrid extends StatelessWidget {
  final DateTime month;
  final Worker worker;
  final Map<int, Attendance> marks;
  final DateTime today;

  /// Null when days can only be looked at.
  final ValueChanged<DateTime>? onDay;

  const MonthGrid({
    super.key,
    required this.month,
    required this.worker,
    required this.marks,
    required this.today,
    this.onDay,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // Weeks start on Monday.
    final first = DateTime(month.year, month.month);
    final blanks = first.weekday - 1;
    final count = daysInMonth(month);
    final weeks = ((blanks + count) / 7).ceil();
    return SectionCard(
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _weekday(i),
                      maxLines: 1,
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var w = 0; w < weeks; w++)
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(child: _cell(colors, w * 7 + i - blanks + 1, count)),
              ],
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (final s in DayStatus.values)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(dayStyle(colors, s).$1,
                        size: 15, color: dayStyle(colors, s).$2),
                    const SizedBox(width: 4),
                    Text(s.label,
                        style: TextStyle(
                            fontSize: 12.5, color: colors.textSecondary)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(PosColors colors, int day, int count) {
    if (day < 1 || day > count) return const SizedBox(height: 46);
    final date = DateTime(month.year, month.month, day);
    final mark = marks[day];
    final isToday = date == dayOf(today);
    final open =
        onDay != null && !date.isAfter(dayOf(today)) && worker.worksOn(date);
    final (icon, color, soft) = dayStyle(colors, mark?.status);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: open,
        label: [
          DateFormat('d MMMM').format(date),
          if (mark != null) mark.status.label,
        ].join(', '),
        excludeSemantics: true,
        child: Material(
          key: ValueKey('cal-$day'),
          color: mark == null ? Colors.transparent : soft,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
                color: isToday ? colors.accent : Colors.transparent,
                width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open ? () => onDay!(date) : null,
            child: SizedBox(
              height: 42,
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$day',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: mark != null
                            ? color
                            : worker.worksOn(date) && !date.isAfter(today)
                                ? colors.textPrimary
                                : colors.textMuted,
                      ),
                    ),
                    if (mark != null) Icon(icon, size: 13, color: color),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Changes [day]: how it was marked and when they came and left.
Future<void> editDay(BuildContext context, Worker worker, DateTime day) =>
    showAppSheet<void>(
      context: context,
      title: worker.name,
      subtitle: DateFormat('EEEE, d MMMM').format(day),
      builder: (_) => _DayBody(worker: worker, day: day),
    );

class _DayBody extends StatefulWidget {
  final Worker worker;
  final DateTime day;

  const _DayBody({required this.worker, required this.day});

  @override
  State<_DayBody> createState() => _DayBodyState();
}

class _DayBodyState extends State<_DayBody> {
  late final Attendance? _old = WorkStore.dayFor(widget.worker.id, widget.day);
  late DayStatus? _status = _old?.status;
  late DateTime? _in = _old?.inAt;
  late DateTime? _out = _old?.outAt;

  bool get _here => _status == DayStatus.present || _status == DayStatus.half;

  Future<void> _pick({required bool arrival}) async {
    final old = arrival ? _in : _out;
    final picked = await showTimePicker(
      context: context,
      initialTime:
          TimeOfDay.fromDateTime(old ?? DateTime(2024, 1, 1, arrival ? 8 : 17)),
      helpText: arrival ? tr('Came at') : tr('Left at'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final d = widget.day;
    setState(() {
      if (arrival) {
        _in = DateTime(d.year, d.month, d.day, picked.hour, picked.minute);
      } else {
        _out = DateTime(d.year, d.month, d.day, picked.hour, picked.minute);
      }
      _fixOut();
    });
  }

  /// Leaving earlier than coming means the shift ran past midnight.
  void _fixOut() {
    final start = _in, end = _out;
    if (start == null || end == null) return;
    final d = widget.day;
    final sameDay = DateTime(d.year, d.month, d.day, end.hour, end.minute);
    _out = sameDay.isAfter(start)
        ? sameDay
        : DateTime(d.year, d.month, d.day + 1, end.hour, end.minute);
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    await WorkStore.mark(widget.worker, widget.day, _status,
        inAt: _in, outAt: _out);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final start = _in, end = _out;
    Widget time(String title, IconData icon, DateTime? at,
            {required bool arrival}) =>
        MenuTile(
          key: ValueKey(arrival ? 'came-at' : 'left-at'),
          icon: icon,
          title: title,
          value: at == null ? tr('Not set') : clockLabel(at),
          showChevron: at == null,
          trailing: at == null
              ? null
              : IconButton(
                  tooltip: tr('Clear'),
                  onPressed: () => setState(() {
                    if (arrival) _in = null;
                    _out = null;
                  }),
                  icon: Icon(Icons.close_rounded,
                      size: 20, color: colors.textSecondary),
                ),
          onTap: () => _pick(arrival: arrival),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatusPicker(
            name: 'edit',
            value: _status,
            onChanged: (s) => setState(() => _status = s),
          ),
          Reveal(
            visible: _here,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: MenuGroup(children: [
                time(tr('Came at'), Icons.login_rounded, start, arrival: true),
                if (start != null)
                  time(tr('Left at'), Icons.logout_rounded, end,
                      arrival: false),
              ]),
            ),
          ),
          if (_old?.byName.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 4),
              child: Text(
                tr('Marked by {name}', {'name': _old!.byName}),
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: tr('Save'),
            icon: Icons.check_rounded,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
