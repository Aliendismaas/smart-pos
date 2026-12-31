import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../loyalty/loyalty.dart';
import '../../../loyalty/points_ui.dart';
import '../../../customers/domain/customer.dart';
import '../../../customers/presentation/widgets/customer_sheets.dart';
import '../../../inventory/presentation/widgets/expiry_widgets.dart';
import '../../../invoices/domain/invoice.dart';
import '../../../invoices/presentation/invoice_editor_page.dart';
import '../../../invoices/presentation/invoices_cubit.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../product/presentation/widgets/product_thumb.dart';
import '../../../sales/domain/entities/sale_transaction.dart';
import '../../../sales/presentation/bloc/sales_bloc.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../domain/entities/cart_item.dart';
import '../bloc/billing_bloc.dart';
import '../widgets/cart_sheets.dart';
import '../widgets/product_search_sheet.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../help/tips.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/sell/desktop_sell_page.dart';
import '../../../sales/presentation/sales_of.dart';

/// A way to pay. [value] is what gets stored on the sale, so existing
/// reports keep grouping it the same way.
class PayMethod {
  final String value;
  final String _label;
  final IconData icon;

  const PayMethod(this.value, this._label, this.icon);

  String get label => tr(_label);
}

const _payMethods = [
  PayMethod('Cash', 'Cash', AppIcons.cash),
  PayMethod('Mobile Money', 'Mobile money', AppIcons.phone),
  PayMethod('Card', 'Card', AppIcons.card),
  PayMethod('Bank transfer', 'Bank', AppIcons.bank),
  PayMethod(SaleTransaction.payLater, 'Pay later', AppIcons.clock),
];

/// The ways to pay [shop] takes. With a single mobile money network the
/// tile is named after it (the sale still records 'Mobile Money').
List<PayMethod> payMethodsFor(Shop? shop) {
  final networks = shop?.lipaNumbers.keys.toList() ?? const <String>[];
  return [
    for (final m in _payMethods)
      if (shop == null || shop.accepts(m.value))
        m.value == 'Mobile Money' && networks.length == 1
            ? PayMethod(m.value, networks.single, m.icon)
            : m,
  ];
}

