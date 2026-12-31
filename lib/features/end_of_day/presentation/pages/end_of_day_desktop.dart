part of 'end_of_day_page.dart';

/// End of day on a computer: the day's totals across the top, then side by
/// side what was sold by payment, the cash drawer, and counting it. Cash
/// in, cash out, sharing and closing sit in the header.
class _DesktopEndOfDay extends StatelessWidget {
  final _EndOfDayPageState page;

  const _DesktopEndOfDay(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final debtPayments =
        context.select((CustomersCubit c) => c.state.payments);
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    return BlocBuilder<SalesBloc, SalesState>(
      builder: (context, state) {
        final record = p._record;
        final summary = EndOfDaySummary.compute(state.queries.day(record.day), record.day,
            debtPayments: debtPayments,
            expenses: expenses,
            moves: AccountStore.entries());
        final expected = summary.expectedCash(record);
        final closed = record.isClosed;
        final counted = record.counted;
        final profit = summary.profit;

        final header = DesktopPageHeader(
          icon: AppIcons.dayDone,
          title: tr('End of day'),
          middle: _DayButton(day: record.day, onTap: p._pickDay),
          compactBelow: 1300,
          actions: [
            BarAction(
              key: const ValueKey('eod-cash-in'),
              icon: Icons.south_west_rounded,
              label: tr('Cash in'),
              onTap: closed ? null : () => p._addMove(true),
            ),
            BarAction(
              key: const ValueKey('eod-cash-out'),
              icon: Icons.north_east_rounded,
              label: tr('Cash out'),
              onTap: closed ? null : () => p._addMove(false),
            ),
            BarAction(
              key: const ValueKey('eod-share'),
              icon: AppIcons.share,
              label: tr('Share report'),
              onTap: () => p._share(summary),
            ),
          ],
          primary: closed
              ? null
              : BarAction(
                  key: const ValueKey('eod-close'),
                  icon: Icons.lock_outline_rounded,
                  label: tr('Close day'),
                  onTap: () => p._closeDay(summary),
                ),
        );

        final totals = TotalGrid(children: [
          TotalCard(
            key: const ValueKey('eod-net'),
            icon: AppIcons.sales,
            title: tr('Net sales'),
            value: formatTzs(summary.netSales),
            note: [
              trn(summary.orders, '{n} sale', '{n} sales'),
              trn(summary.itemsSold, '{n} item', '{n} items'),
            ].join(' · '),
            color: colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('eod-profit'),
            icon: AppIcons.trend,
            title: tr('Profit'),
            value: profit == null ? '—' : formatTzs(profit.roundToDouble()),
            note: profit == null && summary.itemsSold > 0
                ? tr('Add cost prices to see it')
                : null,
            color: colors.success,
          ),
          TotalCard(
            key: const ValueKey('eod-expected'),
            icon: AppIcons.cash,
            title: tr('Expected cash'),
            value: formatTzs(expected),
            note: tr('In the drawer'),
            color: colors.coral,
          ),
          TotalCard(
            key: const ValueKey('eod-counted'),
            icon: AppIcons.calculator,
            title: tr('Counted'),
            value: counted == null ? '—' : formatTzs(counted),
            note: counted == null
                ? tr('Not counted yet')
                : differenceLabel(counted - expected),
            color: counted == null || (counted - expected).abs() < 0.5
                ? colors.warning
                : colors.danger,
          ),
        ]);

        final sales = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ColumnTitle(tr('Sales by payment')),
            MenuGroup(children: [
              for (final x in summary.payments) _PaymentRow(split: x),
            ]),
            if (summary.debtPaidTotal > 0) ...[
              const SizedBox(height: AppSpacing.md),
              MenuGroup(children: [
                MenuTile(
                  icon: Icons.check_circle_outline_rounded,
                  title: tr('Credit paid back'),
                  subtitle: summary.debtPaidCash > 0
                      ? tr('{amount} in cash',
                          {'amount': formatTzs(summary.debtPaidCash)})
                      : tr('None in cash'),
                  value: formatTzs(summary.debtPaidTotal),
                  iconColor: colors.success,
                  iconBackground: colors.successSoft,
                  showChevron: false,
                ),
              ]),
            ],
            for (final line in [
              if (summary.refunds > 0)
                trn(summary.refundCount,
                    'After {amount} refunded on {n} return.',
                    'After {amount} refunded on {n} returns.',
                    {'amount': formatTzs(summary.refunds)}),
              if (summary.charges > 0)
                tr('Includes {amount} of extra charges.',
                    {'amount': formatTzs(summary.charges)}),
            ])
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                child: Text(line,
                    style: TextStyle(
                        fontSize: 13.5, color: colors.textSecondary)),
              ),
          ],
        );

