part of 'stock_alerts_page.dart';

const _stockWidth = 130.0;
const _alertWidth = 120.0;
const _soldWidth = 170.0;
const _buttonsWidth = 96.0;

/// Stock alerts on a computer: counts on top, then what is out and what
/// is running low as one table; stock kept in another place is beside it.
class _DesktopAlerts extends StatelessWidget {
  final StockAlertsPage page;
  final List<Product> out;
  final List<Product> low;
  final Map<String, double> sold;
  final List<({Product product, StockPlace from, double there})> bring;
  final void Function(StockPlace) moveFrom;

  const _DesktopAlerts({
    required this.page,
    required this.out,
    required this.low,
    required this.sold,
    required this.bring,
    required this.moveFrom,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final all = [...out, ...low];

    final table = DetailPanel(
      key: const ValueKey('alerts-table'),
      title: tr('Needs stock'),
      padding: EdgeInsets.zero,
      child: all.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 26),
              child: EmptyState(
                icon: Icons.check_circle_outline_rounded,
                title: tr('Everything is stocked'),
                message: tr('Products that run low will show here.'),
              ),
            )
          : LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 720;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TableHead(
                    padding: const EdgeInsets.fromLTRB(22, 4, 16, 10),
                    columns: [
                      (tr('Product'), null, false),
                      (tr('In stock'), _stockWidth, true),
                      (tr('Alert at'), _alertWidth, true),
                      if (wide) (tr('Sold in 30 days'), _soldWidth, true),
                      ('', _buttonsWidth, true),
                    ],
                  ),
                  for (final p in all)
                    Container(
                      key: ValueKey('alert-${p.id}'),
                      decoration: BoxDecoration(
                        border:
                            Border(top: BorderSide(color: colors.divider)),
                      ),
                      padding: const EdgeInsets.fromLTRB(22, 10, 16, 10),
                      child: Row(
                        children: [
                          IconChip(
                            icon: p.isOutOfStock
                                ? Icons.remove_shopping_cart_outlined
                                : Icons.trending_down_rounded,
                            color: p.isOutOfStock
                                ? colors.danger
                                : colors.warning,
                            background: p.isOutOfStock
                                ? colors.dangerSoft
                                : colors.warningSoft,
                            size: 38,
                            iconSize: 19,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: colors.textPrimary)),
                                Text(
                                    p.isOutOfStock
                                        ? tr('Out of stock')
                                        : tr('Running low'),
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: p.isOutOfStock
                                            ? colors.danger
                                            : colors.warning)),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: _stockWidth,
                            child: Text(qtyWithUnit(p.stock, p.unit),
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.isOutOfStock
                                        ? colors.danger
                                        : colors.textPrimary)),
                          ),
                          SizedBox(
                            width: _alertWidth,
                            child: Text(formatQty(p.alertLevel),
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 14.5,
                                    color: colors.textSecondary)),
                          ),
                          if (wide)
                            SizedBox(
                              width: _soldWidth,
                              child: Text(
                                  (sold[p.id] ?? 0) == 0
                                      ? '—'
                                      : qtyWithUnit(sold[p.id]!, p.unit),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      color: colors.textSecondary)),
                            ),
                          SizedBox(
                            width: _buttonsWidth,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  key: ValueKey('alert-level-${p.id}'),
                                  tooltip: tr('Alert for {name}',
                                      {'name': p.name}),
                                  onPressed: () =>
                                      page._editLevel(context, p),
                                  icon: Icon(Icons.notifications_outlined,
                                      size: 19, color: colors.textSecondary),
                                ),
                                IconButton(
                                  key: ValueKey('alert-restock-${p.id}'),
                                  tooltip:
                                      tr('Restock {name}', {'name': p.name}),
                                  onPressed: () => context.push(
                                      '/inventory/receive',
                                      extra: [p]),
                                  style: IconButton.styleFrom(
                                      backgroundColor: colors.accentSoft),
                                  icon: Icon(Icons.add_rounded,
                                      size: 19, color: colors.accent),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            }),
    );

    final bringPanel = DetailPanel(
      key: const ValueKey('alerts-bring'),
      title: tr('Bring to the shop ({count})', {'count': bring.length}),
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
      child: Column(
        children: [
          for (final b in bring)
            InkWell(
              key: ValueKey('bring-${b.product.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => moveFrom(b.from),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    IconChip(
                      icon: Icons.swap_horiz_rounded,
                      color: colors.accent,
                      background: colors.accentSoft,
                      size: 36,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(b.product.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary)),
                          Text(
                              tr('{n} in {place}', {
                                'n': qtyWithUnit(b.there, b.product.unit),
                                'place': b.from.name,
                              }),
                              style: TextStyle(
                                  fontSize: 13, color: colors.textSecondary)),
                        ],
                      ),
                    ),
                    Icon(AppIcons.forward, size: 17, color: colors.textMuted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );

    return DetailScaffold(
      listKey: const ValueKey('alerts-page'),
      header: DetailHeader(
        title: tr('Stock alerts'),
        backTo: '/inventory',
        actions: [
          if (all.isNotEmpty)
            BarAction(
              key: const ValueKey('restock-all'),
              icon: Icons.move_to_inbox_outlined,
              label: all.length == 1
                  ? tr('Restock it')
                  : tr('Restock all {count}', {'count': all.length}),
              onTap: () => context.push('/inventory/receive', extra: all),
            ),
        ],
        primary: all.isEmpty
            ? null
            : BarAction(
                key: const ValueKey('order-low'),
                icon: Icons.local_shipping_outlined,
                label: tr('Order from a supplier'),
                onTap: () =>
                    context.push('/inventory/orders/new', extra: all),
              ),
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('alerts-out'),
            icon: Icons.remove_shopping_cart_outlined,
            title: tr('Out of stock'),
            value: '${out.length}',
            color: colors.danger,
            tinted: out.isNotEmpty,
          ),
          TotalCard(
            key: const ValueKey('alerts-low'),
            icon: Icons.trending_down_rounded,
            title: tr('Running low'),
            value: '${low.length}',
            color: colors.warning,
          ),
          TotalCard(
            key: const ValueKey('alerts-bring-count'),
            icon: Icons.warehouse_outlined,
            title: tr('In another place'),
            value: '${bring.length}',
            note: bring.isEmpty ? null : tr('Bring it to the shop'),
            color: colors.accent,
          ),
        ]),
        const SizedBox(height: 20),
        if (bring.isEmpty)
          table
        else
          DetailColumns(main: table, side: bringPanel, sideWidth: 360),
        if (all.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(AppIcons.info, size: 18, color: colors.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    tr('The bell button changes when a product alerts.'),
                    style:
                        TextStyle(fontSize: 14, color: colors.textSecondary)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
