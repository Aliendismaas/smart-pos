import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/services/receipt_pdf_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/detail_parts.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';
import '../../../billing/presentation/bloc/billing_bloc.dart';
import '../../../invoices/presentation/invoices_cubit.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/domain/receipt_extras.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../staff/staff.dart';
import '../../domain/entities/sale_item.dart';
import '../../domain/entities/sale_transaction.dart';
import '../../domain/sale_returns.dart';
import '../bloc/sales_bloc.dart';
import '../widgets/payment_style.dart';
import '../widgets/send_bill_sheet.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

part 'receipt_desktop.dart';

/// One past sale: what was bought, how it was paid, and buttons to reprint
/// or share the receipt. For a refund: what came back and how the money
/// was given back. A sale lists its returns and can take items back.
class ReceiptPage extends StatelessWidget implements DesktopLayout {
  final String saleId;

  /// The sale when the caller has it; otherwise it's looked up by
  /// [saleId] (e.g. after the app was restored).
  final SaleTransaction? sale;

  /// Opens with the WhatsApp sheet showing.
  final bool sendBill;

  const ReceiptPage(
      {super.key, required this.saleId, this.sale, this.sendBill = false});

  @override
  Widget build(BuildContext context) {
    final known = sale;
    if (known != null) return _ReceiptView(sale: known, sendBill: sendBill);
    return BlocBuilder<SalesBloc, SalesState>(
      builder: (context, state) {
        final found = state.allSales.where((s) => s.id == saleId).firstOrNull;
        if (found != null) {
          return _ReceiptView(sale: found, sendBill: sendBill);
        }
        return Scaffold(
          backgroundColor: PosColors.of(context).panel,
          body: SafeArea(
            child: Column(
              children: [
                const _Header(),
                Expanded(
                  child: state.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : Center(
                          child: EmptyState(
                            icon: Icons.receipt_long_rounded,
                            title: tr('Receipt not found'),
                            message: tr('This sale is no longer on this phone.'),
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  final String? title;

  const _Header({this.title});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: () => context.goBack('/sales'),
            icon: Icon(AppIcons.back,
                size: 26, color: colors.textPrimary),
          ),
          Expanded(
            child: Text(
              title ?? tr('Receipt'),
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

class _ReceiptView extends StatefulWidget {
  final SaleTransaction sale;
  final bool sendBill;

  const _ReceiptView({required this.sale, required this.sendBill});

  @override
  State<_ReceiptView> createState() => _ReceiptViewState();
}

class _ReceiptViewState extends State<_ReceiptView> {
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    if (widget.sendBill) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _send();
      });
    }
  }

  void _send() =>
      showSendBillSheet(context, widget.sale, _shop ?? const Shop());

  Shop? get _shop {
    final state = context.read<ShopBloc>().state;
    return state is ShopLoaded ? state.shop : null;
  }

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _reprint() {
    final shop = _shop;
    if (shop == null) {
      _snack(tr('Add your shop details first'), error: true);
      return;
    }
    context.read<BillingBloc>().add(ReprintReceiptEvent(
          shop: shop,
          sale: widget.sale,
        ));
  }

  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      await ReceiptPdfService().share(widget.sale, _shop ?? const Shop());
    } catch (_) {
      if (mounted) _snack(tr('Could not create the receipt PDF'), error: true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final sale = widget.sale;
    // Every sale on the phone, to find this sale's returns.
    final all = context.watch<SalesBloc?>()?.state.allSales ??
        const <SaleTransaction>[];
    final returns = sale.isReturn
        ? const <SaleTransaction>[]
        : SaleReturns.of(sale, all);
    final returned = sale.isReturn
        ? List.filled(sale.items.length, 0.0)
        : SaleReturns.returnedPerLine(sale, returns);
    final status = SaleReturns.status(sale, all);
    final canReturn = !sale.isReturn &&
        status != ReturnStatus.fully &&
        StaffSession.instance.can(Permission.giveRefunds);

    return BlocListener<BillingBloc, BillingState>(
      // Only react to a print that just finished or a new error.
      listenWhen: (previous, current) =>
          (current.printSuccess && !previous.printSuccess) ||
          (current.error != null && current.error != previous.error),
      listener: (context, state) {
        if (state.printSuccess) _snack(tr('Receipt sent to the printer'));
        if (state.error != null) _snack(state.error!, error: true);
      },
      child: DesktopScope.of(context)
          ? _DesktopReceipt(
              view: this,
              sale: sale,
              status: status,
              returns: returns,
              returned: returned,
              canReturn: canReturn,
            )
          : Scaffold(
        backgroundColor: colors.panel,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _Header(title: sale.isReturn ? tr('Refund') : tr('Receipt')),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                  children: [
                    _SummaryCard(sale: sale, status: status),
                    const SizedBox(height: AppSpacing.md),
                    _ItemsCard(sale: sale, returned: returned),
                    if (returns.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      _ReturnsCard(returns: returns),
                    ],
                    if (canReturn) ...[
                      const SizedBox(height: AppSpacing.md),
                      AppButton(
                        key: const ValueKey('return-items'),
                        label: tr('Return items'),
                        icon: Icons.assignment_return_outlined,
                        style: AppButtonStyle.secondary,
                        onPressed: () => context
                            .push('/sales/return/${sale.id}', extra: sale),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _ActionBar(
          sharing: _sharing,
          onSend: _send,
          onShare: _share,
          onReprint: _reprint,
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final SaleTransaction sale;
  final ReturnStatus status;

  const _SummaryCard({required this.sale, required this.status});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final refund = sale.isReturn;
    final paid = PaymentStyle.of(context, sale.paymentMethod);
    final invoice = context.watch<InvoicesCubit?>()?.state.forSale(sale.id);
    final style = refund
        ? PaymentStyle(paid.label, Icons.assignment_return_outlined,
            colors.danger, colors.dangerSoft)
        : paid;
    final units = sale.items.fold<int>(0, (n, i) => n + i.count.abs());
    final (String tag, IconData tagIcon) = refund
        ? sale.isPayLater
            ? (tr('Taken off debt'), Icons.schedule_rounded)
            : (tr('Refunded · {label}', {'label': paid.label}), Icons.undo_rounded)
        : sale.isPayLater
            ? (tr('On credit'), Icons.schedule_rounded)
            : (tr('Paid · {label}', {'label': style.label}), Icons.check_circle_rounded);

    Widget detail(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          // The label keeps its width (up to half the row); the value
          // takes the rest.
          child: LayoutBuilder(
            builder: (context, box) => Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 14, color: colors.textSecondary)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          ),
        );

    return SectionCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          IconChip(
            icon: style.icon,
            color: style.color,
            background: style.background,
            size: 56,
            iconSize: 28,
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedAmount(
              value: sale.totalAmount.abs(),
              format: formatTzs,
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
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusTag(
                label: tag,
                color: style.color,
                background: style.background,
                icon: tagIcon,
              ),
              if (status != ReturnStatus.none)
                StatusTag(
                  label: status == ReturnStatus.fully
                      ? tr('Fully returned')
                      : tr('Partly returned'),
                  color: colors.danger,
                  background: colors.dangerSoft,
                  icon: Icons.assignment_return_outlined,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: 8),
          detail(refund ? tr('Refund no.') : tr('Receipt no.'),
              '#${sale.receiptNumber}'),
          if (refund)
            InkWell(
              onTap: () => context.push('/sales/receipt/${sale.returnOfId}'),
              child: detail(tr('Return of'), '#${sale.returnOfReceipt}  ›'),
            ),
          if (refund && (sale.returnNote ?? '').isNotEmpty)
            detail(tr('Reason'), sale.returnNote!),
          if (invoice != null)
            InkWell(
              onTap: () => context.push('/invoices/${invoice.id}'),
              child: detail(tr('Invoice'), '${invoice.number}  ›'),
            ),
          if ((sale.customerName ?? '').isNotEmpty)
            detail(tr('Customer'), sale.customerName!),
          if ((sale.servedByName ?? '').isNotEmpty)
            detail(refund ? tr('Refunded by') : tr('Served by'), sale.servedByName!),
          detail(tr('Date'), DateFormat('EEE, d MMM y').format(sale.dateTime)),
          detail(tr('Time'), DateFormat('HH:mm').format(sale.dateTime)),
          detail(tr('Items'), '$units'),
        ],
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  final SaleTransaction sale;

  /// Units returned from each line, by index (sales only).
  final List<double> returned;

  const _ItemsCard({required this.sale, required this.returned});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);

    Widget total(String label, String value,
            {Color? color, bool strong = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: strong ? 16 : 14,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                  color: color ??
                      (strong ? colors.textPrimary : colors.textSecondary),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: strong ? 18 : 14,
                      fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                      color: color ?? colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sale.isReturn ? tr('Items returned') : tr('Items'),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < sale.items.length; i++)
            _ItemLine(
              item: sale.items[i],
              returned: i < returned.length ? returned[i] : 0,
            ),
          const SizedBox(height: 8),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: 8),
          if (sale.discountAmount.abs() > 0 || sale.charges.isNotEmpty)
            total(tr('Subtotal'), formatTzs(sale.subtotal.abs())),
          if (sale.plainDiscount.abs() > 0)
            total(tr('Discount'), '- ${formatTzs(sale.plainDiscount.abs())}',
                color: colors.warning),
          if ((sale.points?.value ?? 0) != 0)
            total(tr('Points used ({n})', {'n': sale.points!.used.abs()}),
                '- ${formatTzs(sale.points!.value.abs())}',
                color: colors.warning),
          for (final c in sale.charges)
            total(c.name, formatTzs(c.amount.abs())),
          total(sale.isReturn ? tr('Refund') : tr('Total'),
              formatTzs(sale.totalAmount.abs()),
              strong: true),
          if ((sale.points?.earned ?? 0) != 0)
            total(
                sale.isReturn ? tr('Points taken back') : tr('Points earned'),
                '${sale.points!.earned.abs()}',
                color: colors.accent),
          if (sale.isReturn && sale.points != null && sale.points!.used != 0)
            total(tr('Points given back'), '${sale.points!.used.abs()}',
                color: colors.accent),
          BlocBuilder<ShopBloc, ShopState>(
            builder: (context, state) {
              final shop = state is ShopLoaded ? state.shop : null;
              final vat = shop?.vatIn(sale.totalAmount.abs()) ?? 0;
              return vat > 0
                  ? total(ReceiptExtras.vatLabel, formatTzs(vat))
                  : const SizedBox.shrink();
            },
          ),
        ],
      ),
    );
  }
}

class _ItemLine extends StatelessWidget {
  final SaleItem item;

  /// Quantity of this line returned since (sales only).
  final double returned;

  const _ItemLine({required this.item, this.returned = 0});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 36),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(AppRadius.chip - 4),
            ),
            child: Text(
              '${formatQty(item.quantity.abs())}×',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.accent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  pricePerUnitText(formatTzs(item.price), item.unit),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
                if (returned > 0)
                  Text(
                    tr('{returned} returned', {'returned': formatQty(returned)}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.danger,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                formatTzs(item.total.abs()),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The refunds made on a sale, each opening its own receipt.
class _ReturnsCard extends StatelessWidget {
  final List<SaleTransaction> returns;

  const _ReturnsCard({required this.returns});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final total = returns.fold<double>(0, (sum, r) => sum - r.totalAmount);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Returns'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Text(
                '−${formatTzs(total)}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final r in returns)
            InkWell(
              onTap: () => context.push('/sales/receipt/${r.id}', extra: r),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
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
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            [
                              DateFormat('d MMM, HH:mm').format(r.dateTime),
                              if ((r.returnNote ?? '').isNotEmpty)
                                r.returnNote!,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13, color: colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatTzs(r.totalAmount.abs()),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionBar extends StatelessWidget {
  final bool sharing;
  final VoidCallback onSend;
  final VoidCallback onShare;
  final VoidCallback onReprint;

  const _ActionBar({
    required this.sharing,
    required this.onSend,
    required this.onShare,
    required this.onReprint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppButton(
                key: const ValueKey('send-whatsapp'),
                label: tr('Send on WhatsApp'),
                icon: Icons.chat_rounded,
                style: AppButtonStyle.tonal,
                height: 50,
                onPressed: onSend,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: sharing ? tr('Preparing…') : tr('Share'),
                      icon: Icons.ios_share_rounded,
                      style: AppButtonStyle.secondary,
                      height: 56,
                      onPressed: sharing ? null : onShare,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: BlocBuilder<BillingBloc, BillingState>(
                      buildWhen: (a, b) => a.isPrinting != b.isPrinting,
                      builder: (context, state) => AppButton(
                        label:
                            state.isPrinting ? tr('Printing…') : tr('Reprint'),
                        icon: Icons.print_outlined,
                        height: 56,
                        onPressed: state.isPrinting ? null : onReprint,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
