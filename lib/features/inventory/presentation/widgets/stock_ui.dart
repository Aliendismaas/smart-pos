import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../shop/presentation/widgets/shop_fields.dart';
import '../../domain/purchase_order.dart';
import '../../domain/stock_move.dart';
import '../../domain/stock_places.dart';
import '../inventory_cubit.dart';
import 'inventory_widgets.dart';

/// Shows [message] at the bottom, red for a problem.
void showStockMessage(BuildContext context, String message,
    {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
      behavior: SnackBarBehavior.floating,
    ));
}

/// The shop and every other place as chips; null is the shop.
class PlaceChips extends StatelessWidget {
  final String? value;
  final ValueChanged<StockPlace?> onChanged;

  /// Tells two rows of chips on one page apart in tests.
  final String name;

  const PlaceChips({
    super.key,
    required this.value,
    required this.onChanged,
    this.name = 'place',
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final places = context.select((InventoryCubit c) => c.state.places);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final p in <StockPlace?>[null, ...places])
          ChoiceChip(
            key: ValueKey('$name-${p?.id ?? 'shop'}'),
            avatar: Icon(
              p == null ? Icons.storefront_outlined : Icons.warehouse_outlined,
              size: 18,
              color: value == p?.id ? Colors.white : colors.textSecondary,
            ),
            label: Text(StockPlace.label(p?.name)),
            selected: value == p?.id,
            selectedColor: AppTheme.primaryColor,
            showCheckmark: false,
            labelStyle: TextStyle(
              fontWeight: FontWeight.w600,
              color: value == p?.id ? Colors.white : colors.textPrimary,
            ),
            onSelected: (_) => onChanged(p),
          ),
      ],
    );
  }
}

/// Lets the user pick or add a supplier. Returns null when closed, or the
/// choice, whose supplier is null for "no supplier".
Future<({Supplier? supplier})?> pickSupplier(
    BuildContext context, Supplier? selected) async {
  final cubit = context.read<InventoryCubit>();
  var wantsNew = false;
  final picked = await showAppPickerSheet<String>(
    context: context,
    title: tr('Supplier'),
    selected: selected?.id ?? '',
    options: [
      PickerOption('', tr('No supplier'), icon: Icons.block_rounded),
      for (final s in cubit.state.suppliers)
        PickerOption(s.id, s.name,
            icon: Icons.local_shipping_outlined,
            tag: s.phone.isEmpty ? null : s.phone),
    ],
    actionLabel: tr('New supplier'),
    onAction: () => wantsNew = true,
  );
  if (picked != null) {
    return (
      supplier: cubit.state.suppliers.where((s) => s.id == picked).firstOrNull
    );
  }
  if (!wantsNew || !context.mounted) return null;
  final added = await editSupplier(context);
  return added == null ? null : (supplier: added);
}

/// Adds a supplier, or changes [supplier]'s name and phone.
Future<Supplier?> editSupplier(BuildContext context, {Supplier? supplier}) =>
    showAppSheet<Supplier>(
      context: context,
      title: supplier == null ? tr('New supplier') : tr('Supplier'),
      builder: (_) => _SupplierBody(supplier: supplier),
    );

class _SupplierBody extends StatefulWidget {
  final Supplier? supplier;

  const _SupplierBody({this.supplier});

  @override
  State<_SupplierBody> createState() => _SupplierBodyState();
}

class _SupplierBodyState extends State<_SupplierBody> {
  late final _name = TextEditingController(text: widget.supplier?.name);
  late final _phone = TextEditingController(text: widget.supplier?.phone);

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final navigator = Navigator.of(context);
    final cubit = context.read<InventoryCubit>();
    final old = widget.supplier;
    if (old == null) {
      navigator.pop(await cubit.addSupplier(name, phone: _phone.text));
    } else {
      final changed =
          Supplier(id: old.id, name: name, phone: _phone.text.trim());
      await cubit.saveSupplier(changed);
      navigator.pop(changed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('supplier-name'),
            controller: _name,
            autofocus: widget.supplier == null,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: shopField(
                context, tr('Name'), tr('e.g. Bakhresa wholesale')),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('supplier-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: shopField(context, tr('WhatsApp number'),
                tr('Optional, e.g. 0712 345 678')),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: widget.supplier == null ? tr('Add supplier') : tr('Save'),
            icon: Icons.check_rounded,
            onPressed: _name.text.trim().isEmpty ? null : _save,
          ),
        ],
      ),
    );
  }
}

/// A product being received, ordered or moved: name, how many, and the
/// cost of one when there is a [cost] field.
class StockLineCard extends StatelessWidget {
  final String name;
  final String subtitle;
  final TextEditingController quantity;
  final bool decimal;
  final TextEditingController? cost;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  /// Below the fields.
  final List<Widget> children;

  const StockLineCard({
    super.key,
    required this.name,
    required this.subtitle,
    required this.quantity,
    required this.decimal,
    this.cost,
    required this.onChanged,
    required this.onRemove,
    this.children = const [],
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final qty = parseQty(quantity.text) ?? 0;
    final cost = this.cost;
    void set(double v) {
      quantity.text = plainQty(roundQty(v));
      onChanged();
    }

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
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Remove {name}', {'name': name}),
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
                controller: quantity,
                decimal: decimal,
                onMinus: qty > 1 ? () => set(qty - 1) : null,
                onPlus: () => set(qty + 1),
                onChanged: onChanged,
              );
              if (cost == null) return stepper;
              final costField = TextField(
                controller: cost,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                onChanged: (_) => onChanged(),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: tr('Cost'),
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
                  Expanded(child: costField),
                ]);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [stepper, const SizedBox(height: 10), costField],
              );
            }),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// The bar at the bottom of a stock form: a total on the left, the button
/// on the right.
class StockBottomBar extends StatelessWidget {
  final String title;
  final String subtitle;
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  const StockBottomBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.label,
    this.icon = Icons.check_rounded,
    required this.onPressed,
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
                        title,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: AppButton(
                  label: label,
                  icon: icon,
                  height: 56,
                  onPressed: onPressed,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OrderStatusTag extends StatelessWidget {
  final OrderStatus status;

  const OrderStatusTag(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final (color, background) = switch (status) {
      OrderStatus.waiting => (colors.accent, colors.accentSoft),
      OrderStatus.late => (colors.danger, colors.dangerSoft),
      OrderStatus.partly => (colors.warning, colors.warningSoft),
      OrderStatus.received => (colors.success, colors.successSoft),
      _ => (colors.textSecondary, colors.stepperBg),
    };
    return StatusTag(
        label: status.label, color: color, background: background);
  }
}
