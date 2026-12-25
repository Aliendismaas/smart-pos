part of 'invoice_page.dart';

/// One invoice or estimate on a computer: number, state and buttons on
/// top, four totals, the invoice itself beside its details, payments and
/// what else can be done.
class _DesktopInvoice extends StatelessWidget {
  final _InvoiceViewState view;
  final Invoice invoice;
  final InvoiceStatus status;
  final List<DebtPayment> payments;
  final double paid;
  final double balance;
  final Invoice? from;
  final Invoice? to;
  final bool canRefund;

  const _DesktopInvoice({
    required this.view,
    required this.invoice,
    required this.status,
    required this.payments,
    required this.paid,
    required this.balance,
    required this.from,
    required this.to,
    required this.canRefund,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final (tagColor, tagBackground) = invoiceStatusColors(context, status);
    final day = DateFormat('d MMM y');
    final due = invoice.dueDate;
    final busy = view._busy;
    final estimate = invoice.isEstimate;
    final estimateOpen =
        estimate && !invoice.isConverted && !invoice.isDeclined;
    final open = !estimate && !invoice.isCancelled;
    final canPay = open && balance > 0 && invoice.customerId != null;
    final overdue = status == InvoiceStatus.overdue;
    final cubit = context.read<InvoicesCubit>();

    final paper = DetailPanel(
      key: const ValueKey('invoice-paper-panel'),
      title: '${invoice.kind.label} ${invoice.number}',
      action: TextButton.icon(
        key: const ValueKey('invoice-preview'),
        onPressed: () =>
            context.push('/invoices/preview', extra: (invoice, paid)),
        icon: Icon(Icons.visibility_outlined, size: 18, color: colors.accent),
        label: Text(tr('Preview PDF')),
      ),
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
      child: Container(
        color: colors.stepperBg,
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: InvoicePaper(
              key: const ValueKey('invoice-paper'),
              invoice: invoice,
              shop: view._shop,
              paid: paid,
            ),
          ),
        ),
      ),
    );

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DetailPanel(
          key: const ValueKey('invoice-details'),
          title: tr('Details'),
          child: Column(children: [
            FactRow(
              estimate ? tr('For') : tr('Bill to'),
              invoice.customerName.isEmpty
                  ? tr('Walk-in customer')
                  : invoice.customerName,
              onTap: invoice.customerId == null
                  ? null
                  : () => context.push('/customers/${invoice.customerId}'),
            ),
            FactRow(tr('Date'), day.format(invoice.date)),
            if (due != null)
              FactRow(estimate ? tr('Valid until') : tr('Due by'),
                  day.format(due),
                  valueColor: overdue ? colors.danger : null),
            if (from != null)
              FactRow(tr('From estimate'), from!.number,
                  onTap: () => context.push('/invoices/${from!.id}')),
            if (to != null)
              FactRow(tr('Turned into'), to!.number,
                  onTap: () => context.push('/invoices/${to!.id}')),
            if (invoice.saleId != null)
              FactRow(tr('Sale'), tr('View receipt'),
                  onTap: () =>
                      context.push('/sales/receipt/${invoice.saleId}')),
          ]),
        ),
        if (!estimate) ...[
          const SizedBox(height: 16),
          DetailPanel(
            key: const ValueKey('invoice-payments'),
            title: tr('Payments'),
            action: canPay
                ? TextButton.icon(
                    key: const ValueKey('record-payment-side'),
                    onPressed: busy ? null : view._recordPayment,
                    icon: Icon(AppIcons.add, size: 18, color: colors.accent),
                    label: Text(tr('Record payment')),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (invoice.paidUpfront <= 0 && payments.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(tr('No payments yet.'),
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textSecondary)),
                  ),
                if (invoice.paidUpfront > 0)
                  _PaymentRow(
                    amount: invoice.paidUpfront,
                    note: tr('Paid when issued · {paymentMethod}',
                        {'paymentMethod': invoice.paymentMethod}),
                  ),
                for (final p in payments)
                  _PaymentRow(
                    amount: p.amount,
                    note: '${DateFormat('d MMM y, HH:mm').format(p.time)}'
                        ' · ${paymentLabel(p.method)}',
                  ),
              ],
            ),
          ),
        ],
        if (invoice.notes.isNotEmpty) ...[
          const SizedBox(height: 16),
          DetailPanel(
            title: tr('Terms or notes'),
            child: Text(invoice.notes,
                style: TextStyle(fontSize: 14.5, color: colors.textPrimary)),
          ),
        ],
        if (estimate && !invoice.isConverted) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const ValueKey('invoice-decline'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              side: BorderSide(color: colors.border),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: busy
                ? null
                : () => view._run(() async {
                      await cubit.setDeclined(invoice, !invoice.isDeclined);
                    }),
            icon: Icon(
                invoice.isDeclined
                    ? Icons.replay_rounded
                    : Icons.do_not_disturb_alt_outlined,
                size: 19,
                color: colors.textSecondary),
            label: Text(
                invoice.isDeclined
                    ? tr('Reopen estimate')
                    : tr('Mark as declined'),
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
          ),
        ],
      ],
    );

    return DetailScaffold(
      listKey: const ValueKey('invoice-page'),
      header: DetailHeader(
        title: invoice.number,
        backTo: '/invoices',
        tag: DetailTag(
          label: '${invoice.kind.label} · ${status.label}',
          color: tagColor,
          background: tagBackground,
        ),
        actions: [
          BarAction(
            key: const ValueKey('invoice-print'),
            icon: AppIcons.printer,
            label: tr('Print'),
            onTap: busy ? null : view._print,
          ),
          BarAction(
            key: const ValueKey('invoice-share'),
            icon: AppIcons.share,
            label: tr('Share'),
            onTap: busy ? null : view._share,
          ),
          if (estimateOpen)
            BarAction(
              key: const ValueKey('invoice-edit'),
              icon: AppIcons.edit,
              label: tr('Edit'),
              onTap: () => context.push('/invoices/new',
                  extra: InvoiceEditorArgs(invoice)),
            ),
          if (open)
            BarAction(
              key: const ValueKey('invoice-edit'),
              icon: AppIcons.edit,
              label: tr('Edit details'),
              onTap: () => context.push('/invoices/new',
                  extra: InvoiceEditorArgs(invoice, detailsOnly: true)),
            ),
        ],
        danger: estimate
            ? BarAction(
                key: const ValueKey('invoice-delete'),
                icon: AppIcons.delete,
                label: tr('Delete estimate'),
                onTap: busy ? null : view._delete,
              )
            : open && canRefund
                ? BarAction(
                    key: const ValueKey('cancel-invoice'),
                    icon: Icons.block_rounded,
                    label: tr('Cancel invoice'),
                    onTap: busy ? null : view._cancel,
                  )
                : null,
        primary: canPay
            ? BarAction(
                key: const ValueKey('record-payment'),
                icon: Icons.payments_outlined,
                label: tr('Record payment'),
                onTap: busy ? null : view._recordPayment,
              )
            : estimateOpen
                ? BarAction(
                    key: const ValueKey('convert'),
                    icon: AppIcons.invoice,
                    label: tr('Turn into invoice'),
                    onTap: () => context.push('/invoices/new',
                        extra: InvoiceEditorArgs(invoice, convert: true)),
                  )
                : null,
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('invoice-total'),
            icon: AppIcons.invoice,
            title: tr('Total'),
            value: formatTzs(invoice.total),
            note: invoice.discount > 0
                ? tr('After {amount} off',
                    {'amount': formatTzs(invoice.discount)})
                : invoice.lines.length == 1
                    ? tr('1 item')
                    : tr('{count} items', {'count': invoice.lines.length}),
            color: colors.accent,
            tinted: true,
          ),
          if (estimate) ...[
            TotalCard(
              key: const ValueKey('invoice-valid'),
              icon: AppIcons.calendar,
              title: tr('Valid until'),
              value: due == null ? '—' : day.format(due),
              color: status == InvoiceStatus.expired
                  ? colors.danger
                  : colors.accent,
            ),
            TotalCard(
              key: const ValueKey('invoice-state'),
              icon: AppIcons.estimate,
              title: tr('Status'),
              value: status.label,
              color: tagColor,
            ),
          ] else ...[
            TotalCard(
              key: const ValueKey('invoice-paid'),
              icon: AppIcons.check,
              title: tr('Paid'),
              value: formatTzs(paid),
              color: colors.success,
            ),
            TotalCard(
              key: const ValueKey('invoice-balance'),
              icon: AppIcons.wallet,
              title: tr('Balance due'),
              value: invoice.isCancelled ? '—' : formatTzs(balance),
              color: balance > 0 && !invoice.isCancelled
                  ? (overdue ? colors.danger : colors.warning)
                  : colors.success,
              tinted: overdue,
            ),
            TotalCard(
              key: const ValueKey('invoice-due'),
              icon: AppIcons.calendar,
              title: tr('Due by'),
              value: due == null ? '—' : day.format(due),
              note: overdue ? tr('Overdue') : null,
              color: overdue ? colors.danger : colors.accent,
              tinted: overdue,
            ),
          ],
        ]),
        const SizedBox(height: 20),
        DetailColumns(main: paper, side: side, sideWidth: 400),
      ],
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final double amount;
  final String note;

  const _PaymentRow({required this.amount, required this.note});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          IconChip(
            icon: Icons.check_circle_outline_rounded,
            color: colors.success,
            background: colors.successSoft,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(formatTzs(amount),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
                Text(note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5, color: colors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
