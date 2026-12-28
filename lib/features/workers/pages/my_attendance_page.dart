import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/detail_parts.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/total_card.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../inventory/presentation/widgets/stock_ui.dart';
import '../../staff/staff.dart';
import '../work_store.dart';
import '../worker.dart';
import 'work_ui.dart';

/// Clocks the signed-in person in or out and says so.
Future<void> clockMe(BuildContext context, Worker me) async {
  final wasIn = WorkStore.openDay(me.id) != null;
  final day =
      wasIn ? await WorkStore.clockOut(me) : await WorkStore.clockIn(me);
  if (day == null || !context.mounted) return;
  Haptics.tap();
  final worked = day.worked;
  showStockMessage(
      context,
      wasIn
          ? tr('Clocked out. You worked {hours}.',
              {'hours': hoursLabel(worked ?? Duration.zero)})
          : tr('Clocked in at {time}', {'time': clockLabel(day.inAt!)}));
}

/// The signed-in person's own clock and days. Route: /my-attendance.
class MyAttendancePage extends StatefulWidget implements DesktopLayout {
  const MyAttendancePage({super.key});

  @override
  State<MyAttendancePage> createState() => _MyAttendancePageState();
}

class _MyAttendancePageState extends State<MyAttendancePage> {
  late DateTime _month = monthOf(WorkStore.now());

  Future<void> _pickMonth() async {
    final picked =
        await showMonthPicker(context, selected: _month, now: WorkStore.now());
    if (picked != null && mounted) setState(() => _month = picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    if (DesktopScope.of(context)) {
      return ListenableBuilder(
        listenable:
            Listenable.merge([WorkStore.changes, StaffSession.instance]),
        builder: (context, _) => _desktop(context, WorkStore.mine),
      );
    }
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('My attendance')),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge(
                    [WorkStore.changes, StaffSession.instance]),
                builder: (context, _) {
                  final me = WorkStore.mine;
                  return me == null
                      ? Center(
                          child: EmptyState(
                            icon: Icons.schedule_rounded,
                            title: tr("You don't clock in yet"),
                            message: tr('Ask the owner to add you under '
                                'Attendance & salary, with your PIN login.'),
                          ),
                        )
                      : _body(context, me);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Worker me) {
    final colors = PosColors.of(context);
    final now = WorkStore.now();
    final open = WorkStore.openDay(me.id);
    final today = WorkStore.dayFor(me.id, now);
    final key = monthKey(_month);
    final days = WorkStore.attendance()
        .where((a) => a.workerId == me.id && monthKey(a.day) == key)
        .toList()
      ..sort((a, b) => b.day.compareTo(a.day));
    final done = open == null && today?.outAt != null;
    return ListView(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
          MediaQuery.paddingOf(context).bottom + 24),
      children: [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                DateFormat('EEEE, d MMMM').format(now),
                style: TextStyle(
                    fontSize: 14, color: Colors.white.withValues(alpha: 0.85)),
              ),
              const SizedBox(height: 4),
              Text(
                open != null
                    ? tr('In since {time}', {'time': clockLabel(open.inAt!)})
                    : done
                        ? tr('Done for today')
                        : tr('Not clocked in'),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              if (done)
                Text(
                  timesLabel(today!) ?? '',
                  style: TextStyle(
                      fontSize: 14.5,
                      color: Colors.white.withValues(alpha: 0.9)),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          key: const ValueKey('clock-me'),
          label: open != null
              ? tr('Clock out')
              : done
                  ? tr('Back at work')
                  : tr('Clock in'),
          icon: open != null ? Icons.logout_rounded : Icons.login_rounded,
          style: done ? AppButtonStyle.tonal : AppButtonStyle.primary,
          height: 60,
          onPressed: () => clockMe(context, me),
        ),
        SectionTitle(
          DateFormat('MMMM y').format(_month),
          actionLabel: tr('Choose month'),
          onAction: _pickMonth,
        ),
        MonthGrid(
          month: _month,
          worker: me,
          marks: {for (final a in days) a.day.day: a},
          today: now,
        ),
        if (days.any((a) => a.inAt != null)) ...[
          SectionTitle(tr('Times')),
          MenuGroup(children: [
            for (final a in days)
              if (a.inAt != null)
                MenuTile(
                  icon: dayStyle(colors, a.status).$1,
                  title: DateFormat('EEE, d MMM').format(a.day),
                  subtitle: timesLabel(a),
                  iconColor: dayStyle(colors, a.status).$2,
                  iconBackground: dayStyle(colors, a.status).$3,
                  showChevron: false,
                ),
          ]),
        ],
      ],
    );
  }

