part of 'worker_page.dart';

/// One person's month on a computer: what is left to pay and the days
/// on top, the calendar beside how the pay adds up.
class _DesktopWorker extends StatelessWidget {
  final _WorkerPageState page;
  final Worker worker;
  final _Figures figures;
  final bool mayPay;

  const _DesktopWorker({
    required this.page,
    required this.worker,
    required this.figures,
    required this.mayPay,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final w = worker;
    final s = figures.statement;
    final monthDate = page._month;
    final month = DateFormat('MMMM').format(monthDate);
    final hours = figures.hours;
    final over = s.owed <= -0.5;

    final days = DetailPanel(
      key: const ValueKey('worker-days'),
      title: tr('Days'),
      child: MonthGrid(
        month: monthDate,
        worker: w,
        marks: figures.marks,
        today: WorkStore.now(),
        onDay: (d) => editDay(context, w, d),
      ),
    );

    final sums = DetailPanel(
      key: const ValueKey('worker-sums'),
      title: tr('How it adds up'),
      action: TextButton.icon(
        key: const ValueKey('share-slip'),
        onPressed: () => page._sendSlip(context, w, s),
        icon: Icon(Icons.send_outlined, size: 17, color: colors.accent),
        label: Text(tr('Send salary slip'),
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.accent)),
      ),
      child: _Sums(statement: s, worker: w, month: month, plain: true),
    );

    final changes = DetailPanel(
      key: const ValueKey('worker-payments'),
      title: tr('Payments and changes'),
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
      child: figures.payments.isEmpty && figures.extras.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
              child: Text(tr('Nothing paid this month yet.'),
                  style:
                      TextStyle(fontSize: 14.5, color: colors.textSecondary)),
            )
          : Column(
              children: [
                for (final p in figures.payments)
                  MenuTile(
                    icon: ExpenseTypes.iconFor(p.category),
                    title: p.isAdvance ? tr('Advance') : tr('Salary'),
                    subtitle: [
                      DateFormat('d MMM').format(p.dateTime),
                      p.fromDrawer ? tr('From drawer') : paidByLabel(p.paidBy),
                      if (p.description.isNotEmpty) p.description,
                    ].join(' · '),
                    value: formatTzs(p.amount),
                    iconColor: colors.success,
                    iconBackground: colors.successSoft,
                    onTap: () => page._deletePayment(context, p),
                  ),
                for (final a in figures.extras)
                  MenuTile(
                    icon: a.isBonus
                        ? Icons.card_giftcard_rounded
                        : Icons.remove_circle_outline_rounded,
                    title: a.isBonus ? tr('Bonus') : tr('Taken off'),
                    subtitle: [
                      DateFormat('d MMM').format(a.time),
                      if (a.note.isNotEmpty) a.note,
                    ].join(' · '),
                    value: formatTzs(a.amount),
                    iconColor: a.isBonus ? colors.accent : colors.warning,
                    iconBackground:
                        a.isBonus ? colors.accentSoft : colors.warningSoft,
                    onTap: () => page._deleteAdjustment(context, a),
                  ),
              ],
            ),
    );

    return DetailScaffold(
      listKey: const ValueKey('worker-page'),
      header: DetailHeader(
        title: w.name,
        backTo: '/workers',
        tag: mayPay
            ? DetailTag(
                label: rateLabel(s.rate),
                color: colors.accent,
                background: colors.accentSoft)
            : null,
        actions: [
          BarAction(
            key: const ValueKey('worker-month'),
            icon: Icons.calendar_month_outlined,
            label: DateFormat('MMM y').format(monthDate),
            onTap: page._pickMonth,
          ),
          if (mayPay) ...[
            BarAction(
              key: const ValueKey('advance'),
              icon: Icons.fast_forward_outlined,
              label: tr('Advance'),
              onTap: () =>
                  payWorker(context, w, monthDate, left: s.owed, advance: true),
            ),
            BarAction(
              key: const ValueKey('adjust'),
              icon: Icons.exposure_rounded,
              label: tr('Bonus or cut'),
              onTap: () => adjustPay(context, w, monthDate),
            ),
            BarAction(
              key: const ValueKey('worker-edit'),
              icon: AppIcons.edit,
              label: tr('Edit'),
              onTap: () => context.push('/workers/edit/${w.id}'),
            ),
          ],
        ],
        primary: mayPay
            ? BarAction(
                key: const ValueKey('pay-salary'),
                icon: Icons.payments_outlined,
                label: tr('Pay salary'),
                onTap: s.owed >= 0.5
                    ? () => payWorker(context, w, monthDate, left: s.owed)
                    : null,
              )
            : null,
      ),
      children: [
        TotalGrid(children: [
          if (mayPay)
            TotalCard(
              key: const ValueKey('left-to-pay'),
              icon: AppIcons.wallet,
              title: over ? tr('Paid too much') : tr('Left to pay'),
              value: formatTzs(s.owed.abs() < 0.5 ? 0 : s.owed.abs()),
              note: DateFormat('MMMM y').format(monthDate),
              color: over ? colors.danger : colors.accent,
              tinted: true,
            ),
          TotalCard(
            key: const ValueKey('worker-worked'),
            icon: Icons.event_available_outlined,
            title: tr('Worked'),
            value: daysLabel(s.daysWorked),
            color: colors.success,
            tinted: !mayPay,
          ),
          TotalCard(
            key: const ValueKey('worker-off'),
            icon: Icons.event_busy_outlined,
            title: tr('Days off'),
            value: '${s.absent + s.leave}',
            color: colors.warning,
          ),
          TotalCard(
            key: const ValueKey('worker-clocked'),
            icon: Icons.schedule_rounded,
            title: tr('Clocked'),
            value: hours == Duration.zero ? '—' : hoursLabel(hours),
            color: colors.accent,
          ),
        ]),
        const SizedBox(height: 20),
        DetailColumns(
          main: days,
          side: mayPay
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [sums, const SizedBox(height: 16), changes],
                )
              : const SizedBox.shrink(),
          sideWidth: 420,
          twoColumnsFrom: mayPay ? 1000 : double.infinity,
        ),
      ],
    );
  }
}
