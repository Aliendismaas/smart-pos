import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/go_back.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../customers/domain/customer.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/detail_parts.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/total_card.dart';
import '../../customers/presentation/customers_cubit.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../sales/presentation/bloc/sales_bloc.dart';
import '../../shop/domain/entities/shop.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../../staff/staff.dart';
import '../data/invoice_service.dart';
import '../domain/invoice.dart';
import '../invoice_pdf.dart';
import 'invoice_editor_page.dart';
import 'invoice_paper.dart';
import 'invoice_sheets.dart';
import 'invoices_cubit.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/utils/qty.dart';

part 'invoice_page_desktop.dart';

/// Colours for a status, the same on every screen.
(Color, Color) invoiceStatusColors(BuildContext context, InvoiceStatus s) {
  final c = PosColors.of(context);
  return switch (s) {
    InvoiceStatus.paid || InvoiceStatus.accepted => (c.success, c.successSoft),
    InvoiceStatus.overdue || InvoiceStatus.expired => (c.danger, c.dangerSoft),
    InvoiceStatus.unpaid || InvoiceStatus.partlyPaid => (
        c.warning,
        c.warningSoft
      ),
    InvoiceStatus.open => (c.accent, c.accentSoft),
    InvoiceStatus.cancelled || InvoiceStatus.declined => (
        c.textSecondary,
        c.stepperBg
      ),
  };
}

/// One invoice or estimate: where it stands, its items and payments, and
/// what can be done next.
class InvoicePage extends StatelessWidget implements DesktopLayout {
  final String invoiceId;

  /// Fixed clock for tests.
  final DateTime? now;

