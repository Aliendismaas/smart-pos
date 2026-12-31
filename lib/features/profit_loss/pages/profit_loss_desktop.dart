part of 'profit_loss_page.dart';

/// Profit & loss on a computer: the month's results across the top, the
/// statement on the left, and beside it the last six months and where the
/// money went. A month in the list opens that month.
class _DesktopProfitLoss extends StatelessWidget {
  final _ProfitLossPageState page;

  const _DesktopProfitLoss(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final sales = context.watchSales();
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    final moves = context.select((InventoryCubit c) => c.state.moves);
    ProfitLoss of(DateTime month) => ProfitLoss.compute(
        sales: sales.month(month),
        expenses: expenses,
        month: month,
        stockMoves: moves);
    final pl = of(p._month);
    final monthLabel = DateFormat('MMMM y').format(p._month);
    final monthKey = DateFormat('yyyy-MM').format(p._month);
    final loss = pl.netProfit < -0.5;
    final margin = pl.margin;
    final now = monthOf(p.widget.now ?? DateTime.now());
    final recent = [
      for (var i = 0; i < 6; i++) of(DateTime(now.year, now.month - i)),
    ];

    final header = DesktopPageHeader(
      icon: AppIcons.trend,
      title: tr('Profit & Loss'),
      middle: _MonthButton(label: monthLabel, onTap: p._pickMonth),
    );
    final totals = TotalGrid(children: [
      TotalCard(
        key: const ValueKey('pl-net'),
        icon: AppIcons.trend,
        title: loss ? tr('Net loss') : tr('Net profit'),
        value: signedTzs(pl.netProfit),
        note: margin == null
            ? null
            : tr('{margin}% of sales', {'margin': (margin * 100).round()}),
        color: loss ? colors.danger : colors.success,
        tinted: true,
      ),
      TotalCard(
        key: const ValueKey('pl-sales'),
        icon: AppIcons.sales,
        title: tr('Sales'),
        value: formatTzs(pl.sales),
        note: trn(pl.bills, '{n} bill', '{n} bills'),
        color: colors.accent,
      ),
      TotalCard(
        key: const ValueKey('pl-gross'),
        icon: AppIcons.stock,
        title: tr('Gross profit'),
        value: signedTzs(pl.grossProfit),
        note: tr('Before expenses'),
        color: colors.warning,
      ),
      TotalCard(
        key: const ValueKey('pl-expenses'),
        icon: AppIcons.wallet,
        title: tr('Expenses'),
        value: formatTzs(pl.expenses),
        note: trn(pl.expenseCount, '{n} expense', '{n} expenses'),
        color: colors.coral,
        onTap: () => context.push('/expenses?month=$monthKey'),
      ),
    ]);

    final statement = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          key: const ValueKey('pl-statement'),
          padding: const EdgeInsets.all(8),
          child: Column(children: p._lines(context, colors, pl, monthKey)),
        ),
        ...p._notes(colors, pl),
        if (pl.bills == 0 && pl.expenseCount == 0) ...[
          const SizedBox(height: AppSpacing.md),
          SectionCard(
            child: EmptyState(
              icon: Icons.insights_rounded,
              title: tr('Nothing in {monthLabel}', {'monthLabel': monthLabel}),
              message: tr('Sales and expenses for this month will show here.'),
            ),
          ),
        ],
      ],
    );
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SideTitle(tr('Last 6 months'), first: true),
        _Months(
          months: recent,
          selected: p._month,
          onTap: (m) => p._set(() => p._month = m),
        ),
        if (pl.byType.isNotEmpty) ...[
          _SideTitle(tr('Where the money went')),
          MenuGroup(children: [
            for (final t in pl.byType.take(6))
              MenuTile(
                icon: ExpenseTypes.iconFor(t.type),
                title: trData(t.type),
                subtitle: pl.expenses > 0
                    ? tr('{expenses}% of expenses',
                        {'expenses': (t.amount / pl.expenses * 100).round()})
                    : null,
                value: formatTzs(t.amount),
                iconColor: colors.coral,
                iconBackground: colors.coralSoft,
                showChevron: false,
              ),
          ]),
        ],
      ],
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: LayoutBuilder(builder: (context, box) {
        final split = box.maxWidth >= 1100;
        return SingleChildScrollView(
          key: const ValueKey('pl-page'),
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
                    Expanded(child: statement),
                    const SizedBox(width: 20),
                    SizedBox(width: 400, child: side),
                  ],
                )
              else ...[
                statement,
                const SizedBox(height: 20),
                side,
              ],
            ],
          ),
        );
      }),
    );
  }
}

class _SideTitle extends StatelessWidget {
  final String text;

  /// At the top of the column, level with the statement.
  final bool first;

  const _SideTitle(this.text, {this.first = false});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(4, first ? 0 : 20, 4, 10),
      child: Text(text,
          style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary)),
    );
  }
}

class _MonthButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _MonthButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        key: const ValueKey('pl-month'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.calendar, size: 17, color: colors.textSecondary),
              const SizedBox(width: 8),
              Text(label,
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
    );
  }
}

/// Each of the last months: sales, expenses and what was left.
class _Months extends StatelessWidget {
  final List<ProfitLoss> months;
  final DateTime selected;
  final ValueChanged<DateTime> onTap;

  const _Months(
      {required this.months, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final head = TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: colors.textSecondary);
    Widget cell(String text, TextStyle style) => Expanded(
          flex: 3,
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: style),
        );
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                    flex: 3,
                    child: Text(tr('Month').toUpperCase(), style: head)),
                cell(tr('Sales').toUpperCase(), head),
                cell(tr('Left').toUpperCase(), head),
              ],
            ),
          ),
          for (final m in months)
            Material(
              color: m.month == selected
                  ? colors.accentSoft
                  : Colors.transparent,
              child: InkWell(
                key: ValueKey('pl-m-${DateFormat('yyyy-MM').format(m.month)}'),
                onTap: () => onTap(m.month),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(DateFormat('MMM y').format(m.month),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary)),
                      ),
                      cell(formatTzs(m.sales),
                          TextStyle(fontSize: 14, color: colors.textSecondary)),
                      cell(
                          signedTzs(m.netProfit),
                          TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: m.netProfit < -0.5
                                  ? colors.danger
                                  : colors.textPrimary)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
