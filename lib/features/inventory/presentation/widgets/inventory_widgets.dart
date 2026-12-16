import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';

/// Back button, title and optional actions.
class InventoryHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;

  const InventoryHeader(
      {super.key, required this.title, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 12),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/manage'),
            icon: Icon(Icons.arrow_back_ios_new_rounded,
                size: 22, color: colors.textPrimary),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          for (final a in actions) ...[const SizedBox(width: 10), a],
        ],
      ),
    );
  }
}

/// "12 left", "Out of stock" or "Not counted".
String stockLabel(Product p) {
  if (!p.trackStock) return 'Not counted';
  if (p.stock <= 0) return 'Out of stock';
  return '${p.stock} left';
}

/// Icon and colours for a kind of stock change (null = sale).
(IconData, Color, Color) stockKindStyle(
    BuildContext context, StockMoveKind? kind) {
  final colors = PosColors.of(context);
  return switch (kind) {
    null => (Icons.receipt_long_outlined, colors.accent, colors.accentSoft),
    StockMoveKind.received => (
        Icons.move_to_inbox_outlined,
        colors.success,
        colors.successSoft
      ),
    StockMoveKind.counted => (
        Icons.fact_check_outlined,
        colors.warning,
        colors.warningSoft
      ),
    _ => (Icons.report_gmailerrorred_rounded, colors.danger, colors.dangerSoft),
  };
}

/// One line of stock history.
class StockEventRow extends StatelessWidget {
  final StockEvent event;
  final bool showDate;

  const StockEventRow({super.key, required this.event, this.showDate = false});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final e = event;
    final (icon, color, background) = stockKindStyle(context, e.kind);
    final when = DateFormat(showDate ? 'd MMM, HH:mm' : 'HH:mm').format(e.time);
    final what = e.kind?.label ?? 'Sold';
    final qty = e.quantity > 0 ? '+${e.quantity}' : '${e.quantity}';
    final sale = e.sale;
    return InkWell(
      onTap: sale == null
          ? null
          : () => context.push('/sales/receipt/${sale.id}', extra: sale),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            IconChip(icon: icon, color: color, background: background),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.productName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    [when, what, if (e.detail.isNotEmpty) e.detail].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              qty,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: e.quantity > 0
                    ? colors.success
                    : e.quantity < 0
                        ? colors.textPrimary
                        : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets the user pick a product (searchable). [onlyTracked] limits the list
/// to products whose stock is counted.
Future<Product?> pickProduct(
  BuildContext context, {
  String title = 'Choose product',
  bool onlyTracked = false,
  Set<String> exclude = const {},
}) {
  final products = context
      .read<ProductBloc>()
      .state
      .products
      .where((p) => (!onlyTracked || p.trackStock) && !exclude.contains(p.id))
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return showAppPickerSheet<Product>(
    context: context,
    title: title,
    searchHint: 'Search products',
    options: [
      for (final p in products)
        PickerOption(p, p.name,
            icon: Icons.inventory_2_outlined,
            tag: !p.trackStock
                ? null
                : p.stock <= 0
                    ? 'Out'
                    : '${p.stock} left'),
    ],
  );
}

/// Picks a product, then writes off some of its stock. Returns the move.
Future<StockMove?> startWriteOff(BuildContext context,
    {Product? product}) async {
  final p = product ??
      await pickProduct(context,
          title: 'What was damaged or lost?', onlyTracked: true);
  if (p == null || !context.mounted) return null;
  return showAppSheet<StockMove>(
    context: context,
    title: 'Write off ${p.name}',
    subtitle: '${stockLabel(p)} · stock you can\'t sell',
    builder: (_) => _WriteOffBody(product: p),
  );
}

class _WriteOffBody extends StatefulWidget {
  final Product product;

  const _WriteOffBody({required this.product});

  @override
  State<_WriteOffBody> createState() => _WriteOffBodyState();
}

class _WriteOffBodyState extends State<_WriteOffBody> {
  final _qty = TextEditingController(text: '1');
  final _note = TextEditingController();
  StockMoveKind _kind = StockMoveKind.damaged;
  bool _saving = false;

  int get _value => int.tryParse(_qty.text.trim()) ?? 0;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_value <= 0 || _saving) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final products = context.read<ProductBloc>();
    try {
      final move = await context.read<InventoryCubit>().writeOff(
            product: widget.product,
            quantity: _value,
            kind: _kind,
            note: _note.text,
          );
      products.add(LoadProducts());
      navigator.pop(move);
    } on InventoryException catch (e) {
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(
        content: Text(e.message),
        backgroundColor: AppTheme.errorColor,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  void _step(int by) {
    final next = (_value + by).clamp(1, 1 << 30);
    _qty.text = '$next';
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = widget.product;
    final tooMany = p.trackStock && _value > p.stock;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Quantity',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              QuantityStepper(
                controller: _qty,
                onMinus: _value > 1 ? () => _step(-1) : null,
                onPlus: () => _step(1),
                onChanged: () => setState(() {}),
              ),
            ],
          ),
          if (tooMany)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Only ${p.stock} in stock. Stock will go to 0.',
                style: TextStyle(fontSize: 13, color: colors.warning),
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in StockMoveKind.writeOffs)
                ChoiceChip(
                  label: Text(k.label),
                  selected: _kind == k,
                  selectedColor: AppTheme.primaryColor,
                  showCheckmark: false,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _kind == k ? Colors.white : colors.textPrimary,
                  ),
                  onSelected: (_) => setState(() => _kind = k),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Note (optional)',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.field),
              ),
            ),
          ),
          if (p.costPrice > 0 && _value > 0) ...[
            const SizedBox(height: 12),
            Text(
              'Cost to the shop: ${formatTzs(p.costPrice * _value)}',
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: 'Write off',
            icon: Icons.remove_circle_outline_rounded,
            style: AppButtonStyle.danger,
            onPressed: _value > 0 && !_saving ? _save : null,
          ),
        ],
      ),
    );
  }
}

/// − [count] + with a typed count in the middle.
class QuantityStepper extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final VoidCallback onChanged;
  final String? hint;

  const QuantityStepper({
    super.key,
    required this.controller,
    required this.onMinus,
    required this.onPlus,
    required this.onChanged,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget round(IconData icon, String tooltip, VoidCallback? onTap) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          style: IconButton.styleFrom(
            backgroundColor: colors.stepperBg,
            minimumSize: const Size(40, 40),
          ),
          icon: Icon(icon,
              size: 20,
              color: onTap == null ? colors.textMuted : colors.textPrimary),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        round(Icons.remove_rounded, 'One less', onMinus),
        const SizedBox(width: 6),
        SizedBox(
          width: 64,
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => onChanged(),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.chip),
                borderSide: BorderSide(color: colors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.chip),
                borderSide: BorderSide(color: colors.border),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        round(Icons.add_rounded, 'One more', onPlus),
      ],
    );
  }
}