/// The cart: change quantities, add a discount, pick how the customer pays,
/// then collect. Route: /checkout.
class CheckoutPage extends StatefulWidget
    implements DesktopLayout {
  const CheckoutPage({super.key});

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  String _paymentMethod = 'Cash';
  final TextEditingController _cashController = TextEditingController();
  double? _cashReceived;
  final DateTime _openedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    // A message from an earlier screen shouldn't sit over the pay buttons.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
  }

  @override
  void dispose() {
    _cashController.dispose();
    super.dispose();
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

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/scan');
    }
  }

  void _onBillingChanged(BuildContext context, BillingState state) {
    final error = state.error;
    if (error != null) {
      _snack(error, error: true);
    } else if (state.saleCompleted) {
      final customer = state.customer;
      showSuccessBurst(
        context,
        title: _paymentMethod == SaleTransaction.payLater && customer != null
            ? tr('Added to {name}\'s balance', {'name': customer.name})
            : tr('Sale recorded'),
        subtitle:
            state.totalAmount > 0 ? formatTzs(state.totalAmount) : null,
      );
      _offerBill(state.lastSale);
      context.read<BillingBloc>().add(ClearCartEvent());
      context.read<ProductBloc>().add(LoadProducts());
      context.read<SalesBloc>().add(LoadDashboardEvent());
      _leave();
    } else if (state.cartItems.isEmpty) {
      // Last item removed, cart cleared or held.
      _leave();
    } else if (state.printSuccess) {
      _snack(tr('Printed successfully'));
    }
  }

  /// A short message on the next screen to send the customer their bill.
  void _offerBill(SaleTransaction? sale) {
    if (sale == null) return;
    // This page closes right after, so don't use its context later.
    final router = GoRouter.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
            tr('Sale #{number} recorded', {'number': sale.receiptNumber})),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        // A bar with a button would otherwise stay until it is tapped.
        persist: false,
        action: SnackBarAction(
          label: tr('Send bill'),
          onPressed: () =>
              router.push('/sales/receipt/${sale.id}?send=1', extra: sale),
        ),
      ));
  }

  void _print(Shop? shop) {
    if (shop == null) {
      _snack(tr('Shop details not loaded'), error: true);
      return;
    }
    context.read<BillingBloc>().add(PrintReceiptEvent(
          shop: shop,
          paymentMethod: _paymentMethod,
        ));
  }

  Future<void> _clear(int lines) async {
    final bloc = context.read<BillingBloc>();
    if (await confirmClearCart(context, lines: lines)) {
      bloc.add(ClearCartEvent());
    }
  }

  void _hold() {
    _snack(tr('Sale held. Resume it from the scan screen.'));
    context.read<BillingBloc>().add(HoldCartEvent());
  }

  Future<void> _addItems() async {
    final result = await showProductSearchSheet(context);
    if (result == ProductSearchResult.addNewProduct && mounted) {
      await context.push('/products/add');
    }
  }

  Future<void> _editDiscount(BillingState billing) async {
    final bloc = context.read<BillingBloc>();
    final percent = await showDiscountSheet(
      context,
      current: billing.discountPercent,
      subtotal: billing.subtotalAmount,
    );
    if (percent != null) bloc.add(ApplyDiscountEvent(percent));
  }

  /// Adds a charge, or changes the one at [index].
  Future<void> _editCharge(BillingState billing, [int? index]) async {
    final bloc = context.read<BillingBloc>();
    final choice = await showChargeSheet(context,
        current: index == null ? null : billing.charges[index]);
    if (choice == null) return;
    final charge = choice.charge;
    final charges = [...billing.charges];
    if (index == null) {
      if (charge != null) charges.add(charge);
    } else if (charge == null) {
      charges.removeAt(index);
    } else {
      charges[index] = charge;
    }
    bloc.add(SetChargesEvent(charges));
  }

  Future<void> _editQuantity(CartItem item) async {
    final bloc = context.read<BillingBloc>();
    final choice = await showQuantitySheet(
      context,
      productName: item.product.name,
      current: item.quantity,
      unit: item.unitName,
      decimal: item.allowsDecimals,
      unitPrice: item.unitPrice,
    );
    if (choice != null) {
      bloc.add(UpdateQuantityEvent(item.key, choice.quantity,
          amount: choice.amount));
    }
  }

  Future<Customer?> _pickCustomer(Customer? current) async {
    final bloc = context.read<BillingBloc>();
    final picked = await showCustomerPicker(context, selected: current);
    if (picked != null) bloc.add(SetCustomerEvent(picked));
    return picked;
  }

  /// Pay later needs a customer: ask for one first, then record the sale.
  Future<void> _collect(BillingState billing) async {
    final bloc = context.read<BillingBloc>();
    if (_paymentMethod == SaleTransaction.payLater &&
        billing.customer == null) {
      if (await _pickCustomer(null) == null) return;
    }
    if (!mounted) return;
    final customer = bloc.state.customer;
    bloc.add(CompleteSaleEvent(
      paymentMethod: _paymentMethod,
      pointsBalance: customer == null
          ? 0
          : LoyaltyStore.balanceOf(
              customer.id, context.readSales().ofCustomer(customer.id)),
    ));
  }

  Future<void> _usePoints(
      BillingState billing, LoyaltyRules rules, int balance) async {
    final bloc = context.read<BillingBloc>();
    final points = await showUsePointsSheet(
      context,
      customer: billing.customer!,
      rules: rules,
      balance: balance,
      payable: billing.itemsPayable,
      current: billing.pointsUsed,
    );
    if (points != null) bloc.add(UsePointsEvent(points));
  }

  void _setQuantity(CartItem item, double quantity) {
    context.read<BillingBloc>().add(UpdateQuantityEvent(item.key, quantity));
  }

  @override
  Widget build(BuildContext context) {
    // On a computer the bill is part of the selling screen.
    if (DesktopScope.of(context)) return const DesktopSellPage();
    final colors = PosColors.of(context);

    return BlocConsumer<BillingBloc, BillingState>(
      // React only when something has *just* happened; the flags stay
      // true afterwards and must not re-trigger on later changes.
      listenWhen: (p, c) =>
          (c.error != null && p.error == null) ||
          (c.saleCompleted && !p.saleCompleted) ||
          (c.printSuccess && !p.printSuccess) ||
          (p.cartItems.isNotEmpty && c.cartItems.isEmpty && !p.saleCompleted),
      listener: _onBillingChanged,
      builder: (context, billing) {
        return BlocBuilder<ShopBloc, ShopState>(
          builder: (context, shopState) {
            final shop = shopState is ShopLoaded ? shopState.shop : null;
            final items = billing.cartItems;
            final isCash = _paymentMethod == 'Cash';
            final methods = payMethodsFor(shop);
            final invoices = context.read<InvoicesCubit?>() != null;
            final busy = billing.isSaving;

            return Scaffold(
              backgroundColor: colors.panel,
              // In the bottom slot so snack bars float above it rather
              // than over the Collect button.
              bottomNavigationBar: items.isEmpty
                  ? null
                  : _PayBar(
                      method: methods
                              .where((m) => m.value == _paymentMethod)
                              .map((m) => m.label)
                              .firstOrNull ??
                          tr(_paymentMethod),
                      total: billing.totalAmount,
                      saving: billing.isSaving,
                      // Locked while saving so a double tap can't record
                      // the sale twice.
                      onCollect:
                          billing.isSaving ? null : () => _collect(billing),
                    ),
              body: Column(
                children: [
                  SafeArea(
                    bottom: false,
                    child: _CartHeader(
                      lines: items.length,
                      printing: billing.isPrinting,
                      onBack: _leave,
                      onPrint: items.isEmpty ? null : () => _print(shop),
                      onInvoiceQr: items.isEmpty
                          ? null
                          : () => showInvoiceQrSheet(
                                context,
                                data: _invoiceQrData(
                                    shop?.name ?? 'Trezora', billing),
                              ),
                    ),
                  ),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: EmptyState(
                              icon: AppIcons.cart,
                              title: tr('Your cart is empty'),
                              message: tr('Scan or search for products to sell.'),
                              action: AppButton(
                                label: tr('Start scanning'),
                                icon: AppIcons.scan,
                                expand: false,
                                onPressed: _leave,
                              ),
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            children: [
                              const TipCard(Tip.cart),
                              _AddItemsField(onTap: _addItems),
                              const SizedBox(height: 12),
                              if (items.any((i) => i.product.hasWholesale)) ...[
                                _PriceModeBar(
                                  wholesale: billing.wholesale,
                                  onChanged: (w) => context
                                      .read<BillingBloc>()
                                      .add(SetWholesaleEvent(w)),
                                ),
                                const SizedBox(height: 12),
                              ],
                              for (final item in items) ...[
                                _CartLine(
                                  key: ValueKey('cart-line-${item.key}'),
                                  item: item,
                                  onPack: (asPack) => context
                                      .read<BillingBloc>()
                                      .add(SetLinePackEvent(item.key, asPack)),
                                  onMinus: () =>
                                      _setQuantity(item, item.quantity - 1),
                                  onPlus: () =>
                                      _setQuantity(item, item.quantity + 1),
                                  onRemove: () => _setQuantity(item, 0),
                                  onEditQuantity: () => _editQuantity(item),
                                ),
                                const SizedBox(height: 9),
                              ],
                              const SizedBox(height: 3),
                              _CustomerTile(
                                customer: billing.customer,
                                onPick: () => _pickCustomer(billing.customer),
                                onRemove: () => context
                                    .read<BillingBloc>()
                                    .add(const SetCustomerEvent(null)),
                              ),
                              if (billing.customer != null)
                                PointsTile(
                                  billing: billing,
                                  method: _paymentMethod,
                                  onUse: (rules, balance) =>
                                      _usePoints(billing, rules, balance),
                                ),
                              const SizedBox(height: 12),
                              _SummaryCard(
                                billing: billing,
                                onDiscount: () => _editDiscount(billing),
                                onCharge: ([i]) => _editCharge(billing, i),
                              ),
                              const SizedBox(height: 10),
                              _TotalCard(
                                total: billing.totalAmount,
                                lines: items.length,
                              ),
                              const SizedBox(height: 20),
                              SquareTiles(
                                choice: true,
                                tiles: [
                                  for (final m in methods)
                                    SquareTile(
                                      key: ValueKey('pay-${m.value}'),
                                      icon: m.icon,
                                      label: m.label,
                                      selected: m.value == _paymentMethod,
                                      onTap: () => setState(
                                          () => _paymentMethod = m.value),
                                    ),
                                ],
                              ),
                              if (_paymentMethod ==
                                  SaleTransaction.payLater) ...[
                                const SizedBox(height: 12),
                                CreditNote(
                                  customer: billing.customer,
                                  total: billing.totalAmount,
                                ),
                              ],
                              if (isCash) ...[
                                const SizedBox(height: 12),
                                _CashCard(
                                  total: billing.totalAmount,
                                  controller: _cashController,
                                  cashReceived: _cashReceived,
                                  onChanged: (v) =>
                                      setState(() => _cashReceived = v),
                                ),
                              ],
                              const SizedBox(height: 10),
                              SquareTiles(
                                tiles: [
                                  SquareTile(
                                    key: const ValueKey('hold-sale'),
                                    icon: AppIcons.pause,
                                    label: tr('Hold'),
                                    onTap: busy ? null : _hold,
                                  ),
                                  if (invoices) ...[
                                    SquareTile(
                                      key: const ValueKey('make-invoice'),
                                      icon: AppIcons.invoice,
                                      label: tr('Invoice'),
                                      onTap: () => _toInvoice(
                                          billing, InvoiceKind.invoice),
                                    ),
                                    SquareTile(
                                      key: const ValueKey('make-estimate'),
                                      icon: AppIcons.estimate,
                                      label: tr('Estimate'),
                                      onTap: () => _toInvoice(
                                          billing, InvoiceKind.estimate),
                                    ),
                                  ],
                                  SquareTile(
                                    key: const ValueKey('clear-cart'),
                                    icon: AppIcons.delete,
                                    label: tr('Clear cart'),
                                    danger: true,
                                    onTap: busy
                                        ? null
                                        : () => _clear(items.length),
                                  ),
                                ],
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Opens the invoice editor with the cart's items, discount and customer.
  void _toInvoice(BillingState billing, InvoiceKind kind) {
    final draft = context.read<InvoicesCubit>().newDraft(
          kind,
          lines: [
            for (final item in billing.cartItems)
              InvoiceLine(
                productId: item.product.id,
                name: item.product.name,
                unit: item.unitName,
                price: item.unitPrice,
                quantity: item.quantity,
                costPrice: item.unitCost,
                perUnit: item.perUnit,
              ),
            // On an invoice a charge is a line of its own.
            for (final c in billing.charges)
              InvoiceLine(name: c.name, price: c.amount, quantity: 1),
          ],
          discount: billing.discountAmount,
          customer: billing.customer,
        );
    context.push('/invoices/new',
        extra: InvoiceEditorArgs(draft, fromCart: true));
  }

  String _invoiceQrData(String shopName, BillingState billing) {
    final buffer = StringBuffer()
      ..writeln(tr('=== INVOICE ==='))
      ..writeln(tr('Shop: {shopName}', {'shopName': shopName}))
      ..writeln(tr('Date: {date}', {'date': DateFormat('dd/MM/yyyy HH:mm').format(_openedAt)}))
      ..writeln('------------------------');
    for (final item in billing.cartItems) {
      buffer.writeln('${qtyWithUnit(item.quantity, item.unitName)} x '
          '${item.product.name}  '
          '@${formatTzs(item.unitPrice)} = ${formatTzs(item.total)}');
    }
    buffer.writeln('------------------------');
    if (billing.discountAmount > 0 || billing.charges.isNotEmpty) {
      buffer.writeln(tr('Subtotal: {amount}', {'amount': formatTzs(billing.subtotalAmount)}));
    }
    if (billing.discountAmount > 0) {
      buffer.writeln(tr('Discount: -{amount}', {'amount': formatTzs(billing.discountAmount)}));
    }
    for (final c in billing.charges) {
      buffer.writeln('${c.name}: ${formatTzs(c.amount)}');
    }
    buffer.write(tr('TOTAL: {amount}', {'amount': formatTzs(billing.totalAmount)}));
    return buffer.toString();
  }
}

// ── Header ─────────────────────────────────────────────────────────────────

class _CartHeader extends StatelessWidget {
  final int lines;
  final bool printing;
  final VoidCallback onBack;
  final VoidCallback? onPrint;
  final VoidCallback? onInvoiceQr;

  const _CartHeader({
    required this.lines,
    required this.printing,
    required this.onBack,
    required this.onPrint,
    required this.onInvoiceQr,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: onBack,
            icon: Icon(AppIcons.back, size: 26, color: colors.textPrimary),
          ),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    tr('Cart'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppSize.pageTitle,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (lines > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    constraints: const BoxConstraints(minWidth: 28),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    decoration: BoxDecoration(
                      color: colors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      '$lines',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.accent,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (onInvoiceQr != null) ...[
            HeaderAction(
              icon: AppIcons.qr,
              tooltip: tr('Invoice QR'),
              tonal: true,
              onPressed: onInvoiceQr,
            ),
            const SizedBox(width: 8),
          ],
          if (printing)
            SizedBox.square(
              dimension: AppSize.headerAction,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: colors.accent),
              ),
            )
          else if (onPrint != null)
            HeaderAction(
              icon: AppIcons.printer,
              tooltip: tr('Print receipt'),
              tonal: true,
              onPressed: onPrint,
            ),
        ],
      ),
    );
  }
}

// ── Items ──────────────────────────────────────────────────────────────────

/// Looks like a search field; opens the product search sheet.
class _AddItemsField extends StatelessWidget {
  final VoidCallback onTap;

  const _AddItemsField({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: Row(
              children: [
                Icon(AppIcons.search, size: 21, color: colors.textMuted),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    tr('Add item by name or code'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: colors.textMuted),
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

/// Retail / Wholesale switch, shown when something in the cart has a
/// wholesale price.
class _PriceModeBar extends StatelessWidget {
  final bool wholesale;
  final ValueChanged<bool> onChanged;

  const _PriceModeBar({required this.wholesale, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return _Toggle(
      keyPrefix: 'price-mode',
      options: [tr('Retail price'), tr('Wholesale price')],
      selected: wholesale ? 1 : 0,
      onSelected: (i) => onChanged(i == 1),
    );
  }
}

/// A row of two or more pill choices, the selected one filled.
class _Toggle extends StatelessWidget {
  final String keyPrefix;
  final List<String> options;
  final int selected;
  final ValueChanged<int> onSelected;
  final bool dense;

  const _Toggle({
    required this.keyPrefix,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final toggle = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.stepperBg,
        borderRadius: BorderRadius.circular(AppRadius.chip + 3),
      ),
      child: Row(
        mainAxisSize: dense ? MainAxisSize.min : MainAxisSize.max,
        children: [
          for (var i = 0; i < options.length; i++)
            _segment(
              dense,
              Semantics(
                selected: i == selected,
                button: true,
                child: Material(
                  key: ValueKey('$keyPrefix-$i'),
                  color: i == selected ? colors.card : Colors.transparent,
                  elevation: i == selected ? 1 : 0,
                  shadowColor: Colors.black26,
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                    onTap: i == selected ? null : () => onSelected(i),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: dense ? 10 : 12, vertical: dense ? 6 : 9),
                      child: Text(
                        options[i],
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: dense ? null : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: dense ? 13 : 14,
                          fontWeight:
                              i == selected ? FontWeight.w700 : FontWeight.w500,
                          color: i == selected
                              ? colors.textPrimary
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    // Dense toggles take their labels' width, shrinking only when they
    // can't fit; full ones share the row equally.
    return dense
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: toggle,
          )
        : toggle;
  }

  static Widget _segment(bool dense, Widget child) =>
      dense ? child : Expanded(child: child);
}

class _CartLine extends StatelessWidget {
  final CartItem item;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onRemove;
  final VoidCallback onEditQuantity;
  final ValueChanged<bool> onPack;

  const _CartLine({
    super.key,
    required this.onPack,
    required this.item,
    required this.onMinus,
    required this.onPlus,
    required this.onRemove,
    required this.onEditQuantity,
  });

  static const double _avatar = 46;
  static const double _gap = 11;
  static const double _bin = 36;

  /// Name and amount fit beside the buttons without being cut short.
  bool _fitsOneRow(BuildContext context, double room, TextStyle name,
      TextStyle amount, String total) {
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    if (room < 80 * scaler.scale(1)) return false;
    final names = TextPainter(
      text: TextSpan(text: item.product.name, style: base.merge(name)),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 2,
    )..layout(maxWidth: room);
    final amounts = TextPainter(
      text: TextSpan(text: total, style: base.merge(amount)),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout();
    final fits = !names.didExceedMaxLines && amounts.width <= room * 1.15;
    names.dispose();
    amounts.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final product = item.product;
    final total = formatTzs(item.total);
    final nameStyle = TextStyle(
      fontSize: 15.5,
      fontWeight: FontWeight.w600,
      height: 1.25,
      color: colors.textPrimary,
    );
    final totalStyle = TextStyle(
      fontSize: 15.5,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );

    final perUnitName = item.unitName;
    final showEach = item.quantity != 1 ||
        perUnitName != Product.defaultUnit ||
        (item.wholesale && product.hasWholesale);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          product.name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: nameStyle,
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(total, style: totalStyle),
        ),
        if (showEach)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              [
                perUnitName == Product.defaultUnit
                    ? tr('{amount} each', {'amount': formatTzs(item.unitPrice)})
                    : '${formatTzs(item.unitPrice)} / ${unitLabel(perUnitName)}',
                if (item.wholesale && product.hasWholesale) tr('Wholesale'),
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
            ),
          ),
      ],
    );

    // Pieces or packs, for products sold both ways.
    final packToggle = product.hasPack
        ? _Toggle(
            keyPrefix: 'pack-${product.id}',
            dense: true,
            options: [
              unitLabel(product.unit),
              tr('{pack} of {n}', {
                'pack': unitLabel(product.packName),
                'n': formatQty(product.packSize),
              }),
            ],
            selected: item.asPack ? 1 : 0,
            onSelected: (i) => onPack(i == 1),
          )
        : null;

    final stepper = _LineStepper(
      quantity: item.quantity,
      onMinus: item.quantity > 1 ? onMinus : null,
      onPlus: onPlus,
      onEdit: onEditQuantity,
    );

    final bin = IconButton(
      tooltip: tr('Remove item'),
      onPressed: onRemove,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: _bin, height: 44),
      style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      icon: Icon(AppIcons.delete, size: 19, color: colors.textMuted),
    );

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth -
              _avatar -
              _gap -
              _LineStepper.width -
              _bin;
          // Long names, large amounts and packs get a second row for the
          // buttons, so nothing is cut short.
          final oneRow = packToggle == null &&
              _fitsOneRow(context, room, nameStyle, totalStyle, total);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ProductThumb(product: product, size: _avatar),
                  const SizedBox(width: _gap),
                  Expanded(child: info),
                  if (oneRow) stepper,
                  bin,
                ],
              ),
              if (!oneRow)
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 6),
                  child: Row(
                    children: [
                      Expanded(child: packToggle ?? const SizedBox.shrink()),
                      const SizedBox(width: 4),
                      stepper,
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ExpiryHint(productId: product.id),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LineStepper extends StatelessWidget {
  final double quantity;
  final VoidCallback? onMinus;
  final VoidCallback onPlus;
  final VoidCallback onEdit;

  const _LineStepper({
    required this.quantity,
    required this.onMinus,
    required this.onPlus,
    required this.onEdit,
  });

  static const double _button = 29;
  static const double _box = 40;
  static const double width = _RoundButton.reach * 2 + _box;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundButton(
          icon: AppIcons.minus,
          tooltip: tr('One less'),
          onTap: onMinus,
          size: _button,
          background: colors.card,
          foreground: colors.textPrimary,
          border: colors.border,
        ),
        Tooltip(
          message: tr('Change quantity'),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.chip),
            onTap: onEdit,
            child: SizedBox(
              width: _box,
              height: _RoundButton.height,
              child: Center(
                child: Container(
                  height: _button,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.border, width: 1.2),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatQty(quantity),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        _RoundButton(
          icon: AppIcons.add,
          tooltip: tr('One more'),
          onTap: onPlus,
          size: _button,
          background: colors.accent,
          foreground: Colors.white,
        ),
      ],
    );
  }
}

/// A small circle that can be tapped a little outside its edge too.
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final Color background;
  final Color foreground;
  final Color? border;

  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.size,
    required this.background,
    required this.foreground,
    this.border,
  });

  /// How wide and high the tap area is.
  static const double reach = 38;
  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          width: reach,
          height: height,
          child: Center(
            child: Opacity(
              opacity: onTap == null ? 0.4 : 1,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: background,
                  shape: BoxShape.circle,
                  border: border == null
                      ? null
                      : Border.all(color: border!, width: 1.2),
                ),
                child: Icon(icon, size: 17, color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Totals ─────────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final BillingState billing;
  final VoidCallback onDiscount;

  /// Edits the charge at the given index, or adds one.
  final void Function([int? index]) onCharge;

  const _SummaryCard({
    required this.billing,
    required this.onDiscount,
    required this.onCharge,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final hasDiscount = billing.discountAmount > 0;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AmountRow(
            label: tr('Subtotal'),
            value: formatTzs(billing.subtotalAmount),
          ),
          if (hasDiscount) ...[
            const SizedBox(height: 10),
            _AmountRow(
              label: tr('Discount ({percent}%)', {
                'percent': NumberFormat('0.##').format(billing.discountPercent)
              }),
              value: formatTzs(-billing.discountAmount),
              color: colors.success,
            ),
          ],
          if (billing.pointsDiscount > 0) ...[
            const SizedBox(height: 10),
            _AmountRow(
              label: tr('Points used ({n})', {'n': billing.pointsUsed}),
              value: formatTzs(-billing.pointsDiscount),
              color: colors.success,
            ),
          ],
          for (final (i, c) in billing.charges.indexed)
            InkWell(
              key: ValueKey('charge-row-$i'),
              onTap: () => onCharge(i),
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: _AmountRow(
                          label: c.name, value: formatTzs(c.amount)),
                    ),
                    const SizedBox(width: 8),
                    Icon(AppIcons.edit, size: 15, color: colors.accent),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Divider(height: 1, thickness: 1, color: colors.divider),
          ),
          Row(
            children: [
              Expanded(
                child: _SoftAction(
                  key: const ValueKey('add-charge'),
                  icon: AppIcons.addProduct,
                  label: tr('Add charge'),
                  background: colors.accentSoft,
                  foreground: colors.accent,
                  onTap: onCharge,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SoftAction(
                  icon: AppIcons.percent,
                  label: hasDiscount ? tr('Edit discount') : tr('Add discount'),
                  background: colors.successSoft,
                  foreground: colors.success,
                  onTap: onDiscount,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _AmountRow({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      children: [
        // Capped rather than Flexible, so the amount gets all the rest.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 170),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              color: color ?? colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: color ?? colors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SoftAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  const _SoftAction({
    super.key,
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: foreground),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: foreground,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  final double total;
  final int lines;

  const _TotalCard({required this.total, required this.lines});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Total'),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.accent,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                lines == 1 ? tr('1 line') : tr('{lines} lines', {'lines': lines}),
                style: TextStyle(
                    fontSize: 13, color: colors.accent.withValues(alpha: 0.75)),
              ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                formatTzs(total),
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: colors.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Cash change ────────────────────────────────────────────────────────────

class _CashCard extends StatelessWidget {
  final double total;
  final TextEditingController controller;
  final double? cashReceived;
  final ValueChanged<double?> onChanged;

  const _CashCard({
    required this.total,
    required this.controller,
    required this.cashReceived,
    required this.onChanged,
  });

  /// "Exact" plus the next round notes above the total.
  List<double> _suggestions() {
    if (total <= 0) return const [];
    final result = <double>[total];
    for (final step in const [1000, 5000, 10000, 50000]) {
      final rounded = (total / step).ceil() * step.toDouble();
      if (rounded > total && !result.contains(rounded)) result.add(rounded);
      if (result.length == 4) break;
    }
    return result;
  }

  void _pick(double amount) {
    controller.text = NumberFormat('0.##').format(amount);
    onChanged(amount);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final cash = cashReceived;

    return SectionCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            onChanged: (v) => onChanged(double.tryParse(v)),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: boxFieldDecoration(
              colors,
              label: tr('Cash received'),
              hint: '0',
              prefix: 'TZS  ',
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        controller.clear();
                        onChanged(null);
                      },
                      icon: const Icon(AppIcons.close, size: 19),
                      color: colors.textMuted,
                      tooltip: tr('Clear'),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, amount) in _suggestions().indexed)
                _QuickAmount(
                  label: i == 0 ? tr('Exact') : formatAmount(amount),
                  selected: cash == amount,
                  onTap: () => _pick(amount),
                ),
            ],
          ),
          if (cash != null) ...[
            const SizedBox(height: 10),
            _ChangeResult(difference: cash - total),
          ],
        ],
      ),
    );
  }
}

class _QuickAmount extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _QuickAmount({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: selected ? colors.accent : colors.accentSoft,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : colors.accent,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChangeResult extends StatelessWidget {
  final double difference;

  const _ChangeResult({required this.difference});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final short = difference < 0;
    final color = short ? colors.danger : colors.success;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: short ? colors.dangerSoft : colors.successSoft,
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      child: Row(
        children: [
          Icon(
            short ? AppIcons.problem : AppIcons.done,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              short ? tr('Still to pay') : tr('Change to give'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                formatTzs(difference.abs()),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Pay bar ────────────────────────────────────────────────────────────────

class _PayBar extends StatelessWidget {
  final String method;
  final double total;
  final bool saving;
  final VoidCallback? onCollect;

  const _PayBar({
    required this.method,
    required this.total,
    required this.saving,
    required this.onCollect,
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
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: _CollectButton(
            // Says how it is paid, since the choice may be scrolled away.
            label: tr('{method} {amount} · Save',
                {'method': method, 'amount': formatTzs(total)}),
            saving: saving,
            onTap: onCollect,
          ),
        ),
      ),
    );
  }
}

class _CollectButton extends StatelessWidget {
  final String label;
  final bool saving;
  final VoidCallback? onTap;

  const _CollectButton({
    required this.label,
    required this.saving,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null && !saving ? 0.5 : 1,
      child: Material(
        color: AppTheme.primaryColor,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: AppSize.button,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                child: saving
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            tr('Saving…'),
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      )
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Customer ──

/// "Add customer" (optional), or the chosen customer with what they owe.
class _CustomerTile extends StatelessWidget {
  final Customer? customer;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  const _CustomerTile({
    required this.customer,
    required this.onPick,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final c = customer;
    if (c == null) {
      return DashedCard(
        onTap: onPick,
        color: colors.card,
        outline: colors.textMuted.withValues(alpha: 0.5),
        radius: AppRadius.card,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Icon(AppIcons.addCustomer, color: colors.accent, size: 21),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Add customer'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              tr('Optional'),
              style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
            ),
          ],
        ),
      );
    }
    return AccountsBuilder(builder: (context, accounts) {
      final balance = accounts[c.id]?.balance ?? 0;
      return SectionCard(
        onTap: onPick,
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            LetterAvatar(text: c.name, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (c.phone.isNotEmpty)
                    Text(
                      c.phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  if (balance > 0.5)
                    Text(
                      tr('Owes {amount}', {'amount': formatTzs(balance)}),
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
            IconButton(
              tooltip: tr('Remove customer'),
              onPressed: onRemove,
              icon: Icon(AppIcons.close,
                  size: 20, color: colors.textSecondary),
            ),
          ],
        ),
      );
    });
  }
}

/// The customer's points: how many they have, what this sale adds, and a
/// button to pay with them. Nothing while the shop gives no points.
class PointsTile extends StatelessWidget {
  final BillingState billing;
  final String method;
  final void Function(LoyaltyRules rules, int balance) onUse;

  const PointsTile({
    super.key,
    required this.billing,
    required this.method,
    required this.onUse,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return PointsBuilder(builder: (context, rules, points) {
      if (!rules.on) return const SizedBox.shrink();
      final balance = points[billing.customer?.id] ?? 0;
      final earns = rules.pointsFor(
          billing.itemsPayable - billing.pointsDiscount, method);
      final canUse = rules.usable(balance, billing.itemsPayable) > 0;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SectionCard(
          key: const ValueKey('points-tile'),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              const IconChip(icon: AppIcons.star),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pointsLabel(balance),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      earns > 0
                          ? tr('+{n} with this sale', {'n': earns})
                          : method == SaleTransaction.payLater &&
                                  !rules.onCredit
                              ? tr('No points when paying later')
                              : tr('1 point for every {amount}',
                                  {'amount': formatTzs(rules.spend)}),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (canUse || billing.pointsUsed > 0) ...[
                const SizedBox(width: 10),
                // A fixed width, so long labels shrink instead of
                // squeezing the text beside them.
                SizedBox(
                  width: 124,
                  child: AppButton(
                    key: const ValueKey('use-points'),
                    label: billing.pointsUsed > 0
                        ? tr('Change')
                        : tr('Use points'),
                    style: AppButtonStyle.tonal,
                    height: 42,
                    onPressed: () => onUse(rules, balance),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    });
  }
}

/// Explains what Pay later will do to the customer's balance.
class CreditNote extends StatelessWidget {
  final Customer? customer;
  final double total;

  const CreditNote(
      {super.key, required this.customer, required this.total});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final c = customer;
    Widget note(String text) => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.warningSoft,
            borderRadius: BorderRadius.circular(AppRadius.tile),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.clock, color: colors.warning, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
    if (c == null) {
      return note(tr('Pay later: choose who is buying on credit.'));
    }
    return AccountsBuilder(builder: (context, accounts) {
      final after = (accounts[c.id]?.balance ?? 0) + total;
      return note(tr('{amount} goes on {name}\'s account. '
          'They will owe {amount2}.', {'amount': formatTzs(total), 'name': c.name, 'amount2': formatTzs(after)}));
    });
  }
}
