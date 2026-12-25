part of 'expense_list_page.dart';

/// Expenses on a computer: the month's totals across the top, the
/// expenses as a table with type chips, and beside it what each type cost
/// and the monthly costs not added yet. A row opens the expense.
class _DesktopExpenses extends StatelessWidget {
  final _ExpenseListPageState page;

  const _DesktopExpenses(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return Scaffold(
      backgroundColor: colors.panel,
      body: BlocBuilder<ExpenseBloc, ExpenseState>(
        builder: (context, state) {
          final all = state.allExpenses;
          final inMonth = all
              .where((e) => monthOf(e.dateTime) == p._month)
              .toList()
            ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
          final total = inMonth.fold<double>(0, (s, e) => s + e.amount);
          final drawer = inMonth
              .where((e) => e.fromDrawer)
              .fold<double>(0, (s, e) => s + e.amount);
          final types = <String, (double, int)>{};
          for (final e in inMonth) {
            final (amount, count) = types[e.category] ?? (0.0, 0);
            types[e.category] = (amount + e.amount, count + 1);
          }
          final byType = types.entries.toList()
            ..sort((a, b) => b.value.$1.compareTo(a.value.$1));
          final shown = p._type == null
              ? inMonth
              : inMonth.where((e) => e.category == p._type).toList();
          final due = p._month == monthOf(p._now)
              ? dueThisMonth(all, p._now)
              : const <Expense>[];
          final monthLabel = DateFormat('MMMM y').format(p._month);
          final dueTotal = due.fold<double>(0, (s, e) => s + e.amount);

          final header = DesktopPageHeader(
            icon: AppIcons.wallet,
            title: tr('Expenses'),
            middle: _MonthButton(label: monthLabel, onTap: p._pickMonth),
            primary: BarAction(
              key: const ValueKey('expenses-add'),
              icon: AppIcons.add,
              label: tr('Add expense'),
              onTap: p._add,
            ),
          );
          final top = byType.isEmpty ? null : byType.first;
          final totals = TotalGrid(children: [
            TotalCard(
              key: const ValueKey('expenses-spent'),
              icon: AppIcons.wallet,
              title: tr('Spent'),
              value: formatTzs(total),
              note: trn(inMonth.length, '{n} expense', '{n} expenses'),
              color: colors.accent,
              tinted: true,
            ),
            TotalCard(
              key: const ValueKey('expenses-drawer'),
              icon: AppIcons.cash,
              title: tr('From the drawer'),
              value: formatTzs(drawer),
              color: colors.coral,
            ),
            TotalCard(
              key: const ValueKey('expenses-top'),
              icon: AppIcons.chart,
              title: tr('Biggest cost'),
              value: top == null ? '—' : formatTzs(top.value.$1),
              note: top == null ? null : trData(top.key),
              color: colors.warning,
              onTap: top == null
                  ? null
                  : () => p._set(() => p._type = top.key),
            ),
            TotalCard(
              key: const ValueKey('expenses-due'),
              icon: AppIcons.clock,
              title: tr('Due this month'),
              value: formatTzs(dueTotal),
              note: due.isEmpty
                  ? tr('Nothing waiting')
                  : trn(due.length, '{n} monthly cost not added',
                      '{n} monthly costs not added'),
              color: colors.danger,
            ),
          ]);

          final side = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (due.isNotEmpty) ...[
                _SideTitle(tr('Due this month'), first: true),
                MenuGroup(children: [
                  for (final e in due)
                    _DueRow(expense: e, onAdd: () => p._add(template: e)),
                ]),
              ],
              if (byType.isNotEmpty) ...[
                _SideTitle(tr('By type'), first: due.isEmpty),
                MenuGroup(children: [
                  for (final t in byType)
                    _TypeRow(
                      type: t.key,
                      amount: t.value.$1,
                      count: t.value.$2,
                      share: total > 0 ? t.value.$1 / total : 0,
                      selected: p._type == t.key,
                      onTap: () => p._set(
                          () => p._type = p._type == t.key ? null : t.key),
                    ),
                ]),
              ],
            ],
          );
          final table = _ExpenseTable(
            page: p,
            inMonth: inMonth,
            shown: shown,
            byType: byType,
            monthLabel: monthLabel,
          );
          final hasSide = due.isNotEmpty || byType.isNotEmpty;

          return LayoutBuilder(builder: (context, box) {
            const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
            final split =
                hasSide && box.maxWidth >= 1100 && box.maxHeight >= 560;
            if (split || (!hasSide && box.maxHeight >= 560)) {
              return Padding(
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 20),
                    totals,
                    const SizedBox(height: 20),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: table),
                          if (hasSide) ...[
                            const SizedBox(width: 20),
                            SizedBox(
                              width: 340,
                              child: SingleChildScrollView(child: side),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              key: const ValueKey('expenses-page'),
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  totals,
                  const SizedBox(height: 20),
                  SizedBox(height: 460, child: table),
                  side,
                ],
              ),
            );
          });
        },
      ),
    );
  }
}

