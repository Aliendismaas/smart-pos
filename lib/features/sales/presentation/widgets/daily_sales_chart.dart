import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/pos_colors.dart';

/// Bar per day of [month]. Today's bar is highlighted. Axis labels use the
/// compact form (12K, 1.5M, 5B) so big totals never overflow the axis.
class DailySalesChart extends StatelessWidget {
  final Map<int, double> dailySales;
  final DateTime month;
  final PosColors colors;

  const DailySalesChart({
    super.key,
    required this.dailySales,
    required this.month,
    required this.colors,
  });

  static final NumberFormat _compact = NumberFormat.compact();
  static final NumberFormat _money = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    final daysInMonth = DateUtils.getDaysInMonth(month.year, month.month);
    final today = DateTime.now();
    final isCurrentMonth =
        today.year == month.year && today.month == month.month;
    final maxVal = dailySales.values.fold<double>(0, (a, b) => a > b ? a : b);
    final top = maxVal > 0 ? maxVal * 1.15 : 1.0;
    final interval = top / 3;
    final labelEvery = daysInMonth > 20 ? 5 : 3;

    final labelStyle = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary,
    );

    final bars = List.generate(daysInMonth, (i) {
      final day = i + 1;
      final isToday = isCurrentMonth && day == today.day;
      return BarChartGroupData(
        x: day,
        barRods: [
          BarChartRodData(
            toY: dailySales[day] ?? 0,
            width: daysInMonth > 20 ? 6 : 10,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            color: isToday
                ? colors.accent
                : colors.accent.withValues(alpha: colors.isDark ? 0.45 : 0.35),
          ),
        ],
      );
    });

    return SizedBox(
      height: 190,
      child: BarChart(
        BarChartData(
          maxY: top,
          minY: 0,
          barGroups: bars,
          alignment: BarChartAlignment.spaceBetween,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: interval,
            getDrawingHorizontalLine: (_) => FlLine(
              color: colors.border,
              strokeWidth: 1,
              dashArray: const [4, 4],
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 38,
                interval: interval,
                getTitlesWidget: (value, meta) {
                  // Skip the top label: it collides with the chart edge.
                  if (value >= meta.max) return const SizedBox.shrink();
                  return SideTitleWidget(
                    axisSide: meta.axisSide,
                    space: 6,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(_compact.format(value), style: labelStyle),
                    ),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final day = value.toInt();
                  if (day != 1 && day % labelEvery != 0) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    axisSide: meta.axisSide,
                    space: 4,
                    child: Text('$day', style: labelStyle),
                  );
                },
              ),
            ),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => const Color(0xFF0F172A),
              tooltipRoundedRadius: 10,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (group, _, rod, __) => BarTooltipItem(
                '${DateFormat('d MMM').format(DateTime(month.year, month.month, group.x))}\n',
                const TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
                children: [
                  TextSpan(
                    text: 'TZS ${_money.format(rod.toY)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
