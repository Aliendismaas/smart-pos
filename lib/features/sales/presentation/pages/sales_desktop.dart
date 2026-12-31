part of 'sales_page.dart';

/// Sales on a computer: totals for the period across the top, then every
/// sale as a table row, grouped by day, with the period, payment method
/// and search above it. A row opens the receipt.
class _DesktopSales extends StatelessWidget {
  final _SalesPageState page;

  const _DesktopSales(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            p._searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f1):
            p._searchFocus.requestFocus,
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: BlocBuilder<SalesBloc, SalesState>(
          builder: (context, state) {
            final now = p._now;
            final sold = state.queries;
            // Only the period's sales are read; the rest is counted.
            final inPeriod = salesIn(sold, p._period, now);
            final overview = SalesOverview.compute(
              sales: inPeriod,
              period: p._period,
              query: p._query,
              method: p._method,
              now: now,
              matchesInAll:
                  p._query.trim().isEmpty ? null : sold.countMatching(p._query),
            );
            final none = sold.isEmpty;
            final loading = state.isLoading && none;

            return LayoutBuilder(builder: (context, box) {
              final header = DesktopPageHeader(
                icon: AppIcons.sales,
                title: tr('Sales'),
                middle: PickButton<SalesPeriod>(
                  key: const ValueKey('sales-period'),
                  icon: AppIcons.calendar,
                  label: p._period.label,
                  selected: p._period,
                  options: [
                    for (final x in SalesPeriod.values)
                      (
                        x,
                        x.label,
                        '${countIn(sold, x, now)}'
                      ),
                  ],
                  onPicked: (x) => p._set(() {
                    p._period = x;
                    p._method = null;
                  }),
                ),
                actions: [
                  BarAction(
                    key: const ValueKey('sales-export'),
                    icon: AppIcons.share,
                    label: tr('Export'),
                    onTap: inPeriod.isEmpty
                        ? null
                        : () => CsvExportService().exportSales(inPeriod),
                  ),
                ],
                primary: BarAction(
                  key: const ValueKey('sales-new'),
                  icon: AppIcons.add,
                  label: tr('New sale'),
                  onTap: () => context.push('/scan'),
                ),
              );
              final totals = _SalesTotals(overview: overview);
              final table = _SalesTable(
                page: p,
                overview: overview,
                none: none,
                loading: loading,
                now: now,
              );
              const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
              if (box.maxHeight >= 560) {
                return Padding(
                  padding: padding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 20),
                      totals,
                      const SizedBox(height: 20),
                      Expanded(child: table),
                    ],
                  ),
                );
              }
              // Short window: one scroll; the table keeps a set height.
              return SingleChildScrollView(
                key: const ValueKey('sales-page'),
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 20),
                    totals,
                    const SizedBox(height: 20),
                    SizedBox(height: 460, child: table),
                  ],
                ),
              );
            });
          },
        ),
      ),
    );
  }

}

class _SalesTotals extends StatelessWidget {
  final SalesOverview overview;

  const _SalesTotals({required this.overview});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final o = overview;
    final average = o.averageBill;
    return TotalGrid(children: [
      TotalCard(
        key: const ValueKey('sales-collected'),
        icon: AppIcons.cash,
        title: tr('Collected'),
        value: formatTzs(o.collected),
        note: o.refunds > 0
            ? tr('{amount} given back', {'amount': formatTzs(o.refunds)})
            : null,
        color: colors.accent,
        tinted: true,
      ),
      TotalCard(
        key: const ValueKey('sales-orders'),
        icon: AppIcons.receipt,
        title: tr('Sales'),
        value: '${o.orders}',
        note: trn(o.items, '{n} item sold', '{n} items sold'),
        color: colors.success,
      ),
      TotalCard(
        key: const ValueKey('sales-average'),
        icon: AppIcons.trend,
        title: tr('Avg. bill'),
        value: average == null ? '—' : formatTzs(average),
        color: colors.coral,
      ),
      TotalCard(
        key: const ValueKey('sales-credit'),
        icon: AppIcons.clock,
        title: tr('Pay later'),
        value: formatTzs(o.onCredit),
        note: tr('Not collected yet'),
        color: colors.danger,
      ),
    ]);
  }
}

// Column widths.
const _timeWidth = 70.0;
const _receiptWidth = 120.0;
const _customerWidth = 180.0;
const _servedWidth = 140.0;
const _payWidth = 150.0;
const _amountWidth = 130.0;

class _SalesTable extends StatelessWidget {
  final _SalesPageState page;
  final SalesOverview overview;
  /// No sales at all yet.
  final bool none;
  final bool loading;
  final DateTime now;

