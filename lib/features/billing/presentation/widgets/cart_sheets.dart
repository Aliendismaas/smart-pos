import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../product/domain/entities/product.dart' show roundMoney;
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../sales/domain/entities/sale_charge.dart';
import '../../domain/entities/held_cart.dart';
import '../bloc/billing_bloc.dart';
import '../../../../core/l10n/l10n.dart';

final NumberFormat _plain = NumberFormat('0.##');

InputDecoration _fieldDecoration(
  PosColors colors, {
  String? hint,
  String? suffix,
  IconData? icon,
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.field),
    borderSide: BorderSide.none,
  );
  return InputDecoration(
    hintText: hint,
    suffixText: suffix,
    filled: true,
    fillColor: colors.stepperBg,
    prefixIcon: icon == null ? null : Icon(icon, color: colors.textMuted),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(color: colors.accent, width: 1.5),
    ),
  );
}

// ── Discount ───────────────────────────────────────────────────────────────

/// Asks for a discount in percent. Returns the new percent (0 removes it),
/// or null when closed.
Future<double?> showDiscountSheet(
  BuildContext context, {
  required double current,
  required double subtotal,
}) {
  return showAppSheet<double>(
    context: context,
    title: current > 0 ? tr('Edit discount') : tr('Add discount'),
    subtitle: tr('Taken off the whole cart.'),
    builder: (_) => _DiscountBody(current: current, subtotal: subtotal),
  );
}

class _DiscountBody extends StatefulWidget {
  final double current;
  final double subtotal;

  const _DiscountBody({required this.current, required this.subtotal});

  @override
  State<_DiscountBody> createState() => _DiscountBodyState();
}

