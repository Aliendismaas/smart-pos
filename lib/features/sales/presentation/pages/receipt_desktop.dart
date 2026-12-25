part of 'receipt_page.dart';

/// One sale (or refund) on a computer: the buttons on top, totals, then
/// the items as a table beside the details and returns.
class _DesktopReceipt extends StatelessWidget {
  final _ReceiptViewState view;
  final SaleTransaction sale;
  final ReturnStatus status;
  final List<SaleTransaction> returns;
  final List<double> returned;
  final bool canReturn;

  const _DesktopReceipt({
    required this.view,
    required this.sale,
    required this.status,
    required this.returns,
    required this.returned,
    required this.canReturn,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final refund = sale.isReturn;
    final paid = PaymentStyle.of(context, sale.paymentMethod);
    final invoice = context.watch<InvoicesCubit?>()?.state.forSale(sale.id);
    final units = sale.items.fold<double>(0, (n, i) => n + i.quantity.abs());
    final back = returns.fold<double>(0, (sum, r) => sum - r.totalAmount);
    final day = DateFormat('EEE, d MMM y · HH:mm');

    final (String tag, Color tagColor, Color tagBackground) = refund
        ? sale.isPayLater
            ? (tr('Taken off debt'), colors.danger, colors.dangerSoft)
            : (
                tr('Refunded · {label}', {'label': paid.label}),
                colors.danger,
                colors.dangerSoft
              )
        : sale.isPayLater
            ? (tr('On credit'), colors.warning, colors.warningSoft)
            : (
                tr('Paid · {label}', {'label': paid.label}),
                colors.success,
                colors.successSoft
              );

    final details = DetailPanel(
      key: const ValueKey('receipt-details'),
      title: tr('Details'),
      child: Column(children: [
        FactRow(refund ? tr('Refund no.') : tr('Receipt no.'),
            '#${sale.receiptNumber}'),
        if (refund)
          FactRow(tr('Return of'), '#${sale.returnOfReceipt}',
              onTap: () => context.push('/sales/receipt/${sale.returnOfId}')),
        if (refund && (sale.returnNote ?? '').isNotEmpty)
          FactRow(tr('Reason'), sale.returnNote!),
        if (invoice != null)
          FactRow(tr('Invoice'), invoice.number,
              onTap: () => context.push('/invoices/${invoice.id}')),
        FactRow(
            tr('Customer'),
            (sale.customerName ?? '').isEmpty
                ? tr('Walk-in customer')
                : sale.customerName!,
            onTap: sale.customerId == null
                ? null
                : () => context.push('/customers/${sale.customerId}')),
        if ((sale.servedByName ?? '').isNotEmpty)
          FactRow(refund ? tr('Refunded by') : tr('Served by'),
              sale.servedByName!),
        FactRow(tr('Date'), day.format(sale.dateTime)),
        FactRow(tr('Payment'), refund && sale.isPayLater
            ? tr('Taken off debt')
            : paid.label),
      ]),
    );

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        details,
        if (returns.isNotEmpty) ...[
          const SizedBox(height: 16),
          _DesktopReturns(returns: returns, total: back),
        ],
      ],
    );

    return DetailScaffold(
      listKey: const ValueKey('receipt-page'),
      header: DetailHeader(
        title: refund
            ? tr('Refund #{number}', {'number': sale.receiptNumber})
            : tr('Receipt #{number}', {'number': sale.receiptNumber}),
        backTo: '/sales',
        tag: DetailTag(
            label: tag, color: tagColor, background: tagBackground),
        actions: [
          BarAction(
            key: const ValueKey('send-whatsapp'),
            icon: Icons.chat_rounded,
            label: tr('WhatsApp'),
            onTap: view._send,
          ),
          BarAction(
            key: const ValueKey('receipt-share'),
            icon: Icons.ios_share_rounded,
            label: view._sharing ? tr('Preparing…') : tr('Share'),
            onTap: view._sharing ? null : view._share,
          ),
          if (canReturn)
            BarAction(
              key: const ValueKey('return-items'),
              icon: Icons.assignment_return_outlined,
              label: tr('Return items'),
              onTap: () =>
                  context.push('/sales/return/${sale.id}', extra: sale),
            ),
        ],
        primary: BarAction(
          key: const ValueKey('receipt-reprint'),
          icon: Icons.print_outlined,
          label: context.select((BillingBloc b) => b.state.isPrinting)
              ? tr('Printing…')
              : tr('Reprint'),
          onTap: context.select((BillingBloc b) => b.state.isPrinting)
              ? null
              : view._reprint,
        ),
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('receipt-total'),
            icon: refund ? Icons.assignment_return_outlined : AppIcons.sales,
            title: refund ? tr('Refund') : tr('Total'),
            value: formatTzs(sale.totalAmount.abs()),
            note: sale.plainDiscount.abs() > 0
                ? tr('After {amount} off',
                    {'amount': formatTzs(sale.plainDiscount.abs())})
                : null,
            color: refund ? colors.danger : colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('receipt-items'),
            icon: AppIcons.stock,
            title: tr('Items'),
            value: formatQty(units),
            note: trn(sale.items.length, '{n} product', '{n} products'),
            color: colors.accent,
          ),
          TotalCard(
            key: const ValueKey('receipt-paid-by'),
            icon: paid.icon,
            title: tr('Payment'),
            value: refund && sale.isPayLater ? tr('Taken off debt') : paid.label,
            note: DateFormat('d MMM y, HH:mm').format(sale.dateTime),
            color: paid.color,
          ),
          if (!refund)
            TotalCard(
              key: const ValueKey('receipt-returned'),
              icon: Icons.assignment_return_outlined,
              title: tr('Returned'),
              value: formatTzs(back),
              note: switch (status) {
                ReturnStatus.fully => tr('Fully returned'),
                ReturnStatus.partly => tr('Partly returned'),
                ReturnStatus.none => tr('Nothing returned'),
              },
              color: back > 0 ? colors.danger : colors.success,
            ),
        ]),
        const SizedBox(height: 20),
        DetailColumns(
          main: _DesktopItems(sale: sale, returned: returned),
          side: side,
          sideWidth: 400,
        ),
      ],
    );
  }
}

