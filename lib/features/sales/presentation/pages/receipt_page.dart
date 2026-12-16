import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/services/receipt_pdf_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../billing/presentation/bloc/billing_bloc.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/domain/receipt_extras.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../domain/entities/sale_item.dart';
import '../../domain/entities/sale_transaction.dart';
import '../bloc/sales_bloc.dart';
import '../widgets/payment_style.dart';

/// One past sale: what was bought, how it was paid, and buttons to reprint
/// or share the receipt.
class ReceiptPage extends StatelessWidget {
  final String saleId;

  /// The sale when the caller has it; otherwise it's looked up by
  /// [saleId] (e.g. after the app was restored).
  final SaleTransaction? sale;

  const ReceiptPage({super.key, required this.saleId, this.sale});

  @override
  Widget build(BuildContext context) {
    final known = sale;
    if (known != null) return _ReceiptView(sale: known);
    return BlocBuilder<SalesBloc, SalesState>(
      builder: (context, state) {
        final found = state.allSales.where((s) => s.id == saleId).firstOrNull;
        if (found != null) return _ReceiptView(sale: found);
        return Scaffold(
          backgroundColor: PosColors.of(context).panel,
          body: SafeArea(
            child: Column(
              children: [
                const _Header(),
                Expanded(
                  child: state.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : const Center(
                          child: EmptyState(
                            icon: Icons.receipt_long_rounded,
                            title: 'Receipt not found',
                            message: 'This sale is no longer on this phone.',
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
  const _Header();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => context.pop(),
            icon: Icon(Icons.arrow_back_ios_new_rounded,
                size: 22, color: colors.textPrimary),
          ),
          Expanded(
            child: Text(
              'Receipt',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 26,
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

  const _ReceiptView({required this.sale});

  @override
  State<_ReceiptView> createState() => _ReceiptViewState();
}

class _ReceiptViewState extends State<_ReceiptView> {
  bool _sharing = false;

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
      _snack('Add your shop details first', error: true);
      return;
    }
    context.read<BillingBloc>().add(ReprintReceiptEvent(
          shopName: shop.name,
          address1: shop.addressLine1,
          address2: shop.addressLine2,
          phone: shop.phoneNumber,
          footer: ReceiptExtras.printFooter(shop, widget.sale.totalAmount),
          sale: widget.sale,
        ));
  }

  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      await ReceiptPdfService().share(widget.sale, _shop ?? const Shop());
    } catch (_) {
      if (mounted) _snack('Could not create the receipt PDF', error: true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final sale = widget.sale;

    return BlocListener<BillingBloc, BillingState>(
      // Only react to a print that just finished or a new error.
      listenWhen: (previous, current) =>
          (current.printSuccess && !previous.printSuccess) ||
          (current.error != null && current.error != previous.error),
      listener: (context, state) {
        if (state.printSuccess) _snack('Receipt sent to the printer');
        if (state.error != null) _snack(state.error!, error: true);
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const _Header(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                  children: [
                    _SummaryCard(sale: sale),
                    const SizedBox(height: AppSpacing.md),
                    _ItemsCard(sale: sale),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _ActionBar(
          sharing: _sharing,
          onShare: _share,
          onReprint: _reprint,
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final SaleTransaction sale;

  const _SummaryCard({required this.sale});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = PaymentStyle.of(context, sale.paymentMethod);
    final units = sale.items.fold<int>(0, (n, i) => n + i.quantity);

    Widget detail(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Text(label,
                  style: TextStyle(fontSize: 14, color: colors.textSecondary)),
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
              value: sale.totalAmount,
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
          StatusTag(
            label: sale.isPayLater ? 'On credit' : 'Paid · ${style.label}',
            color: style.color,
            background: style.background,
            icon: sale.isPayLater
                ? Icons.schedule_rounded
                : Icons.check_circle_rounded,
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: 8),
          detail('Receipt no.', '#${sale.receiptNumber}'),
          if ((sale.customerName ?? '').isNotEmpty)
            detail('Customer', sale.customerName!),
          if ((sale.servedByName ?? '').isNotEmpty)
            detail('Served by', sale.servedByName!),
          detail('Date', DateFormat('EEE, d MMM y').format(sale.dateTime)),
          detail('Time', DateFormat('HH:mm').format(sale.dateTime)),
          detail('Items', '$units'),
        ],
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  final SaleTransaction sale;

  const _ItemsCard({required this.sale});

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
            'Items',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          for (final item in sale.items) _ItemLine(item: item),
          const SizedBox(height: 8),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: 8),
          if (sale.discountAmount > 0) ...[
            total('Subtotal', formatTzs(sale.subtotal)),
            total('Discount', '- ${formatTzs(sale.discountAmount)}',
                color: colors.warning),
          ],
          total('Total', formatTzs(sale.totalAmount), strong: true),
          BlocBuilder<ShopBloc, ShopState>(
            builder: (context, state) {
              final shop = state is ShopLoaded ? state.shop : null;
              final vat = shop?.vatIn(sale.totalAmount) ?? 0;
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

  const _ItemLine({required this.item});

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
              '${item.quantity}×',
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
                  '${formatTzs(item.price)} each',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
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
                formatTzs(item.total),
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

class _ActionBar extends StatelessWidget {
  final bool sharing;
  final VoidCallback onShare;
  final VoidCallback onReprint;

  const _ActionBar({
    required this.sharing,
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
          child: Row(
            children: [
              Expanded(
                child: AppButton(
                  label: sharing ? 'Preparing…' : 'Share',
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
                    label: state.isPrinting ? 'Printing…' : 'Reprint',
                    icon: Icons.print_outlined,
                    height: 56,
                    onPressed: state.isPrinting ? null : onReprint,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
