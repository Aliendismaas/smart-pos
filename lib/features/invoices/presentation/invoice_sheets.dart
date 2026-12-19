import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../product/presentation/widgets/product_thumb.dart';
import '../../sales/presentation/widgets/payment_style.dart';
import '../domain/invoice.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/utils/qty.dart';

InputDecoration invoiceField(BuildContext context, String label,
    {String? hint, String? prefix}) {
  final colors = PosColors.of(context);
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.field),
    borderSide: BorderSide(color: colors.border, width: 1.5),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixText: prefix,
    prefixStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary,
    ),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(color: colors.accent, width: 1.5),
    ),
  );
}

double? parseAmount(String text) {
  final clean = text.replaceAll(',', '').trim();
  return clean.isEmpty ? null : double.tryParse(clean);
}

String _plain(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

// ── Line ──────────────────────────────────────────────────────────────────

/// What the line sheet returns: the changed line, or a request to remove.
typedef LineEdit = ({InvoiceLine? line, bool remove});

/// Adds or changes a line. Custom lines (no product) can be renamed.
Future<LineEdit?> showInvoiceLineSheet(BuildContext context,
    {InvoiceLine? line}) {
  final isNew = line == null;
  return showAppSheet<LineEdit>(
    context: context,
    title: isNew ? tr('Custom item') : line.name,
    subtitle: isNew ? tr('A service, delivery or anything not in Products') : null,
    builder: (_) => _LineBody(line: line),
  );
}

class _LineBody extends StatefulWidget {
  final InvoiceLine? line;

  const _LineBody({this.line});

  @override
  State<_LineBody> createState() => _LineBodyState();
}

class _LineBodyState extends State<_LineBody> {
  late final _name = TextEditingController(text: widget.line?.name ?? '');
  late final _price = TextEditingController(
      text: widget.line == null ? '' : _plain(widget.line!.price));
  late final _quantity = TextEditingController(
      text: plainQty(widget.line?.quantity ?? 1));

  bool get _custom => widget.line?.isCustom ?? true;

  InvoiceLine? get _result {
    final name = _name.text.trim();
    final price = parseAmount(_price.text);
    final quantity = parseQty(_quantity.text);
    if (name.isEmpty || price == null || price < 0) return null;
    if (quantity == null || quantity <= 0) return null;
    final line = widget.line;
    return line == null
        ? InvoiceLine(name: name, price: price, quantity: quantity)
        : line.copyWith(name: name, price: price, quantity: quantity);
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = TextStyle(fontSize: 16, color: colors.textPrimary);
    final result = _result;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_custom) ...[
            TextField(
              key: const ValueKey('line-name'),
              controller: _name,
              autofocus: widget.line == null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              style: style,
              decoration: invoiceField(context, tr('Description'),
                  hint: tr('e.g. Delivery to Mbezi')),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const ValueKey('line-price'),
                  controller: _price,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  onChanged: (_) => setState(() {}),
                  style: style,
                  decoration: invoiceField(context, tr('Price'), prefix: 'TZS  '),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  key: const ValueKey('line-quantity'),
                  controller: _quantity,
                  autofocus: widget.line != null,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  onChanged: (_) => setState(() {}),
                  style: style,
                  decoration: invoiceField(context, tr('Quantity')),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            result == null ? ' ' : tr('Line total: {amount}', {'amount': formatTzs(result.total)}),
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.line != null) ...[
                Expanded(
                  child: AppButton(
                    label: tr('Remove'),
                    icon: Icons.delete_outline_rounded,
                    style: AppButtonStyle.dangerTonal,
                    onPressed: () =>
                        Navigator.of(context).pop((line: null, remove: true)),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: AppButton(
                  key: const ValueKey('line-save'),
                  label: widget.line == null ? tr('Add') : tr('Done'),
                  icon: Icons.check_rounded,
                  onPressed: result == null
                      ? null
                      : () => Navigator.of(context)
                          .pop((line: result, remove: false)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Product picker ────────────────────────────────────────────────────────

/// Picks a product from the shop's list.
Future<Product?> showInvoiceProductPicker(BuildContext context) {
  return showAppSheet<Product>(
    context: context,
    title: tr('Add product'),
    builder: (sheetContext) => BlocProvider.value(
      value: context.read<ProductBloc>(),
      child: const _ProductPickerBody(),
    ),
  );
}

class _ProductPickerBody extends StatefulWidget {
  const _ProductPickerBody();

  @override
  State<_ProductPickerBody> createState() => _ProductPickerBodyState();
}

class _ProductPickerBodyState extends State<_ProductPickerBody> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final all = context.select((ProductBloc b) => b.state.products);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final p in all)
        if (q.isEmpty ||
            p.name.toLowerCase().contains(q) ||
            p.barcode.contains(q))
          p,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AppSearchField(
            hint: tr('Search products'),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Flexible(
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    all.isEmpty ? tr('No products yet.') : tr('Nothing matches.'),
                    style: TextStyle(color: colors.textSecondary),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final p = shown[i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: ProductThumb(product: p, size: 40),
                      title: Text(p.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        p.trackStock
                            ? tr('{amount} · {stock} in stock', {'amount': formatTzs(p.price), 'stock': qtyWithUnit(p.stock, p.unit)})
                            : formatTzs(p.price),
                      ),
                      onTap: () => Navigator.of(context).pop(p),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ── Amount ────────────────────────────────────────────────────────────────

/// Asks for an amount in shillings (a discount or a payment).
Future<double?> showAmountSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  double? current,
  double? max,
  String? actionLabel,
}) {
  return showAppSheet<double>(
    context: context,
    title: title,
    subtitle: subtitle,
    builder: (_) =>
        _AmountBody(
        current: current, max: max, actionLabel: actionLabel ?? tr('Done')),
  );
}

class _AmountBody extends StatefulWidget {
  final double? current;
  final double? max;
  final String actionLabel;

  const _AmountBody({this.current, this.max, required this.actionLabel});

  @override
  State<_AmountBody> createState() => _AmountBodyState();
}

class _AmountBodyState extends State<_AmountBody> {
  late final _amount = TextEditingController(
      text: (widget.current ?? 0) > 0 ? _plain(widget.current!) : '');

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final value = parseAmount(_amount.text) ?? 0;
    final max = widget.max;
    final tooMuch = max != null && value > max;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('amount-field'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            onChanged: (_) => setState(() {}),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: invoiceField(context, tr('Amount'), prefix: 'TZS  '),
          ),
          if (tooMuch)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                tr('That\'s more than {amount}.', {'amount': formatTzs(max)}),
                style: TextStyle(fontSize: 13, color: colors.danger),
              ),
            ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('amount-save'),
            label: widget.actionLabel,
            icon: Icons.check_rounded,
            onPressed: tooMuch ? null : () => Navigator.of(context).pop(value),
          ),
        ],
      ),
    );
  }
}

// ── Notes ─────────────────────────────────────────────────────────────────

/// Terms or notes for the PDF, optionally kept for every new invoice.
Future<({String notes, bool keep})?> showNotesSheet(BuildContext context,
    {required String current}) {
  return showAppSheet<({String notes, bool keep})>(
    context: context,
    title: tr('Terms or notes'),
    subtitle: tr('e.g. payment terms, delivery details or a thank-you'),
    builder: (_) => _NotesBody(current: current),
  );
}

class _NotesBody extends StatefulWidget {
  final String current;

  const _NotesBody({required this.current});

  @override
  State<_NotesBody> createState() => _NotesBodyState();
}

class _NotesBodyState extends State<_NotesBody> {
  late final _notes = TextEditingController(text: widget.current);
  bool _keep = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('notes-field'),
            controller: _notes,
            autofocus: true,
            minLines: 4,
            maxLines: 8,
            maxLength: 600,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(fontSize: 16, color: colors.textPrimary),
            decoration: invoiceField(context, tr('Terms or notes'),
                hint: tr('Payment within 14 days. Goods once sold are not '
                    'taken back.')),
          ),
          CheckboxListTile(
            value: _keep,
            onChanged: (v) => setState(() => _keep = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(tr('Use on every new invoice')),
          ),
          const SizedBox(height: 4),
          AppButton(
            label: tr('Done'),
            icon: Icons.check_rounded,
            onPressed: () => Navigator.of(context)
                .pop((notes: _notes.text.trim(), keep: _keep)),
          ),
        ],
      ),
    );
  }
}