        final drawer = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ColumnTitle(tr('Cash drawer')),
            _DrawerCard(
              record: record,
              cashSales: summary.cashSales + summary.cashRefunds,
              cashRefunds: summary.cashRefunds,
              debtPaidCash: summary.debtPaidCash,
              drawerExpenses: summary.drawerExpenses,
              movedIn: summary.movedIn,
              movedOut: summary.movedOut,
              onExpenses: () => context.push('/expenses'),
              expected: expected,
              onEditFloat: closed ? null : p._editFloat,
            ),
            if (record.moves.isNotEmpty) ...[
              _ColumnTitle(tr('Cash in and out')),
              MenuGroup(children: [
                for (final m in record.moves)
                  _MoveRow(
                    move: m,
                    onRemove: closed ? null : () => p._removeMove(m),
                  ),
              ]),
            ],
          ],
        );

        final count = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ColumnTitle(tr('Count the drawer')),
            if (closed) ...[
              _ClosedCard(close: record.close!, onReopen: p._reopen),
              const SizedBox(height: AppSpacing.md),
            ],
            PillToggle<bool>(
              options: [
                PillOption(true, tr('Count notes')),
                PillOption(false, tr('Enter total')),
              ],
              value: record.countByNotes,
              onChanged: (v) {
                if (!closed) p._update(record.copyWith(countByNotes: v));
              },
            ),
            const SizedBox(height: AppSpacing.md),
            SectionCard(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg, vertical: 6),
              child: record.countByNotes
                  ? Column(
                      children: [
                        for (final (i, d) in tzsDenominations.indexed) ...[
                          if (i > 0) Divider(height: 1, color: colors.divider),
                          _NoteRow(
                            denomination: d,
                            controller: p._noteControllers[d]!,
                            count: record.noteCounts[d] ?? 0,
                            enabled: !closed,
                            onChanged: (n) => p._setNoteCount(d, n),
                          ),
                        ],
                      ],
                    )
                  : Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.md),
                      child: _MoneyField(
                        controller: p._totalController,
                        label: tr('Cash in the drawer'),
                        enabled: !closed,
                        onChanged: (v) => p._update(v == null
                            ? record.copyWith(clearEnteredTotal: true)
                            : record.copyWith(enteredTotal: v)),
                      ),
                    ),
            ),
            const SizedBox(height: AppSpacing.md),
            _CountResult(counted: counted, expected: expected),
          ],
        );

        return Scaffold(
          backgroundColor: colors.panel,
          body: LayoutBuilder(builder: (context, box) {
            final three = box.maxWidth >= 1150;
            final Widget body;
            if (three) {
              body = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: sales),
                  const SizedBox(width: 20),
                  Expanded(child: drawer),
                  const SizedBox(width: 20),
                  Expanded(child: count),
                ],
              );
            } else {
              body = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [sales, drawer],
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(child: count),
                ],
              );
            }
            return SingleChildScrollView(
              key: const ValueKey('eod-page'),
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  totals,
                  const SizedBox(height: 8),
                  body,
                ],
              ),
            );
          }),
        );
      },
    );
  }
}

class _ColumnTitle extends StatelessWidget {
  final String text;

  const _ColumnTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
      child: Text(text,
          style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary)),
    );
  }
}

/// The day shown, as a button that opens the calendar.
class _DayButton extends StatelessWidget {
  final DateTime day;
  final VoidCallback onTap;

  const _DayButton({required this.day, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Tooltip(
      message: tr('Change day'),
      child: Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.border),
        ),
        child: InkWell(
          key: const ValueKey('eod-day'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.calendar, size: 17, color: colors.textSecondary),
                const SizedBox(width: 8),
                Text(DateFormat('d MMM y').format(day),
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
                const SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_down_rounded,
                    size: 20, color: colors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
