part of 'invoices_page.dart';

/// Invoices and estimates on a computer: tabs and the new button at the
/// top, totals under them, then a table with status chips and search.
class _DesktopInvoices extends StatelessWidget {
  final _InvoicesPageState page;

  const _DesktopInvoices(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final kind = p._kind;
    final isInvoice = kind == InvoiceKind.invoice;
    final all = context.select((InvoicesCubit c) => c.state.of(kind));
    final payments = context.select((CustomersCubit c) => c.state.payments);
    final now = p.widget.now;
    final statusOf = {for (final i in all) i.id: i.status(payments, now: now)};
    final q = p._query.trim().toLowerCase();
    final shown = all.where((i) {
      if (p._status != null && statusOf[i.id] != p._status) return false;
      if (q.isEmpty) return true;
      return i.number.toLowerCase().contains(q) ||
          i.customerName.toLowerCase().contains(q);
    }).toList();

    int count(InvoiceStatus s) => statusOf.values.where((v) => v == s).length;
    var toCollect = 0.0, overdue = 0.0, openValue = 0.0, acceptedValue = 0.0;
    for (final i in all) {
      final s = statusOf[i.id]!;
      if (isInvoice) {
        final balance = i.balance(payments);
        if (s == InvoiceStatus.cancelled || balance <= 0) continue;
        toCollect += balance;
        if (s == InvoiceStatus.overdue) overdue += balance;
      } else if (s == InvoiceStatus.open) {
        openValue += i.total;
      } else if (s == InvoiceStatus.accepted) {
        acceptedValue += i.total;
      }
    }

    final totals = TotalGrid(
      children: isInvoice
          ? [
              TotalCard(
                key: const ValueKey('invoices-collect'),
                icon: AppIcons.cash,
                title: tr('To collect'),
                value: formatTzs(toCollect),
                color: colors.accent,
                tinted: true,
              ),
              TotalCard(
                key: const ValueKey('invoices-overdue'),
                icon: AppIcons.warning,
                title: tr('Overdue'),
                value: formatTzs(overdue),
                note: trn(count(InvoiceStatus.overdue), '{n} invoice',
                    '{n} invoices'),
                color: colors.danger,
                onTap: () =>
                    p._set(() => p._status = InvoiceStatus.overdue),
              ),
              TotalCard(
                key: const ValueKey('invoices-paid'),
                icon: AppIcons.done,
                title: tr('Paid'),
                value: '${count(InvoiceStatus.paid)}',
                color: colors.success,
                onTap: () => p._set(() => p._status = InvoiceStatus.paid),
              ),
              TotalCard(
                key: const ValueKey('invoices-count'),
                icon: AppIcons.invoice,
                title: tr('Invoices'),
                value: '${all.length}',
                color: colors.coral,
                onTap: () => p._set(() => p._status = null),
              ),
            ]
          : [
              TotalCard(
                key: const ValueKey('invoices-open'),
                icon: AppIcons.clock,
                title: tr('Open'),
                value: formatTzs(openValue),
                note: trn(count(InvoiceStatus.open),
                    '{n} waiting for a yes', '{n} waiting for a yes'),
                color: colors.accent,
                tinted: true,
              ),
              TotalCard(
                key: const ValueKey('invoices-accepted'),
                icon: AppIcons.done,
                title: tr('Accepted'),
                value: formatTzs(acceptedValue),
                note: trn(count(InvoiceStatus.accepted), '{n} estimate',
                    '{n} estimates'),
                color: colors.success,
                onTap: () =>
                    p._set(() => p._status = InvoiceStatus.accepted),
              ),
              TotalCard(
                key: const ValueKey('invoices-expired'),
                icon: AppIcons.warning,
                title: tr('Expired'),
                value: '${count(InvoiceStatus.expired)}',
                color: colors.warning,
                onTap: () =>
                    p._set(() => p._status = InvoiceStatus.expired),
              ),
              TotalCard(
                key: const ValueKey('invoices-count'),
                icon: AppIcons.estimate,
                title: tr('Estimates'),
                value: '${all.length}',
                color: colors.coral,
                onTap: () => p._set(() => p._status = null),
              ),
            ],
    );

    final header = DesktopPageHeader(
      icon: isInvoice ? AppIcons.invoice : AppIcons.estimate,
      title: tr('Invoices & estimates'),
      middle: PageTabs<InvoiceKind>(
        tabs: [
          (InvoiceKind.invoice, tr('Invoices')),
          (InvoiceKind.estimate, tr('Estimates')),
        ],
        selected: kind,
        onTap: (v) => p._set(() {
          p._kind = v;
          p._status = null;
        }),
      ),
      primary: BarAction(
        key: const ValueKey('new-invoice'),
        icon: AppIcons.add,
        label: isInvoice ? tr('New invoice') : tr('New estimate'),
        onTap: p._new,
      ),
    );

    final table = _InvoiceTable(
      page: p,
      all: all,
      shown: shown,
      statusOf: statusOf,
      payments: payments,
      count: count,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            p._searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f1):
            p._searchFocus.requestFocus,
      },
      child: Scaffold(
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
            key: const ValueKey('invoices-page'),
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
      ),
    );
  }
}

