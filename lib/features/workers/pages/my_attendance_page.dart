import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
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
class MyAttendancePage extends StatefulWidget {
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
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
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
