import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../expenses/presentation/bloc/expense_bloc.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../staff/staff.dart';
import '../pay_statement.dart';
import '../work_store.dart';
import '../worker.dart';
import 'work_ui.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/total_card.dart';

part 'workers_desktop.dart';

/// Who came to work, day by day, and what is left to pay them.
/// Route: /workers.
class WorkersPage extends StatefulWidget implements DesktopLayout {
  const WorkersPage({super.key});

  @override
  State<WorkersPage> createState() => _WorkersPageState();
}

class _WorkersPageState extends State<WorkersPage> {
  late DateTime _day = dayOf(WorkStore.now());

  bool get _isToday => _day == dayOf(WorkStore.now());

  void _move(int days) =>
      setState(() => _day = DateTime(_day.year, _day.month, _day.day + days));

  Future<void> _pickDay() async {
    final today = dayOf(WorkStore.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
      helpText: tr('Show day'),
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  Future<void> _mark(Worker w, DayStatus? status) {
    final old = WorkStore.dayFor(w.id, _day);
    return WorkStore.mark(w, _day, status, inAt: old?.inAt, outAt: old?.outAt);
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopWorkers(this);
    final colors = PosColors.of(context);
    final mayPay = StaffSession.instance.can(Permission.managePay);
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: WorkStore.changes,
          builder: (context, _) {
            final everyone = WorkStore.workers();
            final team = everyone.where((w) => w.worksOn(_day)).toList();
            final gone = everyone.where((w) => w.leftOn != null).toList();
            final attendance = WorkStore.attendance();
            final marks = {
              for (final a in attendance)
                if (a.day == _day) a.workerId: a,
            };
            final adjustments = WorkStore.adjustments();
            final left = {
              if (mayPay)
                for (final w in everyone)
                  w.id: PayStatement.compute(
                    worker: w,
                    month: WorkStore.now(),
                    attendance: attendance,
                    adjustments: adjustments,
                    payments: expenses,
                  ).owed,
            };
            return Column(
              children: [
                InventoryHeader(
                  title: tr('Workers'),
                  actions: [
                    if (mayPay && everyone.isNotEmpty)
                      HeaderAction(
                        icon: Icons.person_add_alt_1_rounded,
                        tooltip: tr('Add worker'),
                        filled: true,
                        onPressed: () => context.push('/workers/edit'),
                      ),
                  ],
                ),
                Expanded(
                  child: everyone.isEmpty
                      ? _Empty(mayAdd: mayPay)
                      : ListView(
                          padding: EdgeInsets.fromLTRB(
                              AppSpacing.lg,
                              4,
                              AppSpacing.lg,
                              MediaQuery.paddingOf(context).bottom + 24),
                          children: [
                            _DayHero(
                              day: _day,
                              isToday: _isToday,
                              team: team,
                              marks: marks,
                              onMove: _move,
                              onPick: _pickDay,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            for (final w in team) ...[
                              _WorkerCard(
                                key: ValueKey('worker-${w.id}'),
                                worker: w,
                                mark: marks[w.id],
                                isToday: _isToday,
                                left: left[w.id],
                                onMark: (s) => _mark(w, s),
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            if (team.length > 1 &&
                                team.any((w) => marks[w.id] == null))
                              AppButton(
                                key: const ValueKey('all-present'),
                                label: marks.isEmpty
                                    ? tr('Everyone is here')
                                    : tr('Everyone else is here'),
                                icon: Icons.done_all_rounded,
                                style: AppButtonStyle.tonal,
                                onPressed: () async {
                                  for (final w in team) {
                                    if (marks[w.id] == null) {
                                      await _mark(w, DayStatus.present);
                                    }
                                  }
                                },
                              ),
                            if (team.isEmpty)
                              SectionCard(
                                child: EmptyState(
                                  icon: Icons.event_busy_outlined,
                                  title: tr('Nobody worked here yet'),
                                ),
                              ),
                            if (mayPay) _Total(left: left),
                            if (gone.isNotEmpty) ...[
                              SectionTitle(tr('No longer working here')),
                              MenuGroup(children: [
                                for (final w in gone)
                                  MenuTile(
                                    icon: Icons.person_off_outlined,
                                    title: w.name,
                                    subtitle: tr('Until {date}', {
                                      'date': DateFormat('d MMM y')
                                          .format(w.leftOn!),
                                    }),
                                    value: (left[w.id] ?? 0) >= 0.5
                                        ? formatTzs(left[w.id]!)
                                        : null,
                                    iconColor: colors.textMuted,
                                    iconBackground: colors.stepperBg,
                                    onTap: () =>
                                        context.push('/workers/${w.id}'),
                                  ),
                              ]),
                            ],
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final bool mayAdd;

  const _Empty({required this.mayAdd});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: EmptyState(
          icon: Icons.groups_2_outlined,
          title: tr('Nobody works here yet'),
          message: mayAdd
              ? tr('Add the people you pay, mark who came each day, and see '
                  'what is left to pay them at the end of the month.')
              : tr('The owner adds the people who work here.'),
          action: mayAdd
              ? AppButton(
                  label: tr('Add worker'),
                  icon: Icons.person_add_alt_1_rounded,
                  expand: false,
                  onPressed: () => context.push('/workers/edit'),
                )
              : null,
        ),
      ),
    );
  }
}

class _DayHero extends StatelessWidget {
  final DateTime day;
  final bool isToday;
  final List<Worker> team;
  final Map<String, Attendance> marks;
  final ValueChanged<int> onMove;
  final VoidCallback onPick;

  const _DayHero({
    required this.day,
    required this.isToday,
    required this.team,
    required this.marks,
    required this.onMove,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final status = [
      for (final w in team) marks[w.id]?.status,
    ];
    int count(DayStatus? s) => status.where((m) => m == s).length;
    final here = count(DayStatus.present) + count(DayStatus.half);
    Widget arrow(IconData icon, String tooltip, VoidCallback? onPressed) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: 0.16),
            disabledBackgroundColor: Colors.white.withValues(alpha: 0.06),
          ),
          icon: Icon(icon,
              color:
                  Colors.white.withValues(alpha: onPressed == null ? 0.35 : 1)),
        );
    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              arrow(Icons.chevron_left_rounded, tr('Day before'),
                  () => onMove(-1)),
              Expanded(
                child: Center(
                  child: HeroPill(
                    label: isToday
                        ? tr('Today · {date}',
                            {'date': DateFormat('EEE d MMM').format(day)})
                        : DateFormat('EEE, d MMM y').format(day),
                    trailingIcon: Icons.keyboard_arrow_down_rounded,
                    onTap: onPick,
                  ),
                ),
              ),
              arrow(Icons.chevron_right_rounded, tr('Day after'),
                  isToday ? null : () => onMove(1)),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            isToday ? tr('At work today') : tr('At work'),
            style: TextStyle(
                fontSize: 14, color: Colors.white.withValues(alpha: 0.85)),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              tr('{here} of {all}', {'here': here, 'all': team.length}),
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: HeroStatTile(
                  icon: Icons.beach_access_outlined,
                  value: '${count(DayStatus.leave)}',
                  label: tr('On leave'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: HeroStatTile(
                  icon: Icons.person_off_outlined,
                  value: '${count(DayStatus.absent)}',
                  label: tr('Absent'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: HeroStatTile(
                  icon: Icons.help_outline_rounded,
                  value: '${count(null)}',
                  label: tr('Not marked'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WorkerCard extends StatelessWidget {
  final Worker worker;
  final Attendance? mark;
  final bool isToday;

  /// Left to pay, when the person looking may see salaries.
  final double? left;
  final ValueChanged<DayStatus?> onMark;

  const _WorkerCard({
    super.key,
    required this.worker,
    required this.mark,
    required this.isToday,
    required this.left,
    required this.onMark,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final open = isToday ? WorkStore.openDay(worker.id) : null;
    final off =
        mark?.status == DayStatus.leave || mark?.status == DayStatus.absent;
    final times = open != null
        ? timesLabel(open)
        : mark == null
            ? null
            : timesLabel(mark!);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
      onTap: () => context.push('/workers/${worker.id}'),
      child: Column(
        children: [
          Row(
            children: [
              LetterAvatar(text: worker.name, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      worker.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (times != null || left != null)
                      Text(
                        times ??
                            (left! >= 0.5
                                ? tr('{amount} to pay',
                                    {'amount': formatTzs(left!)})
                                : tr('Nothing to pay')),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13.5, color: colors.textSecondary),
                      ),
                  ],
                ),
              ),
              if (isToday && !off)
                _ClockButton(worker: worker, open: open != null)
              else
                Icon(Icons.chevron_right_rounded, color: colors.textMuted),
            ],
          ),
          const SizedBox(height: 12),
          StatusPicker(
            name: worker.id,
            value: mark?.status,
            onChanged: onMark,
          ),
        ],
      ),
    );
  }
}

class _ClockButton extends StatelessWidget {
  final Worker worker;
  final bool open;

  const _ClockButton({required this.worker, required this.open});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AppButton(
          key: ValueKey('clock-${worker.id}'),
          label: open ? tr('Clock out') : tr('Clock in'),
          style: open ? AppButtonStyle.secondary : AppButtonStyle.tonal,
          expand: false,
          height: 40,
          onPressed: () =>
              open ? WorkStore.clockOut(worker) : WorkStore.clockIn(worker),
        ),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  final Map<String, double> left;

  const _Total({required this.left});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final total =
        left.values.where((v) => v > 0).fold<double>(0, (sum, v) => sum + v);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: MenuGroup(children: [
        MenuTile(
          icon: Icons.payments_outlined,
          title: tr('Salaries left to pay'),
          subtitle: tr('To the end of {month}',
              {'month': DateFormat('MMMM').format(WorkStore.now())}),
          value: formatTzs(total),
          iconColor: colors.coral,
          iconBackground: colors.coralSoft,
          showChevron: false,
        ),
      ]),
    );
  }
}