  /// On a computer: the clock button in the bar, the month in numbers,
  /// then the calendar beside the times.
  Widget _desktop(BuildContext context, Worker? me) {
    final colors = PosColors.of(context);
    if (me == null) {
      return DetailScaffold(
        listKey: const ValueKey('my-attendance-page'),
        header: DetailHeader(title: tr('My attendance'), backTo: '/home'),
        children: [
          const SizedBox(height: 60),
          EmptyState(
            icon: Icons.schedule_rounded,
            title: tr("You don't clock in yet"),
            message: tr('Ask the owner to add you under '
                'Attendance & salary, with your PIN login.'),
          ),
        ],
      );
    }
    final now = WorkStore.now();
    final open = WorkStore.openDay(me.id);
    final today = WorkStore.dayFor(me.id, now);
    final key = monthKey(_month);
    final days = WorkStore.attendance()
        .where((a) => a.workerId == me.id && monthKey(a.day) == key)
        .toList()
      ..sort((a, b) => b.day.compareTo(a.day));
    final done = open == null && today?.outAt != null;
    final worked = days.fold<double>(
        0,
        (sum, a) =>
            sum +
            switch (a.status) {
              DayStatus.present => 1,
              DayStatus.half => 0.5,
              _ => 0,
            });
    final off = days
        .where((a) =>
            a.status == DayStatus.leave || a.status == DayStatus.absent)
        .length;
    final hours = days
        .map((a) => a.worked ?? Duration.zero)
        .fold(Duration.zero, (sum, d) => sum + d);
    final timed = [for (final a in days) if (a.inAt != null) a];

    final (statusText, statusColor, statusBg) = open != null
        ? (tr('Clocked in'), colors.success, colors.successSoft)
        : done
            ? (tr('Done for today'), colors.accent, colors.accentSoft)
            : (tr('Not clocked in'), colors.warning, colors.warningSoft);

    return DetailScaffold(
      listKey: const ValueKey('my-attendance-page'),
      header: DetailHeader(
        title: tr('My attendance'),
        backTo: '/home',
        tag: DetailTag(
            label: statusText, color: statusColor, background: statusBg),
        actions: [
          BarAction(
            key: const ValueKey('my-month'),
            icon: Icons.calendar_month_outlined,
            label: DateFormat('MMM y').format(_month),
            onTap: _pickMonth,
          ),
        ],
        primary: BarAction(
          key: const ValueKey('clock-me'),
          icon: open != null ? Icons.logout_rounded : Icons.login_rounded,
          label: open != null
              ? tr('Clock out')
              : done
                  ? tr('Back at work')
                  : tr('Clock in'),
          onTap: () => clockMe(context, me),
        ),
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('my-today'),
            icon: Icons.today_outlined,
            title: DateFormat('EEEE, d MMMM').format(now),
            value: open != null
                ? tr('In since {time}', {'time': clockLabel(open.inAt!)})
                : done
                    ? tr('Done for today')
                    : tr('Not clocked in'),
            note: done ? timesLabel(today!) : null,
            color: colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('my-worked'),
            icon: Icons.event_available_outlined,
            title: tr('Worked'),
            value: daysLabel(worked),
            note: DateFormat('MMMM y').format(_month),
            color: colors.success,
          ),
          TotalCard(
            key: const ValueKey('my-off'),
            icon: Icons.event_busy_outlined,
            title: tr('Days off'),
            value: '$off',
            color: colors.warning,
          ),
          TotalCard(
            key: const ValueKey('my-clocked'),
            icon: Icons.schedule_rounded,
            title: tr('Clocked'),
            value: hours == Duration.zero ? '—' : hoursLabel(hours),
            color: colors.accent,
          ),
        ]),
        const SizedBox(height: 20),
        DetailColumns(
          main: DetailPanel(
            key: const ValueKey('my-days'),
            title: DateFormat('MMMM y').format(_month),
            child: MonthGrid(
              month: _month,
              worker: me,
              marks: {for (final a in days) a.day.day: a},
              today: now,
            ),
          ),
          side: DetailPanel(
            key: const ValueKey('my-times'),
            title: tr('Times'),
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
            child: timed.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                    child: Text(tr('No times this month yet.'),
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textSecondary)),
                  )
                : Column(
                    children: [
                      for (final a in timed)
                        MenuTile(
                          icon: dayStyle(colors, a.status).$1,
                          title: DateFormat('EEE, d MMM').format(a.day),
                          subtitle: timesLabel(a),
                          iconColor: dayStyle(colors, a.status).$2,
                          iconBackground: dayStyle(colors, a.status).$3,
                          showChevron: false,
                        ),
                    ],
                  ),
          ),
          sideWidth: 380,
          twoColumnsFrom: 1000,
        ),
      ],
    );
  }
}

/// On the home tab until the signed-in person has clocked in today.
class ClockInCard extends StatelessWidget {
  const ClockInCard({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ListenableBuilder(
      listenable: WorkStore.changes,
      builder: (context, _) {
        final me = WorkStore.mine;
        if (me == null ||
            WorkStore.openDay(me.id) != null ||
            WorkStore.dayFor(me.id, WorkStore.now()) != null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: SectionCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            onTap: () => context.push('/my-attendance'),
            child: Row(
              children: [
                const IconChip(icon: Icons.schedule_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr('Starting work, {name}?', {'name': me.name}),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // At the end of the row; smaller only on a tiny screen.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: AppButton(
                      key: const ValueKey('home-clock-in'),
                      label: tr('Clock in'),
                      expand: false,
                      height: 42,
                      onPressed: () => clockMe(context, me),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
