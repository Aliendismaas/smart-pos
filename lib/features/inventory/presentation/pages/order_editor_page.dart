import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/product_search_box.dart';
import '../../../desktop/widgets/window_parts.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../product/presentation/widgets/product_thumb.dart';
import '../../../shop/presentation/widgets/shop_fields.dart';
import '../../../staff/staff.dart';
import '../../domain/purchase_order.dart';
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';
import '../widgets/inventory_widgets.dart';
import '../widgets/stock_ui.dart';
import '../../../sales/presentation/sales_of.dart';

part 'order_editor_desktop.dart';

/// Writes or changes an order to a supplier.
/// Routes: /inventory/orders/new (extra: products to start with) and
/// /inventory/orders/:id/edit.
class OrderEditorPage extends StatefulWidget implements DesktopLayout {
  /// The order to change; null for a new one.
  final String? orderId;
  final List<Product> initial;

  /// Fixed clock for tests.
  final DateTime? now;

  const OrderEditorPage(
      {super.key, this.orderId, this.initial = const [], this.now});

  @override
  State<OrderEditorPage> createState() => _OrderEditorPageState();
}

class _Line {
  final String productId;
  final String name;
  final String unit;

  /// Null when the product was deleted since.
  final Product? product;
  final TextEditingController qty;
  final TextEditingController cost;

  _Line.product(Product p, double quantity)
      : this._(p.id, p.name, p.unit, p, quantity, p.costPrice);

  _Line._(this.productId, this.name, this.unit, this.product, double quantity,
      double unitCost)
      : qty = TextEditingController(text: plainQty(quantity)),
        cost = TextEditingController(
            text: unitCost > 0 ? formatAmount(unitCost) : '');

  double get quantity => parseQty(qty.text) ?? 0;

  double get unitCost =>
      double.tryParse(cost.text.replaceAll(',', '').trim()) ?? 0;

  void dispose() {
    qty.dispose();
    cost.dispose();
  }
}

class _OrderEditorPageState extends State<OrderEditorPage> {
  final List<_Line> _lines = [];
  late final TextEditingController _note;
  late final PurchaseOrder? _old;
  Supplier? _supplier;
  DateTime? _expected;
  bool _saving = false;

  /// product id → units sold in the last 30 days.
  late final Map<String, double> _sold;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final state = context.read<InventoryCubit>().state;
    final products = {
      for (final p in context.read<ProductBloc>().state.products) p.id: p,
    };
    _sold = unitsSold(
        context.readSales().since(DateTime(_now.year, _now.month, _now.day - 31)),
        now: _now);
    final old =
        _old = state.orders.where((o) => o.id == widget.orderId).firstOrNull;
    _note = TextEditingController(text: old?.note);
    if (old == null) {
      for (final p in widget.initial) {
        _lines.add(_Line.product(p, _suggested(p)));
      }
      return;
    }
    _expected = old.expected;
    _supplier =
        state.suppliers.where((s) => s.id == old.supplierId).firstOrNull ??
            (old.supplierName.isEmpty
                ? null
                : Supplier(id: old.supplierId ?? '', name: old.supplierName));
    for (final l in old.lines) {
      _lines.add(_Line._(l.productId, l.productName, l.unit,
          products[l.productId], l.quantity, l.unitCost));
    }
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  double _suggested(Product p) => suggestedOrder(p, _sold[p.id] ?? 0);

  double get _total => _lines.fold(0, (sum, l) => sum + l.quantity * l.unitCost);

  bool get _ready => _lines.isNotEmpty && _lines.every((l) => l.quantity > 0);

  /// Running low, not on this order and not already coming.
  List<Product> _low(List<Product> products, InventoryState state) {
    final known = {for (final l in _lines) l.productId};
    for (final o in state.orders) {
      final progress = state.progress(o);
      if (o.id == _old?.id || !progress.status(now: _now).isOpen) continue;
      known.addAll(o.lines
          .where((l) => progress.remaining(l) > 0)
          .map((l) => l.productId));
    }
    final s = StockSummary.of(products);
    return [...s.out, ...s.low].where((p) => !known.contains(p.id)).toList();
  }

  void _set(VoidCallback change) => setState(change);

  /// From the computer's search box: a product already on the order
  /// gets one more.
  void _add(Product p) {
    final same = _lines.where((l) => l.productId == p.id).lastOrNull;
    setState(() {
      if (same != null) {
        same.qty.text = plainQty(roundQty(same.quantity + 1));
      } else {
        _lines.add(_Line.product(p, _suggested(p)));
      }
    });
  }

