import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../domain/purchase_order.dart';
import '../../domain/stock_move.dart';
import '../../domain/stock_places.dart';
import '../inventory_cubit.dart';
import '../widgets/expiry_widgets.dart';
import '../widgets/inventory_widgets.dart';
import '../widgets/stock_ui.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/utils/go_back.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/window_parts.dart';
import '../../../desktop/widgets/product_search_box.dart';
import '../../../product/presentation/widgets/product_thumb.dart';

part 'receive_stock_desktop.dart';

/// Records a delivery: which products, how many, what each cost.
/// Route: /inventory/receive (extra: products to start with, or the
/// purchase order that arrived).
class ReceiveStockPage extends StatefulWidget
    implements DesktopLayout {
  final List<Product> initial;
  final PurchaseOrder? order;

  /// Fixed clock for tests.
  final DateTime? now;

  const ReceiveStockPage(
      {super.key, this.initial = const [], this.order, this.now});

  @override
  State<ReceiveStockPage> createState() => _ReceiveStockPageState();
}

class _Line {
  final Product product;
  final TextEditingController qty;
  final TextEditingController cost;
  DateTime? expiry;
  String batchNo = '';

  _Line(this.product, {double quantity = 1, double? unitCost})
      : qty = TextEditingController(text: plainQty(quantity)),
        cost = TextEditingController(
            text: (unitCost ?? product.costPrice) > 0
                ? formatAmount(unitCost ?? product.costPrice)
                : '');

  double get quantity => parseQty(qty.text) ?? 0;

  double get unitCost =>
      double.tryParse(cost.text.replaceAll(',', '').trim()) ?? 0;

  void dispose() {
    qty.dispose();
    cost.dispose();
  }
}

class _ReceiveStockPageState extends State<ReceiveStockPage> {
  final List<_Line> _lines = [];
  final _note = TextEditingController();
  Supplier? _supplier;

  /// Where it goes; null is the shop.
  StockPlace? _place;