// ── Template ──────────────────────────────────────────────────────────────

/// Picks the PDF look and colour.
Future<({InvoiceTemplate template, int color})?> showTemplateSheet(
    BuildContext context,
    {required InvoiceTemplate template,
    required int color}) {
  return showAppSheet<({InvoiceTemplate template, int color})>(
    context: context,
    title: tr('Look'),
    subtitle: tr('Used for this PDF and new ones after it'),
    builder: (_) => _TemplateBody(template: template, color: color),
  );
}

class _TemplateBody extends StatefulWidget {
  final InvoiceTemplate template;
  final int color;

  const _TemplateBody({required this.template, required this.color});

  @override
  State<_TemplateBody> createState() => _TemplateBodyState();
}

class _TemplateBodyState extends State<_TemplateBody> {
  late InvoiceTemplate _template = widget.template;
  late int _color = widget.color;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final t in InvoiceTemplate.values) ...[
                if (t != InvoiceTemplate.values.first)
                  const SizedBox(width: 10),
                Expanded(
                  child: _TemplateCard(
                    template: t,
                    color: Color(_color),
                    selected: _template == t,
                    onTap: () => setState(() => _template = t),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          Text(
            tr('Colour'),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in invoiceColors)
                Semantics(
                  button: true,
                  selected: c == _color,
                  label: tr('Colour {substring}', {'substring': c.toRadixString(16).substring(2)}),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = c),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: c == _color ? colors.textPrimary : colors.card,
                          width: 3,
                        ),
                      ),
                      child: c == _color
                          ? const Icon(Icons.check_rounded,
                              color: Colors.white, size: 20)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          AppButton(
            label: tr('Done'),
            icon: Icons.check_rounded,
            onPressed: () =>
                Navigator.of(context).pop((template: _template, color: _color)),
          ),
        ],
      ),
    );
  }
}

