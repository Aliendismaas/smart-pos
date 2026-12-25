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
import '../../domain/expiry.dart';
import '../../domain/stock_move.dart';
import '../../domain/stock_places.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';
import 'expiry_widgets.dart';
import 'stock_ui.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

/// Back button, title and optional actions.
class InventoryHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;

  /// Where Back goes when no page is behind this one.
  final String backTo;

  const InventoryHeader(
      {super.key,
      required this.title,
      this.actions = const [],
      this.backTo = '/manage'});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 12),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: () =>
                context.canPop() ? context.pop() : context.go(backTo),
            icon: Icon(AppIcons.back,
                size: 26, color: colors.textPrimary),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppSize.pageTitle,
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
  if (!p.trackStock) return tr('Not counted');
  if (p.stock <= 0) return tr('Out of stock');
  return tr('{stock} left', {'stock': qtyWithUnit(p.stock, p.unit)});
}

/// Icon and colours for a kind of stock change (null = sale).
(IconData, Color, Color) stockKindStyle(
    BuildContext context, StockMoveKind? kind) {
  final colors = PosColors.of(context);
  return switch (kind) {
    null => (AppIcons.sales, colors.accent, colors.accentSoft),
    StockMoveKind.received => (
        AppIcons.receive,
        colors.success,
        colors.successSoft
      ),
    StockMoveKind.counted => (
        AppIcons.count,
        colors.warning,
        colors.warningSoft
      ),
    StockMoveKind.moved => (
        AppIcons.moved,
        colors.accent,
        colors.accentSoft
      ),
    _ => (AppIcons.warning, colors.danger, colors.dangerSoft),
  };
}

/// One line of stock history.
class StockEventRow extends StatelessWidget {
  final StockEvent event;
  final bool showDate;

  /// Off on a product's own page: what happened takes the name's place.
  final bool showName;