class _DiscountBodyState extends State<_DiscountBody> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current > 0 ? _plain.format(widget.current) : '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? get _percent {
    final value = double.tryParse(_controller.text.trim());
    if (value == null || value < 0 || value > 100) return null;
    return value;
  }

  void _apply(double percent) => Navigator.of(context).pop(percent);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final percent = _percent;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (percent != null) _apply(percent);
            },
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: _fieldDecoration(
              colors,
              hint: 'e.g. 10',
              suffix: '%',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in const [5, 10, 15, 20])
                _ChoiceChip(
                  label: '$p%',
                  selected: percent == p,
                  onTap: () => _apply(p.toDouble()),
                ),
            ],
          ),
          if (percent != null && percent > 0) ...[
            const SizedBox(height: 14),
            Text(
              tr('Saves {amount}', {'amount': formatTzs(widget.subtotal * percent / 100)}),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.success,
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: tr('Apply discount'),
            icon: Icons.check_rounded,
            onPressed: percent == null ? null : () => _apply(percent),
          ),
          if (widget.current > 0) ...[
            const SizedBox(height: 10),
            AppButton(
              label: tr('Remove discount'),
              style: AppButtonStyle.dangerTonal,
              onPressed: () => _apply(0),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Extra charge ───────────────────────────────────────────────────────────

/// What the charge sheet returns: the charge, or null to remove it.
class ChargeChoice {
  final SaleCharge? charge;
  const ChargeChoice(this.charge);
}

/// Asks for a charge on top of the items, such as delivery. Returns null
/// when closed.
Future<ChargeChoice?> showChargeSheet(BuildContext context,
    {SaleCharge? current}) {
  return showAppSheet<ChargeChoice>(
    context: context,
    title: current == null ? tr('Add a charge') : tr('Edit charge'),
    subtitle: tr('Added to the bill after any discount.'),
    builder: (_) => _ChargeBody(current: current),
  );
}

class _ChargeBody extends StatefulWidget {
  final SaleCharge? current;

  const _ChargeBody({this.current});

  @override
  State<_ChargeBody> createState() => _ChargeBodyState();
}

class _ChargeBodyState extends State<_ChargeBody> {
  late final _amount = TextEditingController(
      text: widget.current == null ? '' : plainQty(widget.current!.amount));
  late String _label = widget.current?.label ?? SaleCharge.common.first;
  late bool _other = !SaleCharge.common.contains(_label);
  late final _name = TextEditingController(text: _other ? _label : '');

  @override
  void dispose() {
    _amount.dispose();
    _name.dispose();
    super.dispose();
  }

  SaleCharge? get _charge {
    // "2,000" is two thousand here, so commas only group digits.
    final amount = double.tryParse(_amount.text.replaceAll(',', ''));
    final label = _other ? _name.text.trim() : _label;
    if (amount == null || amount <= 0 || label.isEmpty) return null;
    return SaleCharge(label, roundMoney(amount));
  }

  void _save() {
    final charge = _charge;
    if (charge != null) Navigator.of(context).pop(ChargeChoice(charge));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final strong = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in SaleCharge.common)
                _ChoiceChip(
                  key: ValueKey('charge-$c'),
                  label: trData(c),
                  selected: !_other && _label == c,
                  onTap: () => setState(() {
                    _other = false;
                    _label = c;
                  }),
                ),
              _ChoiceChip(
                key: const ValueKey('charge-other'),
                label: tr('Other'),
                selected: _other,
                onTap: () => setState(() => _other = true),
              ),
            ],
          ),
          if (_other) ...[
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('charge-name'),
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(30)],
              onChanged: (_) => setState(() {}),
              style: strong,
              decoration: _fieldDecoration(colors, hint: tr('What is it for?')),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('charge-amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              LengthLimitingTextInputFormatter(12),
            ],
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            style: strong,
            decoration: _fieldDecoration(colors,
                hint: tr('Amount'), suffix: 'TZS', icon: Icons.payments_outlined),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: widget.current == null ? tr('Add charge') : tr('Save'),
            icon: Icons.check_rounded,
            onPressed: _charge == null ? null : _save,
          ),
          if (widget.current != null) ...[
            const SizedBox(height: 10),
            AppButton(
              label: tr('Remove charge'),
              style: AppButtonStyle.dangerTonal,
              onPressed: () =>
                  Navigator.of(context).pop(const ChargeChoice(null)),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceChip({
    super.key,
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
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : colors.accent,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Quantity ───────────────────────────────────────────────────────────────

/// What the quantity sheet returns: the quantity, and the money typed
/// when the cashier sold by amount.
class QuantityChoice {
  final double quantity;
  final double? amount;
  const QuantityChoice(this.quantity, {this.amount});
}

/// Asks for an exact quantity. For things sold in parts (kg, litres) the
/// cashier can type the quantity or the amount of money the customer wants
/// ("TZS 2,000 of sugar"); [unitPrice] turns the amount into a quantity.
Future<QuantityChoice?> showQuantitySheet(
  BuildContext context, {
  required String productName,
  required double current,
  String unit = '',
  bool decimal = false,
  double unitPrice = 0,
}) {
  return showAppSheet<QuantityChoice>(
    context: context,
    title: tr('Quantity'),
    subtitle: productName,
    builder: (_) => _QuantityBody(
      current: current,
      unit: unit,
      decimal: decimal,
      unitPrice: unitPrice,
    ),
  );
}

class _QuantityBody extends StatefulWidget {
  final double current;
  final String unit;
  final bool decimal;
  final double unitPrice;

  const _QuantityBody({
    required this.current,
    required this.unit,
    required this.decimal,
    required this.unitPrice,
  });

  @override
  State<_QuantityBody> createState() => _QuantityBodyState();
}

class _QuantityBodyState extends State<_QuantityBody> {
  late final String _start = plainQty(widget.current);
  late final TextEditingController _controller = TextEditingController(
    text: _start,
  )..selection = TextSelection(baseOffset: 0, extentOffset: _start.length);

  /// Typing money instead of a quantity.
  bool _byAmount = false;

  bool get _canUseAmount => widget.decimal && widget.unitPrice > 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? get _quantity {
    final value = parseQty(_controller.text);
    if (value == null || value <= 0) return null;
    if (_byAmount) {
      final q = roundQty(value / widget.unitPrice);
      return q > 0 ? q : null;
    }
    // Whole numbers only for things sold by the piece.
    if (!widget.decimal && value != value.roundToDouble()) return null;
    return value;
  }

  void _setMode(bool byAmount) {
    if (_byAmount == byAmount) return;
    final q = _quantity;
    setState(() {
      _byAmount = byAmount;
      _controller.text = q == null
          ? ''
          : byAmount
              ? _plain.format(roundMoney(q * widget.unitPrice))
              : plainQty(q);
      _controller.selection = TextSelection(
          baseOffset: 0, extentOffset: _controller.text.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final quantity = _quantity;
    void submit() {
      if (quantity == null) return;
      Navigator.of(context).pop(QuantityChoice(
        quantity,
        amount: _byAmount ? parseQty(_controller.text) : null,
      ));
    }

    // Typed money is shown as typed; a typed quantity shows its price.
    final money = _byAmount
        ? parseQty(_controller.text) ?? 0
        : roundMoney((quantity ?? 0) * widget.unitPrice);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_canUseAmount) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ChoiceChip(
                  key: const ValueKey('qty-mode-quantity'),
                  label: tr('Quantity ({unit})', {'unit': unitLabel(widget.unit)}),
                  selected: !_byAmount,
                  onTap: () => _setMode(false),
                ),
                _ChoiceChip(
                  key: const ValueKey('qty-mode-amount'),
                  label: tr('Amount (TZS)'),
                  selected: _byAmount,
                  onTap: () => _setMode(true),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const ValueKey('qty-field'),
            controller: _controller,
            autofocus: true,
            keyboardType: widget.decimal || _byAmount
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.number,
            inputFormatters: [
              widget.decimal || _byAmount
                  ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                  : FilteringTextInputFormatter.digitsOnly,
            ],
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => submit(),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: _fieldDecoration(
              colors,
              hint: _byAmount ? tr('How much money?') : tr('How many?'),
              suffix: _byAmount
                  ? 'TZS'
                  : widget.unit.isEmpty || widget.unit == 'Piece'
                      ? null
                      : unitLabel(widget.unit),
              icon: _byAmount ? Icons.payments_outlined : Icons.numbers_rounded,
            ),
          ),
          if (widget.decimal && !_byAmount) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in const [0.25, 0.5, 0.75, 1.0, 1.5, 2.0])
                  _ChoiceChip(
                    label: switch (q) {
                      0.25 => '¼',
                      0.5 => '½',
                      0.75 => '¾',
                      _ => formatQty(q),
                    },
                    selected: quantity == q,
                    onTap: () => setState(() {
                      _controller.text = formatQty(q);
                      _controller.selection = TextSelection.collapsed(
                          offset: _controller.text.length);
                    }),
                  ),
              ],
            ),
          ],
          if (_canUseAmount && quantity != null) ...[
            const SizedBox(height: 14),
            Text(
              _byAmount
                  ? tr('= {quantity} for {amount}', {
                      'quantity': qtyWithUnit(quantity, widget.unit),
                      'amount': formatTzs(money),
                    })
                  : tr('= {amount}', {'amount': formatTzs(money)}),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: tr('Update quantity'),
            icon: Icons.check_rounded,
            onPressed: quantity == null ? null : submit,
          ),
        ],
      ),
    );
  }
}

// ── Invoice QR ─────────────────────────────────────────────────────────────

Future<void> showInvoiceQrSheet(BuildContext context, {required String data}) {
  return showAppSheet<void>(
    context: context,
    title: tr('Invoice QR code'),
    subtitle: tr('The customer can scan it to keep the details.'),
    builder: (_) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Center(
        child: Container(
          width: 220,
          height: 220,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            // QR codes need a light background to scan reliably.
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppTheme.borderLight),
          ),
          child: PrettyQrView.data(data: data),
        ),
      ),
    ),
  );
}

