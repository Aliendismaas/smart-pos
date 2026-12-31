import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/beep_helper.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/scan_feedback.dart';
import '../../../core/widgets/barcode_keys.dart';
import '../../../core/widgets/ui/success_burst.dart';
import '../../billing/domain/entities/cart_item.dart';
import '../../billing/presentation/bloc/billing_bloc.dart';
import '../../billing/presentation/pages/checkout_page.dart';
import '../../billing/presentation/widgets/cart_sheets.dart';
import '../../billing/presentation/widgets/scan_sheets.dart';
import '../customer_dialogs.dart';
import '../../invoices/domain/invoice.dart';
import '../../invoices/presentation/invoice_editor_page.dart';
import '../../invoices/presentation/invoices_cubit.dart';
import '../../loyalty/loyalty.dart';
import '../../loyalty/points_ui.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import '../../sales/presentation/bloc/sales_bloc.dart';
import '../../shop/domain/entities/shop.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../../staff/staff.dart';
import '../desktop_sidebar.dart';
import 'bill_panel.dart';
import 'bill_tabs.dart';
import 'product_pane.dart';
import '../../sales/presentation/sales_of.dart';

/// Pages that are the selling screen on a computer.
bool isSellingPage(String location) {
  final path = Uri.parse(location).path;
  return path == '/scan' || path == '/checkout';
}

/// Turns the bill into an invoice (an empty one when the bill is empty).
void openInvoiceFromBill(BuildContext context, GoRouter router) {
  final invoices = context.read<InvoicesCubit?>();
  if (invoices == null) return;
  final billing = context.read<BillingBloc>().state;
  final items = billing.cartItems;
  final draft = invoices.newDraft(
    InvoiceKind.invoice,
    lines: [
      for (final item in items)
        InvoiceLine(
          productId: item.product.id,
          name: item.product.name,
          unit: item.unitName,
          price: item.unitPrice,
          quantity: item.quantity,
          costPrice: item.unitCost,
          perUnit: item.perUnit,
        ),
      for (final c in billing.charges)
        InvoiceLine(name: c.name, price: c.amount, quantity: 1),
    ],
    discount: billing.discountAmount,
    customer: billing.customer,
  );
  router.push('/invoices/new',
      extra: InvoiceEditorArgs(draft, fromCart: items.isNotEmpty));
}

/// Selling on a computer: products on the left, the bill on the right,
/// several bills at once in tabs, and keys for everything.
class DesktopSellPage extends StatefulWidget {
  const DesktopSellPage({super.key});

  @override
  State<DesktopSellPage> createState() => _DesktopSellPageState();
}