  const _SalesTable({
    required this.page,
    required this.overview,
    required this.none,
    required this.loading,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final o = overview;
    // Day lines and sale lines, one list.
    final lines = <Object>[
      for (final day in o.days) ...[day, ...day.sales],
    ];
    return TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 12,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      CountChip(
                        key: const ValueKey('sales-pay-all'),
                        label: tr('All'),
                        count: o.orders,
                        selected: p._method == null,
                        onTap: () => p._set(() => p._method = null),
                      ),
                      for (final split in o.payments)
                        if (split.count > 0) ...[
                          CountChip(
                            key: ValueKey('sales-pay-${split.method}'),
                            label: PaymentStyle.of(context, split.method)
                                .label,
                            count: split.count,
                            selected: p._method == split.method,
                            onTap: () => p._set(() => p._method =
                                p._method == split.method
                                    ? null
                                    : split.method),
                          ),
                        ],
                    ]
                  ),
                  SizedBox(
                    width: wide ? 280 : 220,
                    child: TableSearchBox(
                      key: const ValueKey('sales-search'),
                      controller: p._search,
                      focusNode: p._searchFocus,
                      hint: tr('Receipt, item or customer'),
                      onChanged: () =>
                          p._set(() => p._query = p._search.text),
                    ),
                  ),
                ],
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              columns: [
                (tr('Time'), _timeWidth, false),
                (tr('Receipt'), _receiptWidth, false),
                (tr('Items'), null, false),
                if (wide) (tr('Customer'), _customerWidth, false),
                if (wide) (tr('Served by'), _servedWidth, false),
                (tr('Payment'), _payWidth, false),
                (tr('Amount'), _amountWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : lines.isEmpty
                      ? SingleChildScrollView(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: p._empty(none, o),
                          ),
                        )
                      : ListView.builder(
                          key: const ValueKey('sales-list'),
                          padding: EdgeInsets.zero,
                          itemCount: lines.length,
                          itemBuilder: (context, i) {
                            final line = lines[i];
                            if (line is SalesDay) {
                              return _DayLine(day: line, now: now);
                            }
                            final sale = line as SaleTransaction;
                            return _SaleLine(
                              key: ValueKey('sale-${sale.id}'),
                              sale: sale,
                              wide: wide,
                              onTap: () => p._openSale(sale),
                            );
                          },
                        ),
            ),
          ],
        );
      }),
    );
  }
}

class _DayLine extends StatelessWidget {
  final SalesDay day;
  final DateTime now;

  const _DayLine({required this.day, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      color: colors.panel,
      padding: const EdgeInsets.fromLTRB(20, 9, 20, 9),
      child: Row(
        children: [
          Expanded(
            child: Text(day.label(now),
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textSecondary)),
          ),
          Text(
              [
                trn(day.sales.length, '{n} sale', '{n} sales'),
                formatTzs(day.total),
              ].join(' · '),
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary)),
        ],
      ),
    );
  }
}

class _SaleLine extends StatelessWidget {
  final SaleTransaction sale;
  final bool wide;
  final VoidCallback onTap;

  const _SaleLine(
      {super.key, required this.sale, required this.wide, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final s = sale;
    final refund = s.isReturn;
    final paid = PaymentStyle.of(context, s.paymentMethod);
    final style = refund
        ? PaymentStyle(
            s.isPayLater
                ? tr('Off debt')
                : tr('Refund · {label}', {'label': paid.label}),
            Icons.assignment_return_outlined,
            colors.danger,
            colors.dangerSoft)
        : paid;
    final names = s.items.map((i) => i.productName).join(', ');
    final cell = TextStyle(fontSize: 14.5, color: colors.textSecondary);
    final who = (s.customerName ?? '').trim();
    final served = (s.servedByName ?? '').trim();
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              SizedBox(
                width: _timeWidth,
                child: Text(DateFormat('HH:mm').format(s.dateTime),
                    style: cell.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
              SizedBox(
                width: _receiptWidth,
                child: Text('#${s.receiptNumber}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.accent)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        refund
                            ? tr('Return · {names}', {'names': names})
                            : names.isEmpty
                                ? tr('Sale')
                                : names,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    if (!wide && (who.isNotEmpty || served.isNotEmpty))
                      Text([if (who.isNotEmpty) who, if (served.isNotEmpty) served]
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13, color: colors.textMuted)),
                  ],
                ),
              ),
              if (wide) ...[
                SizedBox(
                  width: _customerWidth,
                  child: Text(who.isEmpty ? '—' : who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cell),
                ),
                SizedBox(
                  width: _servedWidth,
                  child: Text(served.isEmpty ? '—' : served,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cell),
                ),
              ],
              SizedBox(
                width: _payWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: style.background,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(style.icon, size: 14, color: style.color),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(style.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: style.color)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: _amountWidth,
                child: Text(formatTzs(s.totalAmount),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: refund ? colors.danger : colors.textPrimary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
