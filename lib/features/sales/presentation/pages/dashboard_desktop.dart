part of 'dashboard_page.dart';

/// Reports on a computer: the month's numbers across the top, daily sales
/// and the best sellers on the left, and today and how customers paid on
/// the right.
class _DesktopReports extends StatelessWidget {
  final _DashboardPageState page;

  const _DesktopReports(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return Scaffold(
      backgroundColor: colors.panel,
      body: BlocBuilder<SalesBloc, SalesState>(
        builder: (context, salesState) {
          if (salesState.isLoading && salesState.queries.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          return BlocBuilder<ExpenseBloc, ExpenseState>(
            builder: (context, expenseState) {
              final s = DashboardSummary.compute(
                sales: salesState.dashboardSales(),
                expenses: expenseState.allExpenses,
                month: salesState.selectedMonth,
                // Write-offs count against profit, as on Profit & loss.
                stockMoves:
                    context.select((InventoryCubit c) => c.state.moves),
              );
              final monthName = DateFormat('MMMM').format(s.month);
              final change = s.changeVsPreviousPercent;
              final previousName = DateFormat('MMMM')
                  .format(DateTime(s.month.year, s.month.month - 1));
              final margin = s.marginPercent;

              final header = DesktopPageHeader(
                icon: AppIcons.chart,
                title: tr('Reports'),
                middle: _MonthBar(
                  label: DateFormat('MMMM y').format(s.month),
                  onPrevious: s.month.isAfter(p._firstMonth)
                      ? () => p._setMonth(
                          DateTime(s.month.year, s.month.month - 1))
                      : null,
                  onNext: s.month.isBefore(p._thisMonth)
                      ? () => p._setMonth(
                          DateTime(s.month.year, s.month.month + 1))
                      : null,
                  onPick: () => p._pickMonth(s.month),
                ),
                actions: [
                  BarAction(
                    key: const ValueKey('reports-receipts'),
                    icon: AppIcons.receipt,
                    label: tr('Receipt history'),
                    onTap: () => context.push('/receipt-history'),
                  ),
                ],
              );
              final totals = TotalGrid(children: [
                TotalCard(
                  key: const ValueKey('reports-sales'),
                  icon: AppIcons.sales,
                  title: s.isCurrentMonth
                      ? tr('Sales this month')
                      : tr('Sales in {date}', {'date': monthName}),
                  value: _tzs(s.sales),
                  note: change == null
                      ? trn(s.saleCount, '{amount} sale', '{amount} sales',
                          {'amount': _money.format(s.saleCount)})
                      : tr('{change} vs {previousName}', {
                          'change':
                              '${change >= 0 ? '+' : '−'}${_SalesHeroCard._percent(change.abs())}',
                          'previousName': previousName,
                        }),
                  color: colors.accent,
                  tinted: true,
                ),
                TotalCard(
                  key: const ValueKey('reports-net'),
                  icon: AppIcons.trend,
                  title: tr('Net profit'),
                  value: _tzs(s.net),
                  note: margin == null
                      ? tr('No sales yet')
                      : tr('Margin {margin}%',
                          {'margin': margin.toStringAsFixed(0)}),
                  color: s.net < 0 ? colors.danger : colors.success,
                ),
                TotalCard(
                  key: const ValueKey('reports-expenses'),
                  icon: AppIcons.wallet,
                  title: tr('Expenses'),
                  value: _tzs(s.expenses),
                  note: trn(s.expenseCount, '{n} expense', '{n} expenses'),
                  color: colors.coral,
                ),
                TotalCard(
                  key: const ValueKey('reports-average'),
                  icon: AppIcons.receipt,
                  title: tr('Average sale'),
                  value: _tzs(s.averageSale),
                  note: trn(s.unitsSold, '{n} item sold', '{n} items sold'),
                  color: colors.warning,
                ),
              ]);

              final left = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionTitle(tr('Daily sales'), colors: colors),
                  const SizedBox(height: 10),
                  _ChartCard(colors: colors, summary: s),
                  const SizedBox(height: 24),
                  _SectionTitle(
                      tr('Top products · {monthName}',
                          {'monthName': monthName}),
                      colors: colors),
                  const SizedBox(height: 10),
                  _Card(
                    colors: colors,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: TopProductsList(
                      products: s.topProducts,
                      colors: colors,
                      emptyMessage: tr('No products sold in {date}', {
                        'date': DateFormat('MMMM yyyy').format(s.month)
                      }),
                    ),
                  ),
                ],
              );
              final right = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (s.isCurrentMonth) ...[
                    _SectionTitle(tr('Today'), colors: colors),
                    const SizedBox(height: 10),
                    _TodayCard(colors: colors, summary: s),
                    const SizedBox(height: 24),
                  ],
                  _SectionTitle(tr('How customers paid'), colors: colors),
                  const SizedBox(height: 10),
                  _PaymentBreakdownCard(colors: colors, summary: s),
                ],
              );

              return LayoutBuilder(builder: (context, box) {
                final split = box.maxWidth >= 1100;
                return SingleChildScrollView(
                  key: const ValueKey('reports-page'),
                  padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 20),
                      totals,
                      const SizedBox(height: 8),
                      if (split)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: left),
                            const SizedBox(width: 20),
                            SizedBox(width: 400, child: right),
                          ],
                        )
                      else ...[
                        left,
                        const SizedBox(height: 24),
                        right,
                      ],
                    ],
                  ),
                );
              });
            },
          );
        },
      ),
    );
  }
}

/// ‹ December 2026 › — arrows step a month, the name opens the picker.
class _MonthBar extends StatelessWidget {
  final String label;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onPick;

  const _MonthBar({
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
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          arrow(const ValueKey('reports-prev'), Icons.chevron_left_rounded,
              tr('Previous month'), onPrevious),
          InkWell(
            key: const ValueKey('reports-month'),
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
          arrow(const ValueKey('reports-next'), Icons.chevron_right_rounded,
              tr('Next month'), onNext),
        ],
      ),
    );
  }
}