class _DesktopSellPageState extends State<DesktopSellPage>
    implements BillActions {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'sell search');
  final _cashController = TextEditingController();
  late final Uint8List _beep =
      buildBeepWav(frequency: 1800, durationMs: 80, amplitude: 0.8);

  late BillingState _seen;
  late List<String> _tabs;
  String? _category;
  bool _grid = true;
  String _payment = 'Cash';
  double? _cash;

  /// A code that matches no product.
  String? _unknownCode;

  /// A code being added through the full product form; sold once it exists.
  String? _pendingCode;

  BillingBloc get _bloc => context.read<BillingBloc>();

  @override
  void initState() {
    super.initState();
    _seen = _bloc.state;
    _tabs = firstTabs(_seen);
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _cashController.dispose();
    super.dispose();
  }

  void _snack(String message, {bool error = false, SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : null,
        behavior: SnackBarBehavior.floating,
        width: 460,
        duration: Duration(seconds: action == null ? 3 : 6),
        persist: false,
        action: action,
      ));
  }

  void _focusSearch() {
    _searchFocus.requestFocus();
    _search.selection =
        TextSelection(baseOffset: 0, extentOffset: _search.text.length);
  }

  void _resetPayment() {
    _payment = 'Cash';
    _cash = null;
    _cashController.clear();
  }

  // ── Finding products ───────────────────────────────────────────────────

  void _sell(Product product) {
    _bloc.add(AddProductToCartEvent(product));
    if (_unknownCode == product.barcode) setState(() => _unknownCode = null);
  }

  /// Enter in the search box: a barcode (typed or from the scanner), or
  /// the only product found.
  void _submit(String text) {
    final q = text.trim();
    if (q.isEmpty) return;
    final products = context.read<ProductBloc>().state.products;
    final byCode = products.where((p) => p.barcode == q).firstOrNull;
    final found =
        byCode == null ? findProducts(products, q, category: _category) : null;
    if (byCode != null || found!.length == 1) {
      _sell(byCode ?? found!.single);
      if (byCode != null) scanFeedback(null, _beep);
      _search.clear();
    } else if (found.isEmpty && looksLikeCode(q)) {
      setState(() => _unknownCode = q);
      _search.clear();
    }
    _searchFocus.requestFocus();
  }

  /// The USB scanner while no text field has the focus.
  void _onScanned(String code) {
    final products = context.read<ProductBloc>().state.products;
    final match = products.where((p) => p.barcode == code).firstOrNull;
    if (match == null) {
      setState(() => _unknownCode = code);
    } else {
      _sell(match);
    }
    scanFeedback(null, _beep);
  }

  Future<void> _addUnknown() async {
    final code = _unknownCode;
    if (code == null) return;
    if (!StaffSession.instance.can(Permission.manageProducts)) {
      _snack(tr("This item isn't in your products yet. Ask the "
          'owner or a manager to add it.'));
      return;
    }
    final result = await showQuickAddProductSheet(context, barcode: code);
    if (result == null || !mounted) return;
    final product = result.product;
    if (product != null) {
      context.read<ProductBloc>().add(AddProduct(product));
      _sell(product);
      return;
    }
    _pendingCode = code;
    await context.push('/products/add', extra: code);
  }

  void _onProducts(BuildContext context, ProductState state) {
    final code = _pendingCode;
    if (code == null) return;
    final created = state.products.where((p) => p.barcode == code).firstOrNull;
    if (created == null) return;
    _pendingCode = null;
    _sell(created);
  }

  // ── Bills ──────────────────────────────────────────────────────────────

  void _newBill() {
    if (_bloc.state.cartItems.isNotEmpty) {
      _bloc.add(HoldCartEvent());
      setState(_resetPayment);
    }
    _focusSearch();
  }

  void _pickBill(String id) {
    _bloc.add(ResumeHeldCartEvent(id));
    setState(_resetPayment);
    _focusSearch();
  }

  void _onBilling(BuildContext context, BillingState now) {
    final before = _seen;
    _seen = now;
    if (before.heldCarts != now.heldCarts) {
      setState(() => _tabs = nextTabs(_tabs, before, now));
    }
    final error = now.error;
    if (error != null && before.error == null) {
      _snack(error, error: true);
    } else if (now.saleCompleted && !before.saleCompleted) {
      _afterSale(now);
    } else if (now.printSuccess && !before.printSuccess) {
      _snack(tr('Printed successfully'));
    }
  }

  void _afterSale(BillingState state) {
    final customer = state.customer;
    showSuccessBurst(
      context,
      title: _payment == SaleTransaction.payLater && customer != null
          ? tr('Added to {name}\'s balance', {'name': customer.name})
          : tr('Sale recorded'),
      subtitle: state.totalAmount > 0 ? formatTzs(state.totalAmount) : null,
    );
    final sale = state.lastSale;
    if (sale != null) {
      final router = GoRouter.of(context);
      _snack(
        tr('Sale #{number} recorded', {'number': sale.receiptNumber}),
        action: SnackBarAction(
          label: tr('View receipt'),
          onPressed: () =>
              router.push('/sales/receipt/${sale.id}', extra: sale),
        ),
      );
    }
    _bloc.add(ClearCartEvent());
    context.read<ProductBloc>().add(LoadProducts());
    context.read<SalesBloc>().add(LoadDashboardEvent());
    setState(_resetPayment);
    _focusSearch();
  }

  // ── The bill (BillActions) ─────────────────────────────────────────────

  @override
  Future<void> pickCustomer() async {
    final bloc = _bloc;
    final picked = await showDesktopCustomerPicker(context,
        selected: bloc.state.customer, title: 'Customer', withAddress: false);
    if (picked != null) bloc.add(SetCustomerEvent(picked.customer));
  }

  @override
  void removeCustomer() => _bloc.add(const SetCustomerEvent(null));

  @override
  Future<void> editQuantity(CartItem item) async {
    final bloc = _bloc;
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

  @override
  void setQuantity(CartItem item, double quantity) =>
      _bloc.add(UpdateQuantityEvent(item.key, quantity));

  @override
  void setPack(CartItem item, bool asPack) =>
      _bloc.add(SetLinePackEvent(item.key, asPack));

  @override
  Future<void> editDiscount() async {
    final bloc = _bloc;
    final percent = await showDiscountSheet(
      context,
      current: bloc.state.discountPercent,
      subtotal: bloc.state.subtotalAmount,
    );
    if (percent != null) bloc.add(ApplyDiscountEvent(percent));
  }

  @override
  Future<void> editCharge([int? index]) async {
    final bloc = _bloc;
    final charges = [...bloc.state.charges];
    final choice = await showChargeSheet(context,
        current: index == null ? null : charges[index]);
    if (choice == null) return;
    final charge = choice.charge;
    if (index == null) {
      if (charge != null) charges.add(charge);
    } else if (charge == null) {
      charges.removeAt(index);
    } else {
      charges[index] = charge;
    }
    bloc.add(SetChargesEvent(charges));
  }

  @override
  Future<void> usePoints(LoyaltyRules rules, int balance) async {
    final bloc = _bloc;
    final billing = bloc.state;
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

  @override
  void setPayment(String method) => setState(() => _payment = method);

  @override
  void setCash(double? amount) => setState(() => _cash = amount);

  /// Pay later needs a customer: ask for one first, then record the sale.
  @override
  Future<void> charge() async {
    final bloc = _bloc;
    final billing = bloc.state;
    if (billing.cartItems.isEmpty || billing.isSaving) return;
    if (_payment == SaleTransaction.payLater && billing.customer == null) {
      await pickCustomer();
      if (!mounted || bloc.state.customer == null) return;
    }
    if (!mounted) return;
    final customer = bloc.state.customer;
    bloc.add(CompleteSaleEvent(
      paymentMethod: _payment,
      pointsBalance: customer == null
          ? 0
          : LoyaltyStore.balanceOf(
              customer.id, context.readSales().ofCustomer(customer.id)),
    ));
  }

  @override
  Future<void> clear() async {
    final bloc = _bloc;
    if (await confirmClearCart(context, lines: bloc.state.cartItems.length)) {
      bloc.add(ClearCartEvent());
      setState(_resetPayment);
    }
  }

  @override
  void printBill() {
    final shop = context.read<ShopBloc>().state;
    if (shop is! ShopLoaded) {
      _snack(tr('Shop details not loaded'), error: true);
      return;
    }
    _bloc.add(PrintReceiptEvent(shop: shop.shop, paymentMethod: _payment));
  }

  // ── Keys ───────────────────────────────────────────────────────────────

  void _escape() {
    if (_search.text.isNotEmpty || _unknownCode != null) {
      _search.clear();
      setState(() => _unknownCode = null);
    }
    _searchFocus.requestFocus();
  }

  Future<void> _showKeys() {
    final colors = PosColors.of(context);
    final keys = [
      ('F1', tr('Search products')),
      ('F2', tr('New bill')),
      ('F6', tr('Customer')),
      ('F12', tr('Charge')),
      ('Enter', tr('Add the product found')),
      ('Esc', tr('Clear the search')),
      ('Ctrl K', tr('Search everything')),
    ];
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Keyboard shortcuts')),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (key, what) in keys)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                          child: Text(what,
                              style: TextStyle(
                                  fontSize: 14, color: colors.textPrimary))),
                      KeyHint(key,
                          color: colors.textSecondary,
                          background: colors.stepperBg),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Close')),
          ),
        ],
      ),
    );
  }

  // ── Layout ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<BillingBloc, BillingState>(listener: _onBilling),
        BlocListener<ProductBloc, ProductState>(
          listenWhen: (p, c) => p.products != c.products,
          listener: _onProducts,
        ),
      ],
      child: BarcodeKeys(
        onCode: _onScanned,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.f1): _focusSearch,
            const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                _focusSearch,
            const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                _focusSearch,
            const SingleActivator(LogicalKeyboardKey.f2): _newBill,
            const SingleActivator(LogicalKeyboardKey.f6): pickCustomer,
            const SingleActivator(LogicalKeyboardKey.f12): charge,
            const SingleActivator(LogicalKeyboardKey.escape): _escape,
          },
          child: Scaffold(
            backgroundColor: PosColors.of(context).panel,
            body: BlocBuilder<BillingBloc, BillingState>(
              builder: (context, billing) {
                final shopState = context.watch<ShopBloc>().state;
                final Shop? shop =
                    shopState is ShopLoaded ? shopState.shop : null;
                final methods = payMethodsFor(shop);
                if (!methods.any((m) => m.value == _payment) &&
                    methods.isNotEmpty) {
                  _payment = methods.first.value;
                }
                final products =
                    context.select((ProductBloc b) => b.state.products);
                final inBill = <String, double>{};
                for (final i in billing.cartItems) {
                  inBill[i.product.id] =
                      (inBill[i.product.id] ?? 0) + i.stockUse;
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BillTabs(
                      tabs: _tabs,
                      billing: billing,
                      onPick: _pickBill,
                      onNew: _newBill,
                      onKeys: _showKeys,
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final panel =
                              (box.maxWidth * 0.40).clamp(340.0, 480.0);
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: ProductPane(
                                  products: products,
                                  search: _search,
                                  searchFocus: _searchFocus,
                                  category: _category,
                                  onCategory: (c) =>
                                      setState(() => _category = c),
                                  grid: _grid,
                                  onGrid: (g) => setState(() => _grid = g),
                                  inBill: inBill,
                                  onAdd: _sell,
                                  onSubmit: _submit,
                                  unknownCode: _unknownCode,
                                  onAddUnknown: _addUnknown,
                                  onDismissUnknown: () =>
                                      setState(() => _unknownCode = null),
                                  onNewProduct: () =>
                                      context.push('/products/add'),
                                ),
                              ),
                              SizedBox(
                                width: panel,
                                child: BillPanel(
                                  billing: billing,
                                  methods: methods,
                                  payment: _payment,
                                  cashController: _cashController,
                                  cash: _cash,
                                  actions: this,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
