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

/// A way to pay. [value] is what gets stored on the sale, so existing
/// reports keep grouping it the same way.
class _PayMethod {
  final String value;
  final String _label;
  final IconData icon;

  const _PayMethod(this.value, this._label, this.icon);

  String get label => tr(_label);
}

const _payMethods = [
  _PayMethod('Cash', 'Cash', Icons.payments_outlined),
  _PayMethod('Mobile Money', 'Mobile money', Icons.phone_android_rounded),
  _PayMethod('Card', 'Card', Icons.credit_card_rounded),
  _PayMethod('Bank transfer', 'Bank', Icons.account_balance_outlined),
  _PayMethod(SaleTransaction.payLater, 'Pay later', Icons.schedule_rounded),
];

/// The ways to pay [shop] takes. With a single mobile money network the
/// chip is named after it (the sale still records 'Mobile Money').
List<_PayMethod> _methodsFor(Shop? shop) {
  final networks = shop?.lipaNumbers.keys.toList() ?? const <String>[];
  return [
    for (final m in _payMethods)
      if (shop == null || shop.accepts(m.value))
        m.value == 'Mobile Money' && networks.length == 1
            ? _PayMethod(m.value, networks.single, m.icon)
            : m,
  ];
}

/// The cart: change quantities, add a discount, pick how the customer pays,
/// then collect. Route: /checkout.
class CheckoutPage extends StatefulWidget {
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
              customer.id, context.read<SalesBloc>().state.allSales),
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

            return Scaffold(
              backgroundColor: colors.panel,
              // In the bottom slot so snack bars float above it rather
              // than over the Collect button.
              bottomNavigationBar: items.isEmpty
                  ? null
                  : _PayBar(
                      methods: _methodsFor(shop),
                      method: _paymentMethod,
                      total: billing.totalAmount,
                      payLater: _paymentMethod == SaleTransaction.payLater,
                      saving: billing.isSaving,
                      onMethod: (m) => setState(() => _paymentMethod = m),
                      onHold: billing.isSaving ? null : _hold,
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
                      onClear:
                          items.isEmpty ? null : () => _clear(items.length),
                    ),
                  ),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: EmptyState(
                              icon: Icons.shopping_cart_outlined,
                              title: tr('Your cart is empty'),
                              message: tr('Scan or search for products to sell.'),
                              action: AppButton(
                                label: tr('Start scanning'),
                                icon: Icons.qr_code_scanner_rounded,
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
                                const SizedBox(height: 10),
                              ],
                              const SizedBox(height: 4),
                              _CustomerTile(
                                customer: billing.customer,
                                onPick: () => _pickCustomer(billing.customer),
                                onRemove: () => context
                                    .read<BillingBloc>()
                                    .add(const SetCustomerEvent(null)),
                              ),
                              if (billing.customer != null)
                                _PointsTile(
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
                                onInvoiceQr: () => showInvoiceQrSheet(
                                  context,
                                  data: _invoiceQrData(
                                      shop?.name ?? 'Smart POS', billing),
                                ),
                              ),
                              const SizedBox(height: 12),
                              _TotalCard(
                                total: billing.totalAmount,
                                lines: items.length,
                              ),
                              if (_paymentMethod ==
                                  SaleTransaction.payLater) ...[
                                const SizedBox(height: 12),
                                _CreditNote(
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
                              if (context.read<InvoicesCubit?>() != null) ...[
                                const SizedBox(height: 12),
                                MenuGroup(children: [
                                  MenuTile(
                                    key: const ValueKey('make-invoice'),
                                    icon: Icons.description_outlined,
                                    title: tr('Make an invoice'),
                                    subtitle: tr('A4 PDF to share; pay now or later'),
                                    onTap: () => _toInvoice(
                                        billing, InvoiceKind.invoice),
                                  ),
                                  MenuTile(
                                    key: const ValueKey('make-estimate'),
                                    icon: Icons.request_quote_outlined,
                                    title: tr('Save as estimate'),
                                    subtitle: tr('A price quote; nothing is sold yet'),
                                    onTap: () => _toInvoice(
                                        billing, InvoiceKind.estimate),
                                  ),
                                ]),
                              ],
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
  final VoidCallback? onClear;

  const _CartHeader({
    required this.lines,
    required this.printing,
    required this.onBack,
    required this.onPrint,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final media = MediaQuery.of(context);
    // Drop the "Print" label when space is short.
    final compact = media.size.width < 360 || media.textScaler.scale(1) > 1.15;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: onBack,
            icon: Icon(Icons.arrow_back_ios_new_rounded,
                size: 22, color: colors.textPrimary),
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
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (lines > 0) ...[
                  const SizedBox(width: 10),
                  Container(
                    constraints: const BoxConstraints(minWidth: 32),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: colors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      '$lines',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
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
          if (onPrint != null) ...[
            Tooltip(
              message: tr('Print receipt'),
              excludeFromSemantics: !compact,
              child: Material(
                color: colors.accentSoft,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: printing ? null : onPrint,
                  child: SizedBox(
                    height: AppSize.headerAction,
                    child: Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: compact ? 11 : 16),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (printing)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: colors.accent),
                            )
                          else
                            Icon(Icons.print_outlined,
                                size: 20, color: colors.accent),
                          if (!compact) ...[
                            const SizedBox(width: 8),
                            Text(
                              tr('Print'),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: colors.accent,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          if (onClear != null)
            Tooltip(
              message: tr('Clear cart'),
              child: Material(
                color: colors.dangerSoft,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onClear,
                  child: SizedBox.square(
                    dimension: AppSize.headerAction,
                    child: Icon(Icons.delete_outline_rounded,
                        size: 22, color: colors.danger),
                  ),
                ),
              ),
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
        borderRadius: BorderRadius.circular(AppRadius.field + 2),
        side: BorderSide(color: colors.border, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.search_rounded, color: colors.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr('Add item by name or code'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: colors.textMuted),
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

  static const double _avatar = 48;
  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final product = item.product;

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            height: 1.25,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatTzs(item.total),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
    final perUnitName = item.unitName;
    final showEach = item.quantity != 1 ||
        perUnitName != Product.defaultUnit ||
        (item.wholesale && product.hasWholesale);
    final each = showEach
        ? Padding(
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
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
          )
        : null;

    // Pieces or packs, for products sold both ways.
    final packToggle = product.hasPack
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _Toggle(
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
              ),
            ),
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
      visualDensity: VisualDensity.compact,
      icon: Icon(Icons.delete_outline_rounded, color: colors.textMuted),
    );

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // TZS amounts are long, so on phones the stepper sits on its
          // own row; wide screens fit everything on one.
          final inline =
              constraints.maxWidth - _avatar - _gap - _LineStepper.width - 48 >=
                  180 * scale;
          if (inline) {
            return Row(
              children: [
                ProductThumb(product: product, size: _avatar),
                const SizedBox(width: _gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      info,
                      if (each != null) each,
                      if (packToggle != null) packToggle,
                      ExpiryHint(productId: product.id),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                stepper,
                bin,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProductThumb(product: product, size: _avatar),
                  const SizedBox(width: _gap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        info,
                        if (each != null) each,
                        if (packToggle != null) packToggle,
                        ExpiryHint(productId: product.id),
                      ],
                    ),
                  ),
                  bin,
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: _avatar + _gap, right: 8),
                child: Align(alignment: Alignment.centerRight, child: stepper),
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

  static const double _button = 34;
  static const double _box = 44;
  static const double width = _button * 2 + _box + 12;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundButton(
          icon: Icons.remove_rounded,
          tooltip: tr('One less'),
          onTap: onMinus,
          size: _button,
          background: colors.card,
          foreground: colors.textPrimary,
          border: colors.border,
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: tr('Change quantity'),
          child: Material(
            color: colors.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.chip),
              side: BorderSide(color: colors.border, width: 1.5),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onEdit,
              child: SizedBox(
                width: _box,
                height: _button,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        formatQty(quantity),
                        style: TextStyle(
                          fontSize: 16,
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
        ),
        const SizedBox(width: 6),
        _RoundButton(
          icon: Icons.add_rounded,
          tooltip: tr('One more'),
          onTap: onPlus,
          size: _button,
          background: AppTheme.primaryColor,
          foreground: Colors.white,
        ),
      ],
    );
  }
}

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

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Material(
          color: background,
          shape: CircleBorder(
            side: border == null
                ? BorderSide.none
                : BorderSide(color: border!, width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: 20, color: foreground),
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
  final VoidCallback onInvoiceQr;

  const _SummaryCard({
    required this.billing,
    required this.onDiscount,
    required this.onCharge,
    required this.onInvoiceQr,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final hasDiscount = billing.discountAmount > 0;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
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
                    Icon(Icons.edit_outlined, size: 16, color: colors.accent),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, thickness: 1, color: colors.divider),
          ),
          Row(
            children: [
              Expanded(
                child: _SoftAction(
                  icon: Icons.qr_code_2_rounded,
                  label: tr('Invoice QR'),
                  background: colors.accentSoft,
                  foreground: colors.accent,
                  onTap: onInvoiceQr,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _SoftAction(
                  icon: Icons.percent_rounded,
                  label: hasDiscount ? tr('Edit discount') : tr('Add discount'),
                  background: colors.successSoft,
                  foreground: colors.success,
                  onTap: onDiscount,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _SoftAction(
            key: const ValueKey('add-charge'),
            icon: Icons.local_shipping_outlined,
            label: tr('Add delivery or other charge'),
            background: colors.warningSoft,
            foreground: colors.warning,
            onTap: onCharge,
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
              fontSize: 16,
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
                fontSize: 17,
                fontWeight: FontWeight.w700,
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
          height: 46,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 20, color: foreground),
                    const SizedBox(width: 8),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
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
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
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
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.accent,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                lines == 1 ? tr('1 line') : tr('{lines} lines', {'lines': lines}),
                style: TextStyle(fontSize: 14, color: colors.textSecondary),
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
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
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
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.field),
      borderSide: BorderSide.none,
    );

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconChip(
                icon: Icons.savings_outlined,
                color: colors.success,
                background: colors.successSoft,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Cash received'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      tr('Optional: works out the change'),
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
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
            decoration: InputDecoration(
              prefixText: 'TZS  ',
              prefixStyle: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
              hintText: '0',
              hintStyle: TextStyle(color: colors.textMuted),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        controller.clear();
                        onChanged(null);
                      },
                      icon: const Icon(Icons.cancel_rounded, size: 20),
                      color: colors.textMuted,
                      tooltip: tr('Clear'),
                    ),
              filled: true,
              fillColor: colors.stepperBg,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: colors.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 12),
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
            const SizedBox(height: 14),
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
      color: selected ? AppTheme.primaryColor : colors.accentSoft,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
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
            short ? Icons.error_outline_rounded : Icons.check_circle_outline,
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
  final List<_PayMethod> methods;
  final String method;
  final double total;
  final bool payLater;
  final bool saving;
  final ValueChanged<String> onMethod;
  final VoidCallback? onHold;
  final VoidCallback? onCollect;

  const _PayBar({
    required this.methods,
    required this.method,
    required this.total,
    required this.payLater,
    required this.saving,
    required this.onMethod,
    required this.onHold,
    required this.onCollect,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 44 + 8 * scale + 12,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                itemCount: methods.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final m = methods[i];
                  return _PayChip(
                    method: m,
                    selected: m.value == method,
                    onTap: () => onMethod(m.value),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  AppButton(
                    label: tr('Hold'),
                    icon: Icons.pause_circle_outline_rounded,
                    style: AppButtonStyle.secondary,
                    expand: false,
                    height: 56,
                    onPressed: onHold,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _CollectButton(
                      label: payLater
                          ? tr('Pay later {amount}', {'amount': formatTzs(total)})
                          : tr('Collect {amount}', {'amount': formatTzs(total)}),
                      saving: saving,
                      onTap: onCollect,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PayChip extends StatelessWidget {
  final _PayMethod method;
  final bool selected;
  final VoidCallback onTap;

  const _PayChip({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final fg = selected ? Colors.white : colors.textPrimary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppTheme.primaryColor : colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.field + 2),
          side: selected
              ? BorderSide.none
              : BorderSide(color: colors.border, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 32,
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.2)
                        : colors.accentSoft,
                    borderRadius: BorderRadius.circular(AppRadius.chip - 2),
                  ),
                  child: Icon(
                    method.icon,
                    size: 19,
                    color: selected ? Colors.white : colors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  method.label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: fg,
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
            height: 56,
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
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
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
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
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
      return Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.field + 2),
          side: BorderSide(color: colors.border, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPick,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.person_add_alt_1_outlined,
                    color: colors.accent, size: 24),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    tr('Add customer'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  tr('Optional'),
                  style: TextStyle(fontSize: 14, color: colors.textSecondary),
                ),
              ],
            ),
          ),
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
              icon: Icon(Icons.close_rounded, color: colors.textSecondary),
            ),
          ],
        ),
      );
    });
  }
}

/// The customer's points: how many they have, what this sale adds, and a
/// button to pay with them. Nothing while the shop gives no points.
class _PointsTile extends StatelessWidget {
  final BillingState billing;
  final String method;
  final void Function(LoyaltyRules rules, int balance) onUse;

  const _PointsTile({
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
              const IconChip(icon: Icons.stars_outlined),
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
class _CreditNote extends StatelessWidget {
  final Customer? customer;
  final double total;

  const _CreditNote({required this.customer, required this.total});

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
              Icon(Icons.schedule_rounded, color: colors.warning, size: 22),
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
