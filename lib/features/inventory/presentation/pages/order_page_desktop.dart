part of 'order_page.dart';

/// One purchase order on a computer: its number, state and buttons on
/// top, four totals, the lines as a table beside the details and supplier.
class _DesktopOrder extends StatelessWidget {
  final OrderPage page;
  final PurchaseOrder order;
  final OrderProgress progress;
  final OrderStatus status;
  final Supplier? supplier;

  const _DesktopOrder({
    required this.page,
    required this.order,
    required this.progress,
    required this.status,
    required this.supplier,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final open = status.isOpen;
    final day = DateFormat('d MMM yyyy');
    void act(String action) => page._do(context, order, progress, action);
    final arrivedLines =
        order.lines.where((l) => progress.remaining(l) <= 0).length;
    final expected = order.expected;
    final late = status == OrderStatus.late;

    return DetailScaffold(
      listKey: const ValueKey('order-page'),
      header: DetailHeader(
        title: order.number,
        backTo: '/inventory/orders',
        tag: OrderStatusTag(status),
        actions: [
          BarAction(
            key: const ValueKey('order-share'),
            icon: AppIcons.share,
            label: tr('Share'),
            onTap: () => act('share'),
          ),
          if (open)
            BarAction(
              key: const ValueKey('send-order'),
              icon: Icons.chat_rounded,
              label: tr('WhatsApp'),
              onTap: () => page._whatsApp(context, order),
            ),
          if (open && !progress.anyReceived)
            BarAction(
              key: const ValueKey('order-edit'),
              icon: AppIcons.edit,
              label: tr('Edit'),
              onTap: () => act('edit'),
            ),
          if (open && progress.anyReceived)
            BarAction(
              key: const ValueKey('order-close'),
              icon: Icons.task_alt_rounded,
              label: tr('Finish this order'),
              onTap: () => act('close'),
            ),
          if (open && !progress.anyReceived)
            BarAction(
              key: const ValueKey('order-cancel'),
              icon: Icons.cancel_outlined,
              label: tr('Cancel order'),
              onTap: () => act('cancel'),
            ),
          if (order.state != 'open' && !progress.allReceived)
            BarAction(
              key: const ValueKey('order-reopen'),
              icon: Icons.replay_rounded,
              label: tr('Open again'),
              onTap: () => act('reopen'),
            ),
        ],
        danger: BarAction(
          key: const ValueKey('order-delete'),
          icon: AppIcons.delete,
          label: tr('Delete'),
          onTap: () => act('delete'),
        ),
        primary: open
            ? BarAction(
                key: const ValueKey('receive-order'),
                icon: AppIcons.receive,
                label: progress.anyReceived
                    ? tr('Receive the rest')
                    : tr('It has arrived'),
                onTap: () => context.push('/inventory/receive', extra: order),
              )
            : null,
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('order-total'),
            icon: AppIcons.wallet,
            title: tr('Expected cost'),
            value: order.total > 0 ? formatTzs(order.total) : '—',
            note: order.total > 0 ? null : tr('No costs entered'),
            color: colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('order-arrived-cost'),
            icon: AppIcons.receive,
            title: tr('Arrived so far'),
            value: formatTzs(progress.receivedCost),
            color: colors.success,
          ),
          TotalCard(
            key: const ValueKey('order-lines'),
            icon: AppIcons.stock,
            title: tr('Items'),
            value: '$arrivedLines / ${order.lines.length}',
            note: tr('Arrived in full'),
            color: progress.allReceived ? colors.success : colors.warning,
          ),
          TotalCard(
            key: const ValueKey('order-due'),
            icon: AppIcons.calendar,
            title: tr('Deliver by'),
            value: expected == null ? '—' : day.format(expected),
            note: late ? tr('Late') : null,
            color: late ? colors.danger : colors.accent,
            tinted: late,
          ),
        ]),
        const SizedBox(height: 20),
        DetailColumns(
          main: _OrderLines(order: order, progress: progress),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DetailPanel(
                key: const ValueKey('order-details'),
                title: tr('Details'),
                child: Column(children: [
                  FactRow(tr('Ordered'), day.format(order.date)),
                  if (expected != null)
                    FactRow(tr('Deliver by'), day.format(expected),
                        valueColor: late ? colors.danger : null),
                  if (order.byName.isNotEmpty)
                    FactRow(tr('Made by'), order.byName),
                  if (order.note.isNotEmpty) FactRow(tr('Note'), order.note),
                ]),
              ),
              const SizedBox(height: 16),
              DetailPanel(
                key: const ValueKey('order-supplier'),
                title: tr('Supplier'),
                action: supplier == null
                    ? null
                    : TextButton(
                        key: const ValueKey('order-supplier-edit'),
                        onPressed: () =>
                            editSupplier(context, supplier: supplier),
                        child: Text(tr('Edit')),
                      ),
                child: Row(
                  children: [
                    IconChip(
                      icon: Icons.local_shipping_outlined,
                      color: colors.accent,
                      background: colors.accentSoft,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.supplierName.isEmpty
                                ? tr('No supplier')
                                : supplier?.name ?? order.supplierName,
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary),
                          ),
                          if (supplier != null)
                            Text(
                              supplier!.phone.isEmpty
                                  ? tr('Add a number to send orders faster')
                                  : supplier!.phone,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  color: colors.textSecondary),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What was ordered, how much came and what is still to come.
class _OrderLines extends StatelessWidget {
  final PurchaseOrder order;
  final OrderProgress progress;

  const _OrderLines({required this.order, required this.progress});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    TextStyle cell({bool bold = false, Color? color}) => TextStyle(
        fontSize: 14.5,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: color ?? colors.textPrimary);
    return DetailPanel(
      key: const ValueKey('order-items'),
      title: tr('Items'),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TableHead(columns: [
            (tr('Product'), null, false),
            (tr('Ordered'), 110, true),
            (tr('Arrived'), 110, true),
            (tr('Cost each'), 120, true),
            (tr('Total'), 130, true),
          ], padding: const EdgeInsets.fromLTRB(22, 4, 22, 10)),
          for (var i = 0; i < order.lines.length; i++)
            Builder(builder: (context) {
              final l = order.lines[i];
              final got = progress.receivedOf(l);
              final left = progress.remaining(l);
              final (color, background, icon) = left <= 0
                  ? (colors.success, colors.successSoft, Icons.check_rounded)
                  : got > 0
                      ? (
                          colors.warning,
                          colors.warningSoft,
                          Icons.hourglass_bottom_rounded
                        )
                      : (
                          colors.accent,
                          colors.accentSoft,
                          Icons.inventory_2_outlined
                        );
              return Container(
                key: ValueKey('order-line-$i'),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.divider)),
                ),
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          IconChip(
                              icon: icon, color: color, background: background),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(l.productName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: cell(bold: true)),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: Text(qtyWithUnit(l.quantity, l.unit),
                          textAlign: TextAlign.right, style: cell()),
                    ),
                    SizedBox(
                      width: 110,
                      child: Text(got > 0 ? formatQty(got) : '—',
                          textAlign: TextAlign.right,
                          style: cell(color: got > 0 ? color : null)),
                    ),
                    SizedBox(
                      width: 120,
                      child: Text(
                          l.unitCost > 0 ? formatTzs(l.unitCost) : '—',
                          textAlign: TextAlign.right,
                          style: cell()),
                    ),
                    SizedBox(
                      width: 130,
                      child: Text(l.total > 0 ? formatTzs(l.total) : '—',
                          textAlign: TextAlign.right, style: cell(bold: true)),
                    ),
                  ],
                ),
              );
            }),
          if (order.total > 0)
            Container(
              decoration: BoxDecoration(
                color: colors.stepperBg,
                border: Border(top: BorderSide(color: colors.divider)),
              ),
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(tr('Total'),
                        style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                  ),
                  Text(formatTzs(order.total),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