const _numberWidth = 130.0;
const _dateWidth = 120.0;
const _statusWidth = 150.0;
const _moneyWidth = 140.0;

class _InvoiceTable extends StatelessWidget {
  final _InvoicesPageState page;
  final List<Invoice> all;
  final List<Invoice> shown;
  final Map<String, InvoiceStatus> statusOf;
  final List<DebtPayment> payments;
  final int Function(InvoiceStatus) count;

  const _InvoiceTable({
    required this.page,
    required this.all,
    required this.shown,
    required this.statusOf,
    required this.payments,
    required this.count,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final isInvoice = p._kind == InvoiceKind.invoice;
    return TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      // Starts at the left again on the other tab.
                      key: ValueKey(p._kind),
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          CountChip(
                            key: const ValueKey('invoices-filter-all'),
                            label: tr('All'),
                            count: all.length,
                            selected: p._status == null,
                            onTap: () => p._set(() => p._status = null),
                          ),
                          for (final s in p._filters) ...[
                            const SizedBox(width: 8),
                            CountChip(
                              key: ValueKey('invoices-filter-${s.name}'),
                              label: s.label,
                              count: count(s),
                              selected: p._status == s,
                              onTap: () => p._set(() =>
                                  p._status = p._status == s ? null : s),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: wide ? 280 : 220,
                    child: TableSearchBox(
                      key: const ValueKey('invoices-search'),
                      controller: p._search,
                      focusNode: p._searchFocus,
                      hint: tr('Number or customer'),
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
                (tr('Number'), _numberWidth, false),
                (tr('Customer'), null, false),
                (tr('Date'), _dateWidth, false),
                if (wide)
                  (isInvoice ? tr('Due') : tr('Valid until'), _dateWidth,
                      false),
                (tr('Status'), _statusWidth, false),
                (tr('Amount'), _moneyWidth, true),
                if (wide && isInvoice) (tr('Balance'), _moneyWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: shown.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: all.isEmpty
                            ? EmptyState(
                                icon: isInvoice
                                    ? Icons.description_outlined
                                    : Icons.request_quote_outlined,
                                title: isInvoice
                                    ? tr('No invoices yet')
                                    : tr('No estimates yet'),
                                message: isInvoice
                                    ? tr('Send a customer a proper A4 invoice and '
                                        'track what they still owe.')
                                    : tr('Give a customer a price quote. Turn it '
                                        'into an invoice when they agree.'),
                                action: AppButton(
                                  label: isInvoice
                                      ? tr('New invoice')
                                      : tr('New estimate'),
                                  icon: Icons.add_rounded,
                                  expand: false,
                                  height: 44,
                                  onPressed: p._new,
                                ),
                              )
                            : EmptyState(
                                icon: Icons.search_off_rounded,
                                title: tr('Nothing matches'),
                                message:
                                    tr('Try another number, name or filter.'),
                              ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('invoices-list'),
                      padding: EdgeInsets.zero,
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _InvoiceLine(
                        key: ValueKey('invoice-${shown[i].id}'),
                        invoice: shown[i],
                        status: statusOf[shown[i].id]!,
                        payments: payments,
                        wide: wide,
                      ),
                    ),
            ),
          ],
        );
      }),
    );
  }
}

class _InvoiceLine extends StatelessWidget {
  final Invoice invoice;
  final InvoiceStatus status;
  final List<DebtPayment> payments;
  final bool wide;

  const _InvoiceLine({
    super.key,
    required this.invoice,
    required this.status,
    required this.payments,
    required this.wide,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final inv = invoice;
    final (color, background) = invoiceStatusColors(context, status);
    final cancelled = status == InvoiceStatus.cancelled;
    final balance = inv.balance(payments);
    final cell = TextStyle(fontSize: 14.5, color: colors.textSecondary);
    final date = DateFormat('d MMM y');
    return InkWell(
      onTap: () => context.push('/invoices/${inv.id}'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 13, 20, 13),
          child: Row(
            children: [
              SizedBox(
                width: _numberWidth,
                child: Text(inv.number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.accent)),
              ),
              Expanded(
                child: Text(
                    inv.customerName.isEmpty
                        ? tr('Walk-in customer')
                        : inv.customerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
              ),
              SizedBox(
                width: _dateWidth,
                child: Text(date.format(inv.date), style: cell),
              ),
              if (wide)
                SizedBox(
                  width: _dateWidth,
                  child: Text(
                      inv.dueDate == null ? '—' : date.format(inv.dueDate!),
                      style: status == InvoiceStatus.overdue
                          ? cell.copyWith(
                              color: colors.danger,
                              fontWeight: FontWeight.w600)
                          : cell),
                ),
              SizedBox(
                width: _statusWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StatusTag(
                      label: status.label,
                      color: color,
                      background: background),
                ),
              ),
              SizedBox(
                width: _moneyWidth,
                child: Text(formatTzs(inv.total),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        decoration:
                            cancelled ? TextDecoration.lineThrough : null,
                        color: colors.textPrimary)),
              ),
              if (wide && !inv.isEstimate)
                SizedBox(
                  width: _moneyWidth,
                  child: Text(
                      cancelled || balance <= 0 ? '—' : formatTzs(balance),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: balance > 0 && !cancelled
                              ? colors.danger
                              : colors.textMuted)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
