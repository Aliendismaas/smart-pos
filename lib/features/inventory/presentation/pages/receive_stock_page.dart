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
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';
import '../widgets/inventory_widgets.dart';

/// Records a delivery: which products, how many, what each cost.
/// Route: /inventory/receive (extra: products to start with).
class ReceiveStockPage extends StatefulWidget {
  final List<Product> initial;

  /// Fixed clock for tests.
  final DateTime? now;

  const ReceiveStockPage({super.key, this.initial = const [], this.now});

  @override
  State<ReceiveStockPage> createState() => _ReceiveStockPageState();
}

class _Line {
  final Product product;
  final TextEditingController qty;
  final TextEditingController cost;

  _Line(this.product, {int quantity = 1})
      : qty = TextEditingController(text: '$quantity'),
        cost = TextEditingController(
            text: product.costPrice > 0 ? formatAmount(product.costPrice) : '');

  int get quantity => int.tryParse(qty.text.trim()) ?? 0;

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
  bool _fromDrawer = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final p in widget.initial) {
      // Enough to get back above the alert level.
      final need = p.trackStock ? p.alertLevel * 2 - p.stock : 1;
      _lines.add(_Line(p, quantity: need > 0 ? need : 1));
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

  int get _units => _lines.fold(0, (sum, l) => sum + l.quantity);

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _addItem() async {
    final p = await pickProduct(context,
        title: 'Add to delivery',
        exclude: {for (final l in _lines) l.product.id});
    if (p != null && mounted) setState(() => _lines.add(_Line(p)));
  }

  Future<void> _pickSupplier() async {
    final cubit = context.read<InventoryCubit>();
    var wantsNew = false;
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: 'Supplier',
      selected: _supplier?.id ?? '',
      options: [
        const PickerOption('', 'No supplier', icon: Icons.block_rounded),
        for (final s in cubit.state.suppliers)
          PickerOption(s.id, s.name,
              icon: Icons.local_shipping_outlined,
              tag: s.phone.isEmpty ? null : s.phone),
      ],
      actionLabel: 'New supplier',
      onAction: () => wantsNew = true,
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _supplier = picked.isEmpty
          ? null
          : cubit.state.suppliers.firstWhere((s) => s.id == picked));
    } else if (wantsNew) {
      final name = await showTextPromptSheet(
        context: context,
        title: 'New supplier',
        hint: 'e.g. Bakhresa wholesale',
        actionLabel: 'Add supplier',
      );
      if (name == null || name.trim().isEmpty || !mounted) return;
      final s = await cubit.addSupplier(name);
      if (mounted) setState(() => _supplier = s);
    }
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
            ReceiveLine(l.product, l.quantity, l.unitCost),
        ],
        supplier: _supplier,
        paidFromDrawer: _fromDrawer,
        note: _note.text,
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
    _snack('Stock received: $units ${units == 1 ? 'unit' : 'units'}');
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/inventory');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final total = _total;
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.panel,
          border: Border(top: BorderSide(color: colors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatTzs(total),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '$_units ${_units == 1 ? 'unit' : 'units'}',
                        maxLines: 1,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: LayoutBuilder(
                    builder: (context, box) => AppButton(
                      label: box.maxWidth < 190 ? 'Receive' : 'Receive stock',
                      icon: Icons.check_rounded,
                      height: 56,
                      onPressed: _units > 0 && !_saving ? _save : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const InventoryHeader(title: 'Receive stock'),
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
                      title: 'Supplier',
                      value: _supplier?.name ?? 'None',
                      onTap: _pickSupplier,
                    ),
                  ]),
                  const SectionTitle('Items'),
                  for (final (i, l) in _lines.indexed) ...[
                    _LineCard(
                      line: l,
                      onChanged: () => setState(() {}),
                      onRemove: () => setState(() {
                        _lines.removeAt(i).dispose();
                      }),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  AppButton(
                    label: _lines.isEmpty ? 'Add item' : 'Add another item',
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
                        'Paid from the cash drawer',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        'Shows as cash taken out at end of day',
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
                      hintText: 'Note (e.g. invoice number)',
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

  const _LineCard({
    required this.line,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = line.product;
    final qty = line.quantity;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      'Now: ${stockLabel(p)}',
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove ${p.name}',
                onPressed: onRemove,
                icon: Icon(Icons.close_rounded, color: colors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: LayoutBuilder(builder: (context, box) {
              final stepper = QuantityStepper(
                controller: line.qty,
                onMinus: qty > 1
                    ? () {
                        line.qty.text = '${qty - 1}';
                        onChanged();
                      }
                    : null,
                onPlus: () {
                  line.qty.text = '${qty + 1}';
                  onChanged();
                },
                onChanged: onChanged,
              );
              final cost = TextField(
                controller: line.cost,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                onChanged: (_) => onChanged(),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Cost',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                  ),
                ),
              );
              // Side by side when the cost field still gets ~110px.
              if (box.maxWidth >= 290) {
                return Row(children: [
                  stepper,
                  const SizedBox(width: 12),
                  Expanded(child: cost),
                ]);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [stepper, const SizedBox(height: 10), cost],
              );
            }),
          ),
          if (line.unitCost > 0 && qty > 0) ...[
            const SizedBox(height: 8),
            Text(
              '$qty × ${formatTzs(line.unitCost)} = '
              '${formatTzs(qty * line.unitCost)}',
              style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