  void _addLow(List<Product> low) => setState(() {
        for (final p in low) {
          _lines.add(_Line.product(p, _suggested(p)));
        }
      });

  Future<void> _addItem() async {
    final p = await pickProduct(context,
        title: tr('Add to order'),
        exclude: {for (final l in _lines) l.productId});
    if (p != null && mounted) {
      setState(() => _lines.add(_Line.product(p, _suggested(p))));
    }
  }

  Future<void> _pickSupplier() async {
    final picked = await pickSupplier(context, _supplier);
    if (picked != null && mounted) setState(() => _supplier = picked.supplier);
  }

  Future<void> _pickDate() async {
    final today = _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _expected ?? today.add(const Duration(days: 1)),
      firstDate: _expected != null && _expected!.isBefore(today)
          ? _expected!
          : today,
      lastDate: DateTime(today.year + 2),
    );
    if (picked != null && mounted) setState(() => _expected = picked);
  }

  Future<void> _save() async {
    if (!_ready || _saving) return;
    setState(() => _saving = true);
    final cubit = context.read<InventoryCubit>();
    final lines = [
      for (final l in _lines)
        OrderLine(
          productId: l.productId,
          productName: l.name,
          unit: l.unit,
          quantity: l.quantity,
          unitCost: l.unitCost,
        ),
    ];
    final old = _old;
    final order = old == null
        ? PurchaseOrder.create(
            number: cubit.nextOrderNumber,
            lines: lines,
            supplier: _supplier,
            expected: _expected,
            note: _note.text,
            byName: StaffSession.instance.current?.name ?? '',
            now: widget.now,
          )
        : old.copyWith(
            lines: lines,
            supplier: _supplier,
            clearSupplier: _supplier == null,
            expected: _expected,
            clearExpected: _expected == null,
            note: _note.text,
          );
    await cubit.saveOrder(order);
    if (!mounted) return;
    if (old != null && context.canPop()) {
      context.pop();
    } else {
      // Straight to the order, where it can be sent.
      context.pushReplacement('/inventory/orders/${order.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopOrderEditor(this);
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final state = context.watch<InventoryCubit>().state;
    final low = _low(products, state);
    final total = _total;
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: StockBottomBar(
        title: formatTzs(total),
        subtitle:
            trn(_lines.length, '{n} product', '{n} products'),
        label: tr('Save order'),
        onPressed: _ready && !_saving ? _save : null,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: _old?.number ?? tr('New order')),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  MenuGroup(children: [
                    MenuTile(
                      icon: Icons.local_shipping_outlined,
                      title: tr('Supplier'),
                      value: _supplier?.name ?? tr('None'),
                      onTap: _pickSupplier,
                    ),
                    MenuTile(
                      icon: Icons.event_outlined,
                      title: tr('Deliver by'),
                      value: _expected == null
                          ? tr('No date')
                          : DateFormat('d MMM yyyy').format(_expected!),
                      onTap: _pickDate,
                    ),
                  ]),
                  SectionTitle(tr('Items')),
                  if (low.isNotEmpty) ...[
                    AppButton(
                      key: const ValueKey('add-low'),
                      label: trn(low.length, 'Add {n} running low',
                          'Add {n} running low'),
                      icon: Icons.trending_down_rounded,
                      style: AppButtonStyle.secondary,
                      onPressed: () => _addLow(low),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  for (final l in _lines) ...[
                    StockLineCard(
                      key: ObjectKey(l),
                      name: l.name,
                      subtitle: switch (l.product) {
                        null => tr('No longer in your products'),
                        final p => [
                            stockLabel(p),
                            if ((_sold[p.id] ?? 0) > 0)
                              tr('Sold {soldLately} in 30 days', {
                                'soldLately': qtyWithUnit(_sold[p.id]!, p.unit)
                              }),
                          ].join(' · '),
                      },
                      quantity: l.qty,
                      decimal: l.product?.allowsDecimals ?? true,
                      cost: l.cost,
                      onChanged: () => setState(() {}),
                      onRemove: () => setState(() {
                        _lines.remove(l);
                        l.dispose();
                      }),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  AppButton(
                    label: _lines.isEmpty
                        ? tr('Add item')
                        : tr('Add another item'),
                    icon: Icons.add_rounded,
                    style: AppButtonStyle.tonal,
                    onPressed: _addItem,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextField(
                    controller: _note,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: shopField(context, tr('Note for the supplier'),
                        tr('Optional')),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
                    child: Text(
                      tr('Costs are only for you. They are not in the message '
                          'to the supplier.'),
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: colors.textSecondary),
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