// ── Clear cart ─────────────────────────────────────────────────────────────

/// Returns true when the cashier confirms emptying the cart.
Future<bool> confirmClearCart(BuildContext context,
    {required int lines}) async {
  final result = await showAppSheet<bool>(
    context: context,
    title: tr('Clear the cart?'),
    subtitle: lines == 1
        ? tr('The item will be removed. This can\'t be undone.')
        : tr('All {lines} items will be removed. This can\'t be undone.', {'lines': lines}),
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: AppButton(
              label: tr('Keep'),
              style: AppButtonStyle.secondary,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AppButton(
              label: tr('Clear'),
              icon: Icons.delete_outline_rounded,
              style: AppButtonStyle.danger,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
          ),
        ],
      ),
    ),
  );
  return result ?? false;
}

// ── Held sales ─────────────────────────────────────────────────────────────

/// Lists the held sales. Returns true when one was resumed.
Future<bool> showHeldSalesSheet(BuildContext context) async {
  final bloc = context.read<BillingBloc>();
  final resumed = await showAppSheet<bool>(
    context: context,
    title: tr('Held sales'),
    subtitle: tr('Resume one to finish the sale.'),
    builder: (_) => BlocProvider.value(
      value: bloc,
      child: const _HeldSalesBody(),
    ),
  );
  return resumed ?? false;
}

class _HeldSalesBody extends StatelessWidget {
  const _HeldSalesBody();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BillingBloc, BillingState>(
      builder: (context, state) {
        final held = state.heldCarts.reversed.toList();
        return ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          itemCount: held.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) => _HeldSaleTile(
            cart: held[i],
            cartBusy: state.cartItems.isNotEmpty,
            onResume: () {
              context.read<BillingBloc>().add(ResumeHeldCartEvent(held[i].id));
              Navigator.of(context).pop(true);
            },
            onDiscard: () {
              context.read<BillingBloc>().add(DiscardHeldCartEvent(held[i].id));
              // Nothing left to show.
              if (held.length == 1) Navigator.of(context).pop(false);
            },
          ),
        );
      },
    );
  }
}

class _HeldSaleTile extends StatelessWidget {
  final HeldCart cart;
  final bool cartBusy;
  final VoidCallback onResume;
  final VoidCallback onDiscard;

  const _HeldSaleTile({
    required this.cart,
    required this.cartBusy,
    required this.onResume,
    required this.onDiscard,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final names = cart.items.map((i) => i.product.name).join(', ');
    final count = cart.itemCount;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
      decoration: BoxDecoration(
        color: colors.stepperBg,
        borderRadius: BorderRadius.circular(AppRadius.tile + 4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconChip(
                icon: Icons.pause_rounded,
                color: colors.warning,
                background: colors.warningSoft,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatTzs(cart.total),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trn(count, '{n} item · held at {time}',
                          '{n} items · held at {time}', {
                        'time': DateFormat('HH:mm').format(cart.heldAt)
                      }),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Discard held sale'),
                onPressed: onDiscard,
                icon:
                    Icon(Icons.delete_outline_rounded, color: colors.textMuted),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(52, 2, 8, 10),
            child: Text(
              names,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: colors.textPrimary),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AppButton(
              label: cartBusy ? tr('Swap with current cart') : tr('Resume sale'),
              icon: Icons.play_arrow_rounded,
              style: AppButtonStyle.tonal,
              height: 42,
              onPressed: onResume,
            ),
          ),
        ],
      ),
    );
  }
}