/// The items as a table, the money lines under it.
class _DesktopItems extends StatelessWidget {
  final SaleTransaction sale;
  final List<double> returned;

  const _DesktopItems({required this.sale, required this.returned});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final shopState = context.watch<ShopBloc>().state;
    final shop = shopState is ShopLoaded ? shopState.shop : null;
    final vat = shop?.vatIn(sale.totalAmount.abs()) ?? 0;

    Widget money(String label, String value,
            {Color? color, bool strong = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const Spacer(),
              Text(label,
                  style: TextStyle(
                      fontSize: strong ? 16 : 14.5,
                      fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                      color: color ??
                          (strong
                              ? colors.textPrimary
                              : colors.textSecondary))),
              SizedBox(
                width: 170,
                child: Text(value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: strong ? 18 : 14.5,
                        fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                        color: color ?? colors.textPrimary)),
              ),
            ],
          ),
        );

    return DetailPanel(
      key: const ValueKey('receipt-lines'),
      title: sale.isReturn ? tr('Items returned') : tr('Items'),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TableHead(columns: [
            (tr('Product'), null, false),
            (tr('Quantity'), 110, true),
            (tr('Price'), 140, true),
            (tr('Total'), 150, true),
          ], padding: const EdgeInsets.fromLTRB(22, 4, 22, 10)),
          for (var i = 0; i < sale.items.length; i++)
            Container(
              key: ValueKey('receipt-line-$i'),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.divider)),
              ),
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sale.items[i].productName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary)),
                        if (i < returned.length && returned[i] > 0)
                          Text(
                              tr('{returned} returned',
                                  {'returned': formatQty(returned[i])}),
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.danger)),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 110,
                    child: Text(
                        qtyWithUnit(sale.items[i].quantity.abs(),
                            sale.items[i].unit),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                  ),
                  SizedBox(
                    width: 140,
                    child: Text(formatTzs(sale.items[i].price),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textSecondary)),
                  ),
                  SizedBox(
                    width: 150,
                    child: Text(formatTzs(sale.items[i].total.abs()),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                  ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.divider)),
            ),
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sale.discountAmount.abs() > 0 || sale.charges.isNotEmpty)
                  money(tr('Subtotal'), formatTzs(sale.subtotal.abs())),
                if (sale.plainDiscount.abs() > 0)
                  money(tr('Discount'),
                      '- ${formatTzs(sale.plainDiscount.abs())}',
                      color: colors.warning),
                if ((sale.points?.value ?? 0) != 0)
                  money(
                      tr('Points used ({n})', {'n': sale.points!.used.abs()}),
                      '- ${formatTzs(sale.points!.value.abs())}',
                      color: colors.warning),
                for (final c in sale.charges)
                  money(c.name, formatTzs(c.amount.abs())),
                money(sale.isReturn ? tr('Refund') : tr('Total'),
                    formatTzs(sale.totalAmount.abs()),
                    strong: true),
                if ((sale.points?.earned ?? 0) != 0)
                  money(
                      sale.isReturn
                          ? tr('Points taken back')
                          : tr('Points earned'),
                      '${sale.points!.earned.abs()}',
                      color: colors.accent),
                if (sale.isReturn &&
                    sale.points != null &&
                    sale.points!.used != 0)
                  money(tr('Points given back'), '${sale.points!.used.abs()}',
                      color: colors.accent),
                if (vat > 0) money(ReceiptExtras.vatLabel, formatTzs(vat)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The refunds made on a sale, each opening its own page.
class _DesktopReturns extends StatelessWidget {
  final List<SaleTransaction> returns;
  final double total;

  const _DesktopReturns({required this.returns, required this.total});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return DetailPanel(
      key: const ValueKey('receipt-returns'),
      title: tr('Returns'),
      action: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Text('−${formatTzs(total)}',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.danger)),
      ),
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Column(
        children: [
          for (final r in returns)
            InkWell(
              key: ValueKey('receipt-return-${r.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => context.push('/sales/receipt/${r.id}', extra: r),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    IconChip(
                      icon: Icons.assignment_return_outlined,
                      color: colors.danger,
                      background: colors.dangerSoft,
                      size: 36,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              r.items
                                  .map((i) =>
                                      '${formatQty(i.quantity.abs())}× ${i.productName}')
                                  .join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary)),
                          Text(
                              [
                                DateFormat('d MMM, HH:mm').format(r.dateTime),
                                if ((r.returnNote ?? '').isNotEmpty)
                                  r.returnNote!,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13, color: colors.textSecondary)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(formatTzs(r.totalAmount.abs()),
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