  const StockEventRow(
      {super.key,
      required this.event,
      this.showDate = false,
      this.showName = true});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final e = event;
    final (icon, color, background) = stockKindStyle(context, e.kind);
    final when = DateFormat(showDate ? 'd MMM, HH:mm' : 'HH:mm').format(e.time);
    final what = e.kind?.label ??
        ((e.sale?.isReturn ?? false) ? tr('Returned') : tr('Sold'));
    final qty = e.quantity > 0
        ? '+${formatQty(e.quantity)}'
        : formatQty(e.moved > 0 ? e.moved : e.quantity);
    final sale = e.sale;
    return InkWell(
      onTap: sale == null
          ? null
          : () => context.push('/sales/receipt/${sale.id}', extra: sale),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            IconChip(icon: icon, color: color, background: background),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    showName ? e.productName : what,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    [
                      when,
                      if (showName) what,
                      if (e.detail.isNotEmpty) e.detail
                    ].join(' · '),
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
/// to products whose stock is counted; [quantityOf] gives how many there are
/// in one place and leaves out products with none.
Future<Product?> pickProduct(
  BuildContext context, {
  String? title,
  bool onlyTracked = false,
  Set<String> exclude = const {},
  double Function(Product p)? quantityOf,
}) {
  double left(Product p) => quantityOf?.call(p) ?? p.stock;
  final products = context
      .read<ProductBloc>()
      .state
      .products
      .where((p) => (!onlyTracked || p.trackStock) && !exclude.contains(p.id))
      .where((p) => quantityOf == null || left(p) > 0)
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return showAppPickerSheet<Product>(
    context: context,
    title: title ?? tr('Choose product'),
    searchHint: tr('Search products'),
    options: [
      for (final p in products)
        PickerOption(p, p.name,
            icon: Icons.inventory_2_outlined,
            tag: !p.trackStock
                ? null
                : left(p) <= 0
                    ? tr('Out')
                    : tr('{stock} left', {'stock': qtyWithUnit(left(p), p.unit)})),
    ],
  );
}

/// Picks a product, then writes off some of its stock. Returns the move.
/// With a [batch], all of it is filled in, as expired once its date passed.
Future<StockMove?> startWriteOff(BuildContext context,
    {Product? product, StockBatch? batch, DateTime? now}) async {
  final p = product ??
      await pickProduct(context,
          title: tr('What was damaged or lost?'), onlyTracked: true);
  if (p == null || !context.mounted) return null;
  return showAppSheet<StockMove>(
    context: context,
    title: tr('Write off {name}', {'name': p.name}),
    subtitle: tr('{p} · stock you can\'t sell', {'p': stockLabel(p)}),
    builder: (_) =>
        _WriteOffBody(product: p, batch: batch, now: now ?? DateTime.now()),
  );
}

class _WriteOffBody extends StatefulWidget {
  final Product product;
  final StockBatch? batch;
  final DateTime now;

  const _WriteOffBody({
    required this.product,
    required this.batch,
    required this.now,
  });

  @override
  State<_WriteOffBody> createState() => _WriteOffBodyState();
}

class _WriteOffBodyState extends State<_WriteOffBody> {
  late final _qty = TextEditingController(
      text: widget.batch == null ? '1' : plainQty(widget.batch!.quantity));
  final _note = TextEditingController();
  late StockBatch? _batch = widget.batch;
  late StockMoveKind _kind = widget.batch?.isExpired(widget.now) ?? false
      ? StockMoveKind.expired
      : StockMoveKind.damaged;

  /// What is left by expiry date, to say which ones are written off.
  late final List<StockBatch> _batches =
      expiryBook(context, listen: false).byProduct[widget.product.id]?.batches ??
          const [];
  bool _saving = false;

  late final _places = context.read<InventoryCubit>().state.book;

  /// The shop, unless everything is somewhere else.
  late StockPlace? _place = _there(null) > 0
      ? null
      : _places.places.where((p) => _there(p.id) > 0).firstOrNull;

  double _there(String? placeId) => _places.quantity(widget.product, placeId);

  double get _value => parseQty(_qty.text) ?? 0;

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
            batch: _batch,
            place: _place,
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
    final next = _value + by < 1 ? 1.0 : roundQty(_value + by);
    _qty.text = plainQty(next);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = widget.product;
    final tooMany = p.trackStock && _value > p.stock;
    final batch = _batch;
    Widget batchChip(StockBatch? b, String label) => ChoiceChip(
          key: ValueKey('write-off-${b?.key ?? 'any'}'),
          label: Text(label),
          selected: batch?.key == b?.key,
          selectedColor: AppTheme.primaryColor,
          showCheckmark: false,
          labelStyle: TextStyle(
            fontWeight: FontWeight.w600,
            color: batch?.key == b?.key ? Colors.white : colors.textPrimary,
          ),
          onSelected: (_) => setState(() => _batch = b),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Quantity'),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              QuantityStepper(
                controller: _qty,
                decimal: p.allowsDecimals,
                onMinus: _value > 1 ? () => _step(-1) : null,
                onPlus: () => _step(1),
                onChanged: () => setState(() {}),
              ),
            ],
          ),
          if (!_places.isEmpty) ...[
            const SizedBox(height: 8),
            PlaceChips(
              name: 'write-off-place',
              value: _place?.id,
              onChanged: (p) => setState(() => _place = p),
            ),
          ],
          if (p.trackStock && !_places.isEmpty && _value > _there(_place?.id))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('Only {n} in {place}.', {
                  'n': qtyWithUnit(_there(_place?.id), p.unit),
                  'place': StockPlace.label(_place?.name),
                }),
                style: TextStyle(fontSize: 13, color: colors.warning),
              ),
            )
          else if (tooMany)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('Only {stock} in stock. Stock will go to 0.', {'stock': qtyWithUnit(p.stock, p.unit)}),
                style: TextStyle(fontSize: 13, color: colors.warning),
              ),
            )
          else if (batch != null && _value > batch.quantity)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('Only {n} left with this date.',
                    {'n': qtyWithUnit(batch.quantity, p.unit)}),
                style: TextStyle(fontSize: 13, color: colors.warning),
              ),
            ),
          if (_batches.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              tr('Which expiry date?'),
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in _batches)
                  batchChip(
                      b,
                      [
                        expiryDate(b.expiry),
                        if (b.batchNo.isNotEmpty) b.batchNo,
                      ].join(' · ')),
                batchChip(null, tr('Not sure')),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              tr('Why?'),
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
          ] else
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
              labelText: tr('Note (optional)'),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.field),
              ),
            ),
          ),
          if (p.costPrice > 0 && _value > 0) ...[
            const SizedBox(height: 12),
            Text(
              tr('Cost to the shop: {amount}', {'amount': formatTzs(p.costPrice * _value)}),
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: tr('Write off'),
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

  /// Lets the count be typed with a decimal point (1.5 kg).
  final bool decimal;

  const QuantityStepper({
    super.key,
    required this.controller,
    required this.onMinus,
    required this.onPlus,
    required this.onChanged,
    this.hint,
    this.decimal = false,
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
        round(Icons.remove_rounded, tr('One less'), onMinus),
        const SizedBox(width: 6),
        SizedBox(
          width: 64,
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            keyboardType: decimal
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.number,
            inputFormatters: [
              decimal
                  ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                  : FilteringTextInputFormatter.digitsOnly,
            ],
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
        round(Icons.add_rounded, tr('One more'), onPlus),
      ],
    );
  }
}
