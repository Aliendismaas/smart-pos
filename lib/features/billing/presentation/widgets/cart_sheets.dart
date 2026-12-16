import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/entities/held_cart.dart';
import '../bloc/billing_bloc.dart';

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
    title: current > 0 ? 'Edit discount' : 'Add discount',
    subtitle: 'Taken off the whole cart.',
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
              'Saves ${formatTzs(widget.subtotal * percent / 100)}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.success,
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: 'Apply discount',
            icon: Icons.check_rounded,
            onPressed: percent == null ? null : () => _apply(percent),
          ),
          if (widget.current > 0) ...[
            const SizedBox(height: 10),
            AppButton(
              label: 'Remove discount',
              style: AppButtonStyle.dangerTonal,
              onPressed: () => _apply(0),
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

/// Lets the cashier type a quantity instead of tapping + many times.
Future<int?> showQuantitySheet(
  BuildContext context, {
  required String productName,
  required int current,
}) {
  return showAppSheet<int>(
    context: context,
    title: 'Quantity',
    subtitle: productName,
    builder: (_) => _QuantityBody(current: current),
  );
}

class _QuantityBody extends StatefulWidget {
  final int current;

  const _QuantityBody({required this.current});

  @override
  State<_QuantityBody> createState() => _QuantityBodyState();
}

class _QuantityBodyState extends State<_QuantityBody> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.current}',
  )..selection =
      TextSelection(baseOffset: 0, extentOffset: '${widget.current}'.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? get _quantity {
    final value = int.tryParse(_controller.text.trim());
    return value == null || value < 1 ? null : value;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final quantity = _quantity;
    void submit() {
      if (quantity != null) Navigator.of(context).pop(quantity);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
              hint: 'How many?',
              icon: Icons.numbers_rounded,
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: 'Update quantity',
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
    title: 'Invoice QR code',
    subtitle: 'The customer can scan it to keep the details.',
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
    title: 'Clear the cart?',
    subtitle: lines == 1
        ? 'The item will be removed. This can\'t be undone.'
        : 'All $lines items will be removed. This can\'t be undone.',
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: AppButton(
              label: 'Keep',
              style: AppButtonStyle.secondary,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AppButton(
              label: 'Clear',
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
    title: 'Held sales',
    subtitle: 'Resume one to finish the sale.',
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
                      '$count ${count == 1 ? 'item' : 'items'} · '
                      'held at ${DateFormat('HH:mm').format(cart.heldAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Discard held sale',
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
              label: cartBusy ? 'Swap with current cart' : 'Resume sale',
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
