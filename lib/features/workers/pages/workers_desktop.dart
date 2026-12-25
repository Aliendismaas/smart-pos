part of 'workers_page.dart';

/// Attendance & salary on a computer: the day's numbers across the top,
/// each worker as a card to mark, and beside them what is left to pay and
/// who no longer works here.
class _DesktopWorkers extends StatelessWidget {
  final _WorkersPageState page;

  const _DesktopWorkers(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final mayPay = StaffSession.instance.can(Permission.managePay);
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    return Scaffold(
      backgroundColor: colors.panel,
      body: ListenableBuilder(
        listenable: WorkStore.changes,
        builder: (context, _) {
          final everyone = WorkStore.workers();
          final team = everyone.where((w) => w.worksOn(p._day)).toList();
          final gone = everyone.where((w) => w.leftOn != null).toList();
          final attendance = WorkStore.attendance();
          final marks = {
            for (final a in attendance)
              if (a.day == p._day) a.workerId: a,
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
          int count(DayStatus? s) =>
              team.where((w) => marks[w.id]?.status == s).length;
          final here = count(DayStatus.present) + count(DayStatus.half);
          final owed = left.values
              .where((v) => v > 0)
              .fold<double>(0, (sum, v) => sum + v);

          final header = DesktopPageHeader(
            icon: AppIcons.attendance,
            title: tr('Attendance & salary'),
            middle: everyone.isEmpty
                ? null
                : _DayBar(
                    // Shorter when the window is narrow.
                    label: MediaQuery.sizeOf(context).width < 1200
                        ? (p._isToday
                            ? tr('Today')
                            : DateFormat('EEE d MMM').format(p._day))
                        : p._isToday
                            ? tr('Today · {date}', {
                                'date': DateFormat('EEE d MMM').format(p._day)
                              })
                            : DateFormat('EEE, d MMM y').format(p._day),
                    onPrevious: () => p._move(-1),
                    onNext: p._isToday ? null : () => p._move(1),
                    onPick: p._pickDay,
                  ),
            primary: mayPay
                ? BarAction(
                    key: const ValueKey('workers-add'),
                    icon: Icons.person_add_alt_1_rounded,
                    label: tr('Add worker'),
                    onTap: () => context.push('/workers/edit'),
                  )
                : null,
          );
          if (everyone.isEmpty) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  Expanded(child: TableCard(child: _Empty(mayAdd: mayPay))),
                ],
              ),
            );
          }

          final totals = TotalGrid(children: [
            TotalCard(
              key: const ValueKey('workers-here'),
              icon: AppIcons.check,
              title: p._isToday ? tr('At work today') : tr('At work'),
              value: tr('{here} of {all}', {'here': here, 'all': team.length}),
              color: colors.success,
              tinted: true,
            ),
            TotalCard(
              key: const ValueKey('workers-away'),
              icon: Icons.beach_access_outlined,
              title: tr('On leave'),
              value: '${count(DayStatus.leave)}',
              note: tr('Absent: {n}', {'n': count(DayStatus.absent)}),
              color: colors.warning,
            ),
            TotalCard(
              key: const ValueKey('workers-unmarked'),
              icon: Icons.help_outline_rounded,
              title: tr('Not marked'),
              value: '${count(null)}',
              color: colors.accent,
            ),
            if (mayPay)
              TotalCard(
                key: const ValueKey('workers-owed'),
                icon: AppIcons.cash,
                title: tr('Salaries left to pay'),
                value: formatTzs(owed),
                note: tr('To the end of {month}', {
                  'month': DateFormat('MMMM').format(WorkStore.now())
                }),
                color: colors.coral,
              ),
          ]);

          final cards = LayoutBuilder(builder: (context, box) {
            final columns = box.maxWidth >= 760 ? 2 : 1;
            final width = (box.maxWidth - 16 * (columns - 1)) / columns;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (team.isEmpty)
                  SectionCard(
                    child: EmptyState(
                      icon: Icons.event_busy_outlined,
                      title: tr('Nobody worked here yet'),
                    ),
                  )
                else
                  Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      for (final w in team)
                        SizedBox(
                          width: width,
                          child: _WorkerCard(
                            key: ValueKey('worker-${w.id}'),
                            worker: w,
                            mark: marks[w.id],
                            isToday: p._isToday,
                            left: left[w.id],
                            onMark: (s) => p._mark(w, s),
                          ),
                        ),
                    ],
                  ),
                if (team.length > 1 && team.any((w) => marks[w.id] == null))
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AppButton(
                        key: const ValueKey('all-present'),
                        label: marks.isEmpty
                            ? tr('Everyone is here')
                            : tr('Everyone else is here'),
                        icon: Icons.done_all_rounded,
                        style: AppButtonStyle.tonal,
                        expand: false,
                        onPressed: () async {
                          for (final w in team) {
                            if (marks[w.id] == null) {
                              await p._mark(w, DayStatus.present);
                            }
                          }
                        },
                      ),
                    ),
                  ),
              ],
            );
          });
          final side = gone.isEmpty
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                      child: Text(tr('No longer working here'),
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary)),
                    ),
                    MenuGroup(children: [
                      for (final w in gone)
                        MenuTile(
                          icon: Icons.person_off_outlined,
                          title: w.name,
                          subtitle: tr('Until {date}', {
                            'date': DateFormat('d MMM y').format(w.leftOn!),
                          }),
                          value: (left[w.id] ?? 0) >= 0.5
                              ? formatTzs(left[w.id]!)
                              : null,
                          iconColor: colors.textMuted,
                          iconBackground: colors.stepperBg,
                          onTap: () => context.push('/workers/${w.id}'),
                        ),
                    ]),
                  ],
                );

          return LayoutBuilder(builder: (context, box) {
            final split = side != null && box.maxWidth >= 1100;
            return SingleChildScrollView(
              key: const ValueKey('workers-page'),
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  totals,
                  const SizedBox(height: 20),
                  if (split)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: cards),
                        const SizedBox(width: 20),
                        SizedBox(width: 360, child: side),
                      ],
                    )
                  else ...[
                    cards,
                    if (side != null) ...[
                      const SizedBox(height: 24),
                      side,
                    ],
                  ],
                ],
              ),
            );
          });
        },
      ),
    );
  }
}

/// ‹ Today · Thu 24 Dec › — arrows step a day, the date opens the picker.
class _DayBar extends StatelessWidget {
  final String label;
  final VoidCallback onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onPick;

  const _DayBar({
    required this.label,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget arrow(Key key, IconData icon, String tip, VoidCallback? onTap) =>
        IconButton(
          key: key,
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, size: 20),
          color: colors.textPrimary,
          disabledColor: colors.textSecondary.withValues(alpha: 0.4),
        );
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      padding: const EdgeInsets.all(2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          arrow(const ValueKey('workers-prev'), Icons.chevron_left_rounded,
              tr('Day before'), onPrevious),
          InkWell(
            key: const ValueKey('workers-day'),
            onTap: onPick,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.calendar,
                      size: 17, color: colors.textSecondary),
                  const SizedBox(width: 8),
                  Text(label,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                ],
              ),
            ),
          ),
          arrow(const ValueKey('workers-next'), Icons.chevron_right_rounded,
              tr('Day after'), onNext),
        ],
      ),
    );
  }
}
