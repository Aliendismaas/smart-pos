import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/qty.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../billing/domain/entities/cart_item.dart';
import '../../billing/presentation/bloc/billing_bloc.dart';
import '../../billing/presentation/pages/checkout_page.dart';
import '../../loyalty/loyalty.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/widgets/product_thumb.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import '../desktop_sidebar.dart';

/// What the bill on the selling screen can ask the page to do.
abstract class BillActions {
  void pickCustomer();
  void removeCustomer();
  void editQuantity(CartItem item);
  void setQuantity(CartItem item, double quantity);
  void setPack(CartItem item, bool asPack);
  void editDiscount();
  void editCharge([int? index]);
  void usePoints(LoyaltyRules rules, int balance);
  void setPayment(String method);
  void setCash(double? amount);
  void charge();
  void clear();
  void printBill();
}

/// The right side of the selling screen: who is buying, the lines, the
/// total, how they pay and the Charge button.
class BillPanel extends StatelessWidget {
  final BillingState billing;
  final List<PayMethod> methods;
  final String payment;
  final TextEditingController cashController;
  final double? cash;
  final BillActions actions;

  const BillPanel({
    super.key,
    required this.billing,
    required this.methods,
    required this.payment,
    required this.cashController,
    required this.cash,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final items = billing.cartItems;
    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(left: BorderSide(color: colors.border)),
      ),
      child: LayoutBuilder(builder: (context, box) {
        // In a short window everything but Charge scrolls, so the lines
        // keep their room.
        final short = box.maxHeight < 620;
        final header = [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Current bill'),
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (items.isNotEmpty) ...[
                  _IconAction(
                    key: const ValueKey('bill-print'),
                    icon: AppIcons.printer,
                    tooltip: tr('Print'),
                    busy: billing.isPrinting,
                    onTap: actions.printBill,
                  ),
                  _IconAction(
                    key: const ValueKey('bill-clear'),
                    icon: AppIcons.delete,
                    tooltip: tr('Clear cart'),
                    danger: true,
                    onTap: billing.isSaving ? null : actions.clear,
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: _CustomerField(billing: billing, actions: actions),
          ),
        ];
        final lines = [
          for (final item in items)
            _BillLine(
              key: ValueKey('bill-line-${item.key}'),
              item: item,
              actions: actions,
            ),
          if (billing.customer != null)
            PointsTile(
              billing: billing,
              method: payment,
              onUse: actions.usePoints,
            ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _LinkButton(
                  key: const ValueKey('bill-discount'),
                  icon: AppIcons.percent,
                  label: billing.discountPercent > 0
                      ? tr('Discount')
                      : tr('Add discount'),
                  onTap: actions.editDiscount,
                ),
                _LinkButton(
                  key: const ValueKey('bill-charge-add'),
                  icon: AppIcons.add,
                  label: tr('Add charge'),
                  onTap: actions.editCharge,
                ),
              ],
            ),
          ],
        ];
        final summary = [
          _Amount(tr('Subtotal'), formatTzs(billing.subtotalAmount)),
          if (billing.discountAmount > 0)
            _Amount(
              tr('Discount'),
              '- ${formatTzs(billing.discountAmount)}',
              onTap: actions.editDiscount,
            ),
          if (billing.pointsDiscount > 0)
            _Amount(tr('Points'), '- ${formatTzs(billing.pointsDiscount)}'),
          for (final (i, c) in billing.charges.indexed)
            _Amount(c.name, formatTzs(c.amount),
                onTap: () => actions.editCharge(i)),
          const SizedBox(height: 6),
          _TotalRow(total: billing.totalAmount),
          const SizedBox(height: 12),
          _PayTiles(
              methods: methods, payment: payment, onPick: actions.setPayment),
          if (items.isNotEmpty && payment == 'Cash') ...[
            const SizedBox(height: 12),
            _CashRow(
              total: billing.totalAmount,
              controller: cashController,
              cash: cash,
              quick: box.maxHeight >= 700,
              onChanged: actions.setCash,
            ),
          ],
          if (items.isNotEmpty && payment == SaleTransaction.payLater) ...[
            const SizedBox(height: 12),
            CreditNote(customer: billing.customer, total: billing.totalAmount),
          ],
        ];
        final charge = _ChargeButton(
          total: billing.totalAmount,
          saving: billing.isSaving,
          onTap: items.isEmpty || billing.isSaving ? null : actions.charge,
        );
        final line = BorderSide(color: colors.border);

        if (short) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...header,
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  children: [
                    if (items.isEmpty) const _NoItems(compact: true),
                    ...lines,
                    const SizedBox(height: 8),
                    Divider(height: 1, color: colors.border),
                    const SizedBox(height: 12),
                    ...summary,
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                decoration: BoxDecoration(border: Border(top: line)),
                child: charge,
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...header,
            Expanded(
              child: items.isEmpty
                  ? const _NoItems()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      children: lines,
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              decoration: BoxDecoration(border: Border(top: line)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [...summary, const SizedBox(height: 12), charge],
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final double total;

  const _TotalRow({required this.total});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      children: [
        Text(
          tr('Total'),
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              formatTzs(total),
              key: const ValueKey('bill-total'),
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The ways to pay side by side, or in rows of three when the bill is
/// too narrow for their names.
class _PayTiles extends StatelessWidget {
  final List<PayMethod> methods;
  final String payment;
  final ValueChanged<String> onPick;

  const _PayTiles(
      {required this.methods, required this.payment, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final perRow = methods.isEmpty
          ? 1
          : box.maxWidth / methods.length >= 72
              ? methods.length
              : 3;
      final rows = <List<PayMethod>>[
        for (var i = 0; i < methods.length; i += perRow)
          methods.sublist(i, (i + perRow).clamp(0, methods.length)),
      ];
      return Column(
        children: [
          for (final (r, row) in rows.indexed) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < perRow; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: i < row.length
                        ? _PayTile(
                            method: row[i],
                            selected: row[i].value == payment,
                            onTap: () => onPick(row[i].value),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ],
        ],
      );
    });
  }
}

class _IconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool danger;
  final bool busy;

  const _IconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.danger = false,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: busy ? null : onTap,
      icon: busy
          ? const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon,
              size: 19, color: danger ? colors.danger : colors.textSecondary),
    );
  }
}

class _CustomerField extends StatelessWidget {
  final BillingState billing;
  final BillActions actions;

  const _CustomerField({required this.billing, required this.actions});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final c = billing.customer;
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        key: const ValueKey('bill-customer'),
        onTap: actions.pickCustomer,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              Icon(AppIcons.person,
                  size: 19,
                  color: c == null ? colors.textMuted : colors.accent),
              const SizedBox(width: 12),
              Expanded(
                child: c == null
                    ? Text(
                        tr('Walk-in customer · add name or phone'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 14, color: colors.textMuted),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (c.phone.isNotEmpty)
                            Text(
                              c.phone,
                              style: TextStyle(
                                  fontSize: 12.5, color: colors.textMuted),
                            ),
                        ],
                      ),
              ),
              if (c == null)
                Icon(AppIcons.addCustomer, size: 19, color: colors.accent)
              else
                IconButton(
                  key: const ValueKey('bill-customer-remove'),
                  tooltip: tr('Remove'),
                  visualDensity: VisualDensity.compact,
                  onPressed: actions.removeCustomer,
                  icon: Icon(AppIcons.close,
                      size: 17, color: colors.textSecondary),
                ),
              const SizedBox(width: 8),
              KeyHint('F6',
                  color: colors.textSecondary, background: colors.stepperBg),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoItems extends StatelessWidget {
  /// Inside a list: no room to fill.
  final bool compact;

  const _NoItems({this.compact = false});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          children: [
            Icon(AppIcons.scanCode, size: 26, color: colors.accent),
            const SizedBox(height: 8),
            Text(
              tr('No items yet'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: colors.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child:
                        Icon(AppIcons.scanCode, size: 28, color: colors.accent),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    tr('No items yet'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr('Scan a barcode or click a product.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BillLine extends StatelessWidget {
  final CartItem item;
  final BillActions actions;

  const _BillLine({super.key, required this.item, required this.actions});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final product = item.product;
    final each = item.unitName == Product.defaultUnit
        ? tr('{amount} each', {'amount': formatTzs(item.unitPrice)})
        : '${formatTzs(item.unitPrice)} / ${unitLabel(item.unitName)}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProductThumb(product: product, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      formatTzs(item.total),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              each,
                              if (item.wholesale && product.hasWholesale)
                                tr('Wholesale'),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5, color: colors.textMuted),
                          ),
                          if (product.hasPack)
                            InkWell(
                              key: ValueKey('bill-pack-${item.key}'),
                              onTap: () =>
                                  actions.setPack(item, !item.asPack),
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  item.asPack
                                      ? tr('Sell by {unit}',
                                          {'unit': unitLabel(product.unit)})
                                      : tr('Sell by {unit}', {
                                          'unit': tr('{pack} of {n}', {
                                            'pack': unitLabel(product.packName),
                                            'n': formatQty(product.packSize),
                                          })
                                        }),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.accent,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _Stepper(item: item, actions: actions),
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: tr('Remove item'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => actions.setQuantity(item, 0),
                      icon: Icon(AppIcons.close,
                          size: 16, color: colors.textMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  final CartItem item;
  final BillActions actions;

  const _Stepper({required this.item, required this.actions});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget button(IconData icon, String tip, VoidCallback? onTap, String key) =>
        Tooltip(
          message: tip,
          child: Material(
            key: ValueKey('$key-${item.key}'),
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: SizedBox.square(
                dimension: 30,
                child: Icon(icon,
                    size: 15,
                    color: onTap == null ? colors.textMuted : colors.textPrimary),
              ),
            ),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: colors.stepperBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(AppIcons.minus, tr('One less'),
              item.quantity > 1
                  ? () => actions.setQuantity(item, roundQty(item.quantity - 1))
                  : null,
              'bill-minus'),
          Tooltip(
            message: tr('Change quantity'),
            child: InkWell(
              key: ValueKey('bill-qty-${item.key}'),
              onTap: () => actions.editQuantity(item),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 30),
                child: Text(
                  formatQty(item.quantity),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          button(AppIcons.add, tr('One more'),
              () => actions.setQuantity(item, roundQty(item.quantity + 1)),
              'bill-plus'),
        ],
      ),
    );
  }
}

class _LinkButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _LinkButton(
      {super.key, required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: colors.accent,
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(icon, size: 16),
      // On the label, not the button style, so the app font stays.
      label: Text(label,
          style:
              const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
    );
  }
}

class _Amount extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;

  const _Amount(this.label, this.value, {this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: colors.textSecondary)),
          ),
          Text(value,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: colors.textPrimary)),
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

class _PayTile extends StatelessWidget {
  final PayMethod method;
  final bool selected;
  final VoidCallback onTap;

  const _PayTile(
      {required this.method, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final ink = selected ? colors.accent : colors.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        key: ValueKey('pay-${method.value}'),
        color: selected ? colors.accentSoft : colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.accent : colors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(method.icon, size: 19, color: ink),
                  const SizedBox(height: 5),
                  Text(
                    method.label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? colors.accent : colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cash received and the change, with the round notes above the total.
class _CashRow extends StatelessWidget {
  final double total;
  final TextEditingController controller;
  final double? cash;
  final bool quick;
  final ValueChanged<double?> onChanged;

  const _CashRow({
    required this.total,
    required this.controller,
    required this.cash,
    required this.quick,
    required this.onChanged,
  });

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
    final c = cash;
    final short = c != null && c < total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('bill-cash'),
                controller: controller,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                onChanged: (v) => onChanged(double.tryParse(v)),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.card,
                  labelText: tr('Cash received'),
                  prefixText: 'TZS  ',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.accent, width: 1.5),
                  ),
                ),
              ),
            ),
            if (c != null) ...[
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    short ? tr('Still to pay') : tr('Change to give'),
                    style: TextStyle(
                        fontSize: 12,
                        color: short ? colors.danger : colors.success),
                  ),
                  Text(
                    formatTzs((c - total).abs()),
                    key: const ValueKey('bill-change'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: short ? colors.danger : colors.success,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        if (quick) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (i, amount) in _suggestions().indexed)
                ChoiceChip(
                  label: Text(i == 0 ? tr('Exact') : formatAmount(amount)),
                  selected: c == amount,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c == amount ? Colors.white : colors.accent,
                  ),
                  selectedColor: colors.accent,
                  backgroundColor: colors.accentSoft,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  onSelected: (_) => _pick(amount),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ChargeButton extends StatelessWidget {
  final double total;
  final bool saving;
  final VoidCallback? onTap;

  const _ChargeButton(
      {required this.total, required this.saving, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final on = onTap != null;
    return Material(
      key: const ValueKey('bill-charge'),
      color: on ? colors.accent : colors.stepperBg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (saving)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.4, color: Colors.white),
                )
              else
                Flexible(
                  child: Text(
                    total > 0
                        ? tr('Charge {amount}', {'amount': formatTzs(total)})
                        : tr('Charge'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: on ? Colors.white : colors.textMuted,
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              KeyHint('F12',
                  color: on ? Colors.white : colors.textMuted,
                  background: on
                      ? Colors.white.withValues(alpha: 0.18)
                      : colors.card),
            ],
          ),
        ),
      ),
    );
  }
}
