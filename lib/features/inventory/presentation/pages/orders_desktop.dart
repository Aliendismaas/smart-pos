part of 'orders_page.dart';

/// Purchase orders on a computer: what is coming across the top, and the
/// orders as a table with Coming and Finished chips. A row opens the order.
class _DesktopOrders extends StatelessWidget {
  final _OrdersPageState page;

  const _DesktopOrders(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final state = context.watch<InventoryCubit>().state;
    final now = p.widget.now;
    final q = p._query.trim().toLowerCase();
    final all = [
      for (final o in state.orders) state.progress(o),
    ];
    bool isOpen(OrderProgress e) => e.status(now: now).isOpen;
    final open = all.where(isOpen).toList();
    final late = open.where((e) => e.status(now: now) == OrderStatus.late);
    final coming = open.fold<double>(0, (s, e) => s + e.order.total);
    final shown = all
        .where((e) => isOpen(e) == p._open)
        .where((e) =>
            q.isEmpty ||
            e.order.number.toLowerCase().contains(q) ||
            e.order.supplierName.toLowerCase().contains(q) ||
            e.order.lines.any((l) => l.productName.toLowerCase().contains(q)))
        .toList();

    final header = DesktopPageHeader(
      icon: AppIcons.order,
      title: tr('Purchase orders'),
      primary: BarAction(
        key: const ValueKey('new-order'),
        icon: AppIcons.add,
        label: tr('New order'),
        onTap: () => context.push('/inventory/orders/new'),
      ),
    );
    final totals = TotalGrid(children: [
      TotalCard(
        key: const ValueKey('orders-open'),
        icon: AppIcons.order,
        title: tr('Coming'),
        value: '${open.length}',
        note: tr('Worth {amount}', {'amount': formatTzs(coming)}),
        color: colors.accent,
        tinted: true,
      ),
      TotalCard(
        key: const ValueKey('orders-late'),
        icon: AppIcons.clock,
        title: tr('Late'),
        value: '${late.length}',
        color: colors.danger,
      ),
      TotalCard(
        key: const ValueKey('orders-finished'),
        icon: AppIcons.done,
        title: tr('Finished'),
        value: '${all.length - open.length}',
        color: colors.success,
      ),
    ]);
    final table = TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: Row(
                children: [
                  CountChip(
                    key: const ValueKey('orders-coming'),
                    label: tr('Coming'),
                    count: open.length,
                    selected: p._open,
                    onTap: () => p._set(() => p._open = true),
                  ),
                  const SizedBox(width: 8),
                  CountChip(
                    key: const ValueKey('orders-done'),
                    label: tr('Finished'),
                    count: all.length - open.length,
                    selected: !p._open,
                    onTap: () => p._set(() => p._open = false),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: wide ? 320 : 240,
                    child: AppSearchField(
                      key: const ValueKey('orders-search'),
                      hint: tr('Search number, supplier or product'),
                      onChanged: (v) => p._set(() => p._query = v),
                    ),
                  ),
                ],
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              columns: [
                (tr('Number'), _numberWidth, false),
                (tr('Supplier'), null, false),
                (tr('Due'), _dueWidth, false),
                (tr('Status'), _statusWidth, false),
                if (wide) (tr('Amount'), _amountWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: shown.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: EmptyState(
                          icon: Icons.local_shipping_outlined,
                          title: all.isEmpty
                              ? tr('No orders yet')
                              : q.isNotEmpty
                                  ? tr('Nothing matches')
                                  : p._open
                                      ? tr('Nothing on its way')
                                      : tr('No finished orders'),
                          message: all.isEmpty
                              ? tr('Write down what you need, send it to the '
                                  'supplier on WhatsApp, and tick it off when '
                                  'it arrives.')
                              : null,
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('orders-list'),
                      padding: EdgeInsets.zero,
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _OrderLine(
                        key: ValueKey('order-${shown[i].order.id}'),
                        progress: shown[i],
                        now: now,
                        wide: wide,
                      ),
                    ),
            ),
          ],
        );
      }),
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: LayoutBuilder(builder: (context, box) {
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
        return SingleChildScrollView(
          key: const ValueKey('orders-page'),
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
      }),
    );
  }
}

const _numberWidth = 120.0;
const _dueWidth = 120.0;
const _statusWidth = 170.0;
const _amountWidth = 130.0;

class _OrderLine extends StatelessWidget {
  final OrderProgress progress;
  final DateTime? now;
  final bool wide;

  const _OrderLine({
    super.key,
    required this.progress,
    required this.now,
    required this.wide,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final o = progress.order;
    final status = progress.status(now: now);
    final day = DateFormat('d MMM');
    final done = o.lines.where((l) => progress.remaining(l) <= 0).length;
    final cell = TextStyle(fontSize: 14, color: colors.textSecondary);
    return InkWell(
      onTap: () => context.push('/inventory/orders/${o.id}'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              SizedBox(
                width: _numberWidth,
                child: Text(o.number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        o.supplierName.isEmpty
                            ? tr('No supplier')
                            : o.supplierName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    Text(
                        [
                          o.lines.map((l) => l.productName).join(', '),
                          if (status == OrderStatus.partly)
                            tr('{done} of {all} arrived',
                                {'done': done, 'all': o.lines.length}),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary)),
                  ],
                ),
              ),
              SizedBox(
                width: _dueWidth,
                child: Text(
                    status.isOpen && o.expected != null
                        ? day.format(o.expected!)
                        : day.format(o.date),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: cell.copyWith(
                        color: status == OrderStatus.late
                            ? colors.danger
                            : null)),
              ),
              SizedBox(
                width: _statusWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OrderStatusTag(status),
                ),
              ),
              if (wide)
                SizedBox(
                  width: _amountWidth,
                  child: Text(o.total > 0 ? formatTzs(o.total) : '—',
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