  const InvoicePage({super.key, required this.invoiceId, this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final invoice =
        context.select((InvoicesCubit c) => c.state.byId(invoiceId));
    if (invoice == null) {
      return Scaffold(
        backgroundColor: colors.panel,
        body: SafeArea(
          child: Column(
            children: [
              _Header(title: tr('Invoice')),
              Expanded(
                child: Center(
                  child: EmptyState(
                    icon: Icons.description_outlined,
                    title: tr('Not found'),
                    message: tr('This invoice is no longer on this phone.'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return _InvoiceView(invoice: invoice, now: now);
  }
}

class _Header extends StatelessWidget {
  final String title;

  const _Header({required this.title});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: () => context.goBack('/invoices'),
            icon: Icon(AppIcons.back,
                size: 26, color: colors.textPrimary),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppSize.pageTitle,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InvoiceView extends StatefulWidget {
  final Invoice invoice;
  final DateTime? now;

  const _InvoiceView({required this.invoice, this.now});

  @override
  State<_InvoiceView> createState() => _InvoiceViewState();
}

class _InvoiceViewState extends State<_InvoiceView> {
  bool _busy = false;

  Invoice get _invoice => widget.invoice;

  Shop get _shop {
    final state = context.read<ShopBloc>().state;
    return state is ShopLoaded ? state.shop : const Shop();
  }

  List<DebtPayment> get _payments =>
      context.read<CustomersCubit?>()?.state.payments ?? const [];

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (e) {
      if (mounted) {
        _snack(e is InvoiceException ? e.message : tr('Something went wrong.'),
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _reloadMoney() {
    context.read<SalesBloc?>()?.add(LoadDashboardEvent());
    context.read<ProductBloc?>()?.add(LoadProducts());
    context.read<CustomersCubit?>()?.load();
  }

  Future<void> _share() => _run(() async {
        await InvoicePdf.share(_invoice, _shop, paid: _invoice.paid(_payments));
      });

  Future<void> _print() => _run(() async {
        await InvoicePdf.print(_invoice, _shop, paid: _invoice.paid(_payments));
      });

  Future<void> _recordPayment() async {
    final balance = _invoice.balance(_payments);
    final result = await showInvoicePaymentSheet(context,
        invoice: _invoice, balance: balance);
    if (result == null || !mounted) return;
    final cubit = context.read<InvoicesCubit>();
    await _run(() async {
      await cubit.recordPayment(_invoice,
          amount: result.amount, method: result.method);
      if (!mounted) return;
      _reloadMoney();
      _snack(tr('Payment of {amount} recorded', {'amount': formatTzs(result.amount)}));
    });
  }

  Future<void> _cancel() async {
    final paid = _invoice.paid(_payments);
    final ok = await showConfirmSheet(
      context: context,
      title: tr('Cancel {number}?', {'number': _invoice.number}),
      message: [
        _invoice.paidUpfront > 0
            ? tr('The items go back in stock and the sale is reversed as a '
                'refund.')
            : tr('The items go back in stock and the sale is reversed, so it '
                'comes off {name}\'s account.', {'name': _invoice.customerName}),
        if (paid > 0 && _invoice.paidUpfront == 0)
          tr('The {amount} already paid stays as credit.',
              {'amount': formatTzs(paid)}),
        tr('This can\'t be undone.'),
      ].join(' '),
      actionLabel: tr('Cancel invoice'),
      keepLabel: tr('Keep'),
    );
    if (!ok || !mounted) return;
    final cubit = context.read<InvoicesCubit>();
    await _run(() async {
      final staff = StaffSession.instance.current;
      await cubit.cancel(_invoice,
          servedById: staff?.id, servedByName: staff?.name);
      if (!mounted) return;
      _reloadMoney();
      _snack(tr('{number} cancelled', {'number': _invoice.number}));
    });
  }

  Future<void> _delete() async {
    final ok = await showConfirmSheet(
      context: context,
      title: tr('Delete {number}?', {'number': _invoice.number}),
      message: tr('The estimate is removed. Nothing was sold, so stock and '
          'money don\'t change.'),
      actionLabel: tr('Delete'),
    );
    if (!ok || !mounted) return;
    final cubit = context.read<InvoicesCubit>();
    final router = GoRouter.of(context);
    await _run(() async {
      await cubit.deleteEstimate(_invoice);
      router.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final invoice = _invoice;
    final payments = context.select((CustomersCubit c) => c.state.payments);
    final linked = payments.where((p) => p.invoiceId == invoice.id).toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    final status = invoice.status(payments, now: widget.now);
    final (tagColor, tagBackground) = invoiceStatusColors(context, status);
    final paid = invoice.paid(payments);
    final balance = invoice.balance(payments);
    final dateFormat = DateFormat('d MMM y');
    final due = invoice.dueDate;
    final cubit = context.read<InvoicesCubit>();
    final from = invoice.fromEstimateId == null
        ? null
        : cubit.state.byId(invoice.fromEstimateId!);
    final to = invoice.convertedToId == null
        ? null
        : cubit.state.byId(invoice.convertedToId!);
    final estimateOpen =
        invoice.isEstimate && !invoice.isConverted && !invoice.isDeclined;
    final canRefund = StaffSession.instance.can(Permission.giveRefunds);
    if (DesktopScope.of(context)) {
      return _DesktopInvoice(
        view: this,
        invoice: invoice,
        status: status,
        payments: linked,
        paid: paid,
        balance: balance,
        from: from,
        to: to,
        canRefund: canRefund,
      );
    }

    Widget detail(String label, String value, {VoidCallback? onTap}) {
      final row = Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Text(label,
                style: TextStyle(fontSize: 14, color: colors.textSecondary)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                onTap == null ? value : '$value  ›',
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: onTap == null ? colors.textPrimary : colors.accent,
                ),
              ),
            ),
          ],
        ),
      );
      return onTap == null ? row : InkWell(onTap: onTap, child: row);
    }

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(title: invoice.number),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                children: [
                  SectionCard(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      children: [
                        IconChip(
                          icon: invoice.isEstimate
                              ? Icons.request_quote_outlined
                              : Icons.description_outlined,
                          color: tagColor,
                          background: tagBackground,
                          size: 56,
                          iconSize: 28,
                        ),
                        const SizedBox(height: 12),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatTzs(invoice.total),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        StatusTag(
                          label: '${invoice.kind.label} · ${status.label}',
                          color: tagColor,
                          background: tagBackground,
                        ),
                        const SizedBox(height: 14),
                        Divider(height: 1, color: colors.divider),
                        const SizedBox(height: 8),
                        detail(
                            invoice.isEstimate ? tr('For') : tr('Bill to'),
                            invoice.customerName.isEmpty
                                ? tr('Walk-in customer')
                                : invoice.customerName,
                            onTap: invoice.customerId == null
                                ? null
                                : () => context
                                    .push('/customers/${invoice.customerId}')),
                        detail(tr('Date'), dateFormat.format(invoice.date)),
                        if (due != null)
                          detail(invoice.isEstimate ? tr('Valid until') : tr('Due by'),
                              dateFormat.format(due)),
                        if (!invoice.isEstimate && !invoice.isCancelled) ...[
                          detail(tr('Paid'), formatTzs(paid)),
                          detail(tr('Balance due'), formatTzs(balance)),
                        ],
                        if (from != null)
                          detail(tr('From estimate'), from.number,
                              onTap: () =>
                                  context.push('/invoices/${from.id}')),
                        if (to != null)
                          detail(tr('Turned into'), to.number,
                              onTap: () => context.push('/invoices/${to.id}')),
                        if (invoice.saleId != null)
                          detail(tr('Sale'), tr('View receipt'),
                              onTap: () => context
                                  .push('/sales/receipt/${invoice.saleId}')),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr('Items'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        for (final l in invoice.lines)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${qtyWithUnit(l.quantity, l.unit)} × ${l.name}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  formatTzs(l.total),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Divider(height: 16, color: colors.divider),
                        if (invoice.discount > 0) ...[
                          detail(tr('Subtotal'), formatTzs(invoice.subtotal)),
                          detail(
                              tr('Discount'), '− ${formatTzs(invoice.discount)}'),
                        ],
                        detail(tr('Total'), formatTzs(invoice.total)),
                      ],
                    ),
                  ),
                  if (!invoice.isEstimate &&
                      (invoice.paidUpfront > 0 || linked.isNotEmpty)) ...[
                    SectionTitle(tr('Payments')),
                    MenuGroup(children: [
                      if (invoice.paidUpfront > 0)
                        MenuTile(
                          icon: Icons.check_circle_outline_rounded,
                          iconColor: colors.success,
                          iconBackground: colors.successSoft,
                          title: formatTzs(invoice.paidUpfront),
                          subtitle: tr('Paid when issued · '
                              '{paymentMethod}', {'paymentMethod': invoice.paymentMethod}),
                          showChevron: false,
                        ),
                      for (final p in linked)
                        MenuTile(
                          icon: Icons.check_circle_outline_rounded,
                          iconColor: colors.success,
                          iconBackground: colors.successSoft,
                          title: formatTzs(p.amount),
                          subtitle:
                              '${DateFormat('d MMM y, HH:mm').format(p.time)}'
                              ' · ${paymentLabel(p.method)}',
                          showChevron: false,
                        ),
                    ]),
                  ],
                  if (invoice.notes.isNotEmpty) ...[
                    SectionTitle(tr('Terms or notes')),
                    SectionCard(
                      child: Text(
                        invoice.notes,
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textPrimary),
                      ),
                    ),
                  ],
                  SectionTitle(tr('Actions')),
                  MenuGroup(children: [
                    if (!invoice.isEstimate &&
                        !invoice.isCancelled &&
                        balance > 0 &&
                        invoice.customerId != null)
                      MenuTile(
                        key: const ValueKey('record-payment'),
                        icon: Icons.payments_outlined,
                        iconColor: colors.success,
                        iconBackground: colors.successSoft,
                        title: tr('Record payment'),
                        subtitle: tr('{amount} still due', {'amount': formatTzs(balance)}),
                        onTap: _busy ? null : _recordPayment,
                      ),
                    if (estimateOpen)
                      MenuTile(
                        key: const ValueKey('convert'),
                        icon: Icons.receipt_long_outlined,
                        iconColor: colors.success,
                        iconBackground: colors.successSoft,
                        title: tr('Turn into invoice'),
                        subtitle: tr('The customer agreed: record the sale'),
                        onTap: () => context.push('/invoices/new',
                            extra: InvoiceEditorArgs(invoice, convert: true)),
                      ),
                    if (estimateOpen)
                      MenuTile(
                        icon: Icons.edit_outlined,
                        title: tr('Edit estimate'),
                        onTap: () => context.push('/invoices/new',
                            extra: InvoiceEditorArgs(invoice)),
                      ),
                    if (!invoice.isEstimate && !invoice.isCancelled)
                      MenuTile(
                        icon: Icons.edit_outlined,
                        title: tr('Edit details'),
                        subtitle: tr('Due date, address, notes and look'),
                        onTap: () => context.push('/invoices/new',
                            extra:
                                InvoiceEditorArgs(invoice, detailsOnly: true)),
                      ),
                    MenuTile(
                      icon: Icons.visibility_outlined,
                      title: tr('Preview PDF'),
                      onTap: () => context
                          .push('/invoices/preview', extra: (invoice, paid)),
                    ),
                    if (invoice.isEstimate && !invoice.isConverted)
                      MenuTile(
                        icon: invoice.isDeclined
                            ? Icons.replay_rounded
                            : Icons.do_not_disturb_alt_outlined,
                        title: invoice.isDeclined
                            ? tr('Reopen estimate')
                            : tr('Mark as declined'),
                        onTap: _busy
                            ? null
                            : () => _run(() async {
                                  await cubit.setDeclined(
                                      invoice, !invoice.isDeclined);
                                }),
                      ),
                    if (invoice.isEstimate)
                      MenuTile(
                        icon: Icons.delete_outline_rounded,
                        iconColor: colors.danger,
                        iconBackground: colors.dangerSoft,
                        title: tr('Delete estimate'),
                        onTap: _busy ? null : _delete,
                      ),
                    if (!invoice.isEstimate &&
                        !invoice.isCancelled &&
                        canRefund)
                      MenuTile(
                        key: const ValueKey('cancel-invoice'),
                        icon: Icons.block_rounded,
                        iconColor: colors.danger,
                        iconBackground: colors.dangerSoft,
                        title: tr('Cancel invoice'),
                        subtitle: tr('Items back in stock, sale reversed'),
                        onTap: _busy ? null : _cancel,
                      ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.panel,
          border: Border(top: BorderSide(color: colors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: tr('Print'),
                    icon: Icons.print_outlined,
                    style: AppButtonStyle.secondary,
                    height: 56,
                    onPressed: _busy ? null : _print,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    label: tr('Share'),
                    icon: Icons.ios_share_rounded,
                    height: 56,
                    onPressed: _busy ? null : _share,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