  /// On the order, but deleted from the products since.
  final List<String> _gone = [];
  bool _fromDrawer = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final order = widget.order;
    if (order != null) _fill(order);
    for (final p in widget.initial) {
      // Enough to get back above the alert level.
      final need = p.trackStock ? (p.alertLevel * 2 - p.stock).ceilToDouble() : 1.0;
      _lines.add(_Line(p, quantity: need > 0 ? need : 1));
    }
  }

  /// What is still to come on [order].
  void _fill(PurchaseOrder order) {
    final state = context.read<InventoryCubit>().state;
    final products = {
      for (final p in context.read<ProductBloc>().state.products) p.id: p,
    };
    final progress = state.progress(order);
    _supplier =
        state.suppliers.where((s) => s.id == order.supplierId).firstOrNull;
    for (final l in order.lines) {
      final left = progress.remaining(l);
      if (left <= 0) continue;
      final p = products[l.productId];
      if (p == null) {
        _gone.add(l.productName);
      } else {
        _lines.add(_Line(p,
            quantity: left, unitCost: l.unitCost > 0 ? l.unitCost : null));
      }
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

  double get _total =>
      _lines.fold(0, (sum, l) => sum + l.quantity * l.unitCost);

  double get _units => roundQty(_lines.fold(0.0, (sum, l) => sum + l.quantity));

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _set(VoidCallback change) => setState(change);

  /// Adds [p], or one more of it when it is already on the delivery
  /// (a scanner beeping the same box twice).
  void _add(Product p) {
    final same = _lines.where((l) => l.product.id == p.id).lastOrNull;
    setState(() {
      if (same != null) {
        same.qty.text = plainQty(roundQty(same.quantity + 1));
      } else {
        _lines.add(_Line(p));
      }
    });
  }

  Future<void> _addItem() async {
    final p = await pickProduct(context,
        title: tr('Add to delivery'),
        exclude: {for (final l in _lines) l.product.id});
    if (p != null && mounted) setState(() => _lines.add(_Line(p)));
  }

  Future<void> _editExpiry(_Line line) async {
    final choice = await showExpirySheet(
      context,
      product: line.product,
      expiry: line.expiry,
      batchNo: line.batchNo,
      now: widget.now,
    );
    if (choice == null || !mounted) return;
    setState(() {
      line.expiry = choice.expiry;
      line.batchNo = choice.batchNo;
    });
  }

  /// The same product again, for units with another date.
  void _splitDate(int index) {
    final line = _lines[index];
    final other = _Line(line.product)..cost.text = line.cost.text;
    setState(() => _lines.insert(index + 1, other));
  }

  Future<void> _pickSupplier() async {
    final picked = await pickSupplier(context, _supplier);
    if (picked != null && mounted) setState(() => _supplier = picked.supplier);
  }

  Future<void> _save() async {
    if (_units <= 0 || _saving) return;
    setState(() => _saving = true);
    final products = context.read<ProductBloc>();
    final units = _units;
    try {
      await context.read<InventoryCubit>().receive(
        lines: [
          for (final l in _lines)
            ReceiveLine(l.product, l.quantity, l.unitCost,
                expiry: l.expiry, batchNo: l.batchNo),
        ],
        supplier: _supplier,
        paidFromDrawer: _fromDrawer,
        note: _note.text,
        place: _place,
        orderId: widget.order?.id,
        time: widget.now,
      );
    } on InventoryException catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _snack(e.message, error: true);
      }
      return;
    }
    products.add(LoadProducts());
    if (!mounted) return;
    _snack(trnQty(units, 'Stock received: {n} unit', 'Stock received: {n} units'));
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/inventory');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopReceive(this);
    final colors = PosColors.of(context);
    final total = _total;
    final hasPlaces =
        context.select((InventoryCubit c) => c.state.places.isNotEmpty);
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: StockBottomBar(
        title: formatTzs(total),
        subtitle: '${formatQty(_units)} ${tr('units')}',
        label: tr('Receive'),
        onPressed: _units > 0 && !_saving ? _save : null,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: widget.order?.number ?? tr('Receive stock')),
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
                  ]),
                  if (hasPlaces) ...[
                    SectionTitle(tr('Where does it go?')),
                    PlaceChips(
                      value: _place?.id,
                      onChanged: (p) => setState(() => _place = p),
                    ),
                  ],
                  SectionTitle(tr('Items')),
                  if (widget.order != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(
                        [
                          tr('Change the numbers to what really arrived. The '
                              'rest stays on the order.'),
                          if (_gone.isNotEmpty)
                            tr('No longer in your products: {names}', {'names': _gone.join(', ')}),
                        ].join(' '),
                        style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: colors.textSecondary),
                      ),
                    ),
                  for (final (i, l) in _lines.indexed) ...[
                    _LineCard(
                      key: ObjectKey(l),
                      line: l,
                      now: widget.now,
                      onExpiry: () => _editExpiry(l),
                      onOtherDate: () => _splitDate(i),
                      onChanged: () => setState(() {}),
                      onRemove: () => setState(() {
                        _lines.removeAt(i).dispose();
                      }),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  AppButton(
                    label: _lines.isEmpty ? tr('Add item') : tr('Add another item'),
                    icon: Icons.add_rounded,
                    style: AppButtonStyle.tonal,
                    onPressed: _addItem,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Material(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(AppRadius.field),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      value: _fromDrawer,
                      onChanged: (v) => setState(() => _fromDrawer = v),
                      activeThumbColor: Colors.white,
                      activeTrackColor: AppTheme.primaryColor,
                      title: Text(
                        tr('Paid from the cash drawer'),
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        tr('Shows as cash taken out at end of day'),
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _note,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: tr('Note (e.g. invoice number)'),
                      filled: true,
                      fillColor: colors.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.field),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.field),
                        borderSide: BorderSide(color: colors.border),
                      ),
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

class _LineCard extends StatelessWidget {
  final _Line line;
  final VoidCallback onChanged;
  final VoidCallback onRemove;
  final VoidCallback onExpiry;
  final VoidCallback onOtherDate;
  final DateTime? now;

  const _LineCard({
    super.key,
    required this.line,
    required this.onExpiry,
    required this.onOtherDate,
    this.now,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final p = line.product;
    final qty = line.quantity;
    return StockLineCard(
      name: p.name,
      subtitle: tr('Now: {p}', {'p': stockLabel(p)}),
      quantity: line.qty,
      decimal: p.allowsDecimals,
      cost: line.cost,
      onChanged: onChanged,
      onRemove: onRemove,
      children: [
        const SizedBox(height: 10),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ExpiryButton(
              key: ValueKey('expiry-${p.id}'),
              expiry: line.expiry,
              batchNo: line.batchNo,
              now: now,
              onTap: onExpiry,
            ),
            if (line.expiry != null)
              TextButton(
                onPressed: onOtherDate,
                child: Text(tr('Some have another date')),
              ),
          ],
        ),
        if (line.unitCost > 0 && qty > 0) ...[
          const SizedBox(height: 8),
          Text(
            '${qtyWithUnit(qty, p.unit)} × ${formatTzs(line.unitCost)} = '
            '${formatTzs(qty * line.unitCost)}',
            style: TextStyle(
                fontSize: 13.5, color: PosColors.of(context).textSecondary),
          ),
        ],
      ],
    );
  }
}
