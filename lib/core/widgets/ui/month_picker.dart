import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';
import 'sheets.dart';
import '../../../core/l10n/l10n.dart';

/// First day of [date]'s month.
DateTime monthOf(DateTime date) => DateTime(date.year, date.month);

/// Picks a month (as its first day). Months after [now] can't be picked.
Future<DateTime?> showMonthPicker(
  BuildContext context, {
  required DateTime selected,
  DateTime? now,
  String? title,
}) {
  return showAppSheet<DateTime>(
    context: context,
    title: title ?? tr('Choose month'),
    builder: (_) => _MonthPickerBody(
      selected: monthOf(selected),
      now: monthOf(now ?? DateTime.now()),
    ),
  );
}

class _MonthPickerBody extends StatefulWidget {
  final DateTime selected;
  final DateTime now;

  const _MonthPickerBody({required this.selected, required this.now});

  @override
  State<_MonthPickerBody> createState() => _MonthPickerBodyState();
}

class _MonthPickerBodyState extends State<_MonthPickerBody> {
  late int _year = widget.selected.year;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final canGoForward = _year < widget.now.year;

    Widget arrow(IconData icon, String tooltip, VoidCallback? onTap) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon,
              color: onTap == null ? colors.textMuted : colors.textPrimary),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              arrow(Icons.chevron_left_rounded, tr('Previous year'),
                  () => setState(() => _year--)),
              Expanded(
                child: Text(
                  '$_year',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              arrow(Icons.chevron_right_rounded, tr('Next year'),
                  canGoForward ? () => setState(() => _year++) : null),
            ],
          ),
          const SizedBox(height: 8),
          for (var row = 0; row < 4; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  for (var col = 0; col < 3; col++) ...[
                    if (col > 0) const SizedBox(width: 8),
                    Expanded(child: _month(context, row * 3 + col + 1)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _month(BuildContext context, int month) {
    final colors = PosColors.of(context);
    final date = DateTime(_year, month);
    final selected = date == widget.selected;
    final future = date.isAfter(widget.now);
    final label = DateFormat('MMM').format(date);
    return Semantics(
      button: true,
      selected: selected,
      label: DateFormat('MMMM y').format(date),
      excludeSemantics: true,
      child: Material(
        color: selected ? AppTheme.primaryColor : colors.stepperBg,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: future ? null : () => Navigator.of(context).pop(date),
          child: SizedBox(
            height: 48,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? Colors.white
                      : future
                          ? colors.textMuted
                          : colors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