class _SideTitle extends StatelessWidget {
  final String text;

  /// At the top of the panel, level with the table.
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
        key: const ValueKey('expenses-month'),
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

const _dateWidth = 130.0;
const _kindWidth = 160.0;
const _paidWidth = 150.0;
const _amountWidth = 130.0;

class _ExpenseTable extends StatelessWidget {
  final _ExpenseListPageState page;
  final List<Expense> inMonth;
  final List<Expense> shown;
  final List<MapEntry<String, (double, int)>> byType;
  final String monthLabel;

  const _ExpenseTable({
    required this.page,
    required this.inMonth,
    required this.shown,
    required this.byType,
    required this.monthLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 760;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                    CountChip(
                      key: const ValueKey('expenses-type-all'),
                      label: tr('All'),
                      count: inMonth.length,
                      selected: p._type == null,
                      onTap: () => p._set(() => p._type = null),
                    ),
                    for (final t in byType) ...[
                      CountChip(
                        key: ValueKey('expenses-type-${t.key}'),
                        label: trData(t.key),
                        count: t.value.$2,
                        selected: p._type == t.key,
                        onTap: () => p._set(
                            () => p._type = p._type == t.key ? null : t.key),
                      ),
                    ],
                  ]
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              columns: [
                (tr('Date'), _dateWidth, false),
                (tr('Expense'), null, false),
                if (wide) (tr('Type'), _kindWidth, false),
                (tr('Paid by'), _paidWidth, false),
                (tr('Amount'), _amountWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: shown.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: EmptyState(
                          icon: Icons.account_balance_wallet_outlined,
                          title: tr('No expenses in {monthLabel}',
                              {'monthLabel': monthLabel}),
                          message: tr('Record rent, salaries, transport and '
                              'other costs to see your real profit.'),
                          action: AppButton(
                            label: tr('Add expense'),
                            icon: Icons.add_rounded,
                            expand: false,
                            height: 44,
                            onPressed: p._add,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('expenses-list'),
                      padding: EdgeInsets.zero,
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _ExpenseLine(
                        key: ValueKey('expense-${shown[i].id}'),
                        expense: shown[i],
                        wide: wide,
                        onTap: () => p._open(shown[i]),
                      ),
                    ),
            ),
          ],
        );
      }),
    );
  }
}

class _ExpenseLine extends StatelessWidget {
  final Expense expense;
  final bool wide;
  final VoidCallback onTap;

  const _ExpenseLine(
      {super.key,
      required this.expense,
      required this.wide,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final e = expense;
    final cell = TextStyle(fontSize: 14.5, color: colors.textSecondary);
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Row(
            children: [
              SizedBox(
                width: _dateWidth,
                child: Text(DateFormat('d MMM · HH:mm').format(e.dateTime),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
              ),
              IconChip(
                icon: ExpenseTypes.iconFor(e.category),
                color: colors.coral,
                background: colors.coralSoft,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(trData(e.title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary)),
                    ),
                    if (e.isRecurring) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: tr('Repeats'),
                        child: Icon(Icons.autorenew_rounded,
                            size: 16, color: colors.textSecondary),
                      ),
                    ],
                    if (e.photoPath != null) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.photo_outlined,
                          size: 16, color: colors.textSecondary),
                    ],
                  ],
                ),
              ),
              if (wide)
                SizedBox(
                  width: _kindWidth,
                  child: Text(trData(e.category),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
                ),
              SizedBox(
                width: _paidWidth,
                child: Text(
                    e.fromDrawer ? tr('From drawer') : paidByLabel(e.paidBy),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: cell),
              ),
              SizedBox(
                width: _amountWidth,
                child: Text(formatTzs(e.amount),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