/// A small drawing of a template, like a page thumbnail.
class _TemplateCard extends StatelessWidget {
  final InvoiceTemplate template;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _TemplateCard({
    required this.template,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget bar(double width, Color c, {double height = 4}) => Container(
          width: width,
          height: height,
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(2),
          ),
        );
    const grey = Color(0xFFD1D5DB);
    final dark = colors.textPrimary.withValues(alpha: 0.75);
    final page = Container(
      height: 112,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          switch (template) {
            InvoiceTemplate.modern => Container(
                height: 22,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Row(children: [
                  bar(20, Colors.white),
                  const Spacer(),
                  bar(12, Colors.white),
                ]),
              ),
            InvoiceTemplate.classic => Column(children: [
                Row(children: [bar(22, dark), const Spacer(), bar(12, color)]),
                bar(double.infinity, color, height: 2),
              ]),
            InvoiceTemplate.minimal => Column(children: [
                Row(children: [bar(22, dark), const Spacer(), bar(12, grey)]),
                bar(double.infinity, grey, height: 1),
              ]),
          },
          const SizedBox(height: 8),
          bar(double.infinity,
              template == InvoiceTemplate.modern ? color : grey,
              height: template == InvoiceTemplate.minimal ? 2 : 5),
          for (var i = 0; i < 3; i++)
            Row(children: [bar(30, grey), const Spacer(), bar(14, grey)]),
          const Spacer(),
          Align(
            alignment: Alignment.centerRight,
            child: bar(22, template == InvoiceTemplate.minimal ? dark : color),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: template.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.tile),
                border: Border.all(
                  color: selected ? AppTheme.primaryColor : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: page,
            ),
            const SizedBox(height: 6),
            Text(
              template.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: selected ? AppTheme.primaryColor : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Payment method chips ──────────────────────────────────────────────────

const invoicePayMethods = [
  ('Cash', 'Cash'),
  ('Mobile Money', 'Mobile money'),
  ('Card', 'Card'),
  ('Bank transfer', 'Bank'),
];

class PayMethodChips extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onChanged;

  const PayMethodChips(
      {super.key, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (value, label) in invoicePayMethods)
          ChoiceChip(
            key: ValueKey('pay-$value'),
            avatar: Icon(
              PaymentStyle.of(context, value).icon,
              size: 18,
              color: selected == value ? Colors.white : colors.textSecondary,
            ),
            label: Text(tr(label)),
            selected: selected == value,
            selectedColor: AppTheme.primaryColor,
            labelStyle: TextStyle(
              fontWeight: FontWeight.w600,
              color: selected == value ? Colors.white : colors.textPrimary,
            ),
            showCheckmark: false,
            onSelected: (_) => onChanged(value),
          ),
      ],
    );
  }
}

// ── Record payment ────────────────────────────────────────────────────────

/// Amount and method for a payment on an invoice.
Future<({double amount, String method})?> showInvoicePaymentSheet(
    BuildContext context,
    {required Invoice invoice,
    required double balance}) {
  return showAppSheet<({double amount, String method})>(
    context: context,
    title: tr('Record payment'),
    subtitle: tr('{number} · '
        '{amount} due', {'number': invoice.number, 'amount': formatTzs(balance).replaceAll(' ', ' ')}),
    builder: (_) => _PaymentBody(balance: balance),
  );
}

class _PaymentBody extends StatefulWidget {
  final double balance;

  const _PaymentBody({required this.balance});

  @override
  State<_PaymentBody> createState() => _PaymentBodyState();
}

class _PaymentBodyState extends State<_PaymentBody> {
  late final _amount = TextEditingController(text: _plain(widget.balance));
  String _method = 'Cash';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final value = parseAmount(_amount.text) ?? 0;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('payment-amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            onChanged: (_) => setState(() {}),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: invoiceField(context, tr('Amount paid'), prefix: 'TZS  '),
          ),
          if (value > widget.balance + 0.5)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                tr('That\'s more than is due. The extra is kept as credit.'),
                style: TextStyle(fontSize: 13, color: colors.warning),
              ),
            ),
          const SizedBox(height: 14),
          PayMethodChips(
            selected: _method,
            onChanged: (m) => setState(() => _method = m),
          ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('payment-save'),
            label: tr('Save payment'),
            icon: Icons.check_rounded,
            onPressed: value <= 0
                ? null
                : () =>
                    Navigator.of(context).pop((amount: value, method: _method)),
          ),
        ],
      ),
    );
  }
}
