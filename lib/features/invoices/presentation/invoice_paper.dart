import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/utils/qty.dart';
import '../../shop/domain/entities/shop.dart';
import '../../shop/domain/receipt_extras.dart';
import '../domain/invoice.dart';
import '../invoice_pdf.dart';

/// The invoice drawn on screen as an A4 page, laid out like the PDF
/// ([InvoicePdf]) so it can change as it is written. It is drawn at the
/// PDF's own size in points and scaled to fit.
class InvoicePaper extends StatelessWidget {
  final Invoice invoice;
  final Shop shop;
  final double paid;

  /// The page's shadow; off for small thumbnails.
  final bool shadow;

  const InvoicePaper({
    super.key,
    required this.invoice,
    required this.shop,
    this.paid = 0,
    this.shadow = true,
  });

  static const _width = 595.0;
  static const _height = 842.0;
  static final _money = NumberFormat('#,##0.00');
  static final _date = DateFormat('d MMM y');

  static const _grey = Color(0xFF6B7280);
  static const _ink = Color(0xFF111827);
  static const _rule = Color(0xFFE5E7EB);

  @override
  Widget build(BuildContext context) {
    // A long invoice makes a longer page rather than spilling over.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2),
        boxShadow: shadow
            ? const [
                BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 18,
                    offset: Offset(0, 6)),
              ]
            : null,
      ),
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: _width,
          child: IntrinsicHeight(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _height),
              child: MediaQuery.withNoTextScaling(
                child: DefaultTextStyle(
                  // The app's font (Inter), in ink on white in both themes.
                  style: TextStyle(
                      fontFamily:
                          Theme.of(context).textTheme.bodyMedium?.fontFamily,
                      fontSize: 9.5,
                      color: _ink,
                      height: 1.25),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(36, 36, 36, 30),
                    child: _page(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _page() {
    final accent = Color(invoice.color);
    Color tint(double amount) => Color.lerp(Colors.white, accent, amount)!;
    final t = invoice.template;
    final estimate = invoice.isEstimate;
    const small = TextStyle(fontSize: 8.5, color: _grey);
    const body = TextStyle(fontSize: 9.5, color: _ink);
    const bold =
        TextStyle(fontSize: 9.5, color: _ink, fontWeight: FontWeight.w700);
    TextStyle label(Color c) => TextStyle(
        fontSize: 8, color: c, fontWeight: FontWeight.w700, letterSpacing: 1);

    final shopName =
        shop.name.trim().isEmpty ? tr('My shop') : shop.name.trim();
    final shopLines = [
      shop.addressLine1,
      shop.addressLine2,
      shop.phoneNumber.trim().isEmpty
          ? ''
          : tr('Tel: {phoneNumber}', {'phoneNumber': shop.phoneNumber.trim()}),
      ...ReceiptExtras.taxIds(shop),
    ].where((l) => l.trim().isNotEmpty).toList();
    final due = invoice.dueDate;
    final facts = <(String, String)>[
      (estimate ? tr('Estimate no.') : tr('Invoice no.'), invoice.number),
      (tr('Date'), _date.format(invoice.date)),
      if (due != null)
        (estimate ? tr('Valid until') : tr('Due by'), _date.format(due)),
    ];

    // ── Header ──
    final onBand = t == InvoiceTemplate.modern;
    final headText = onBand ? Colors.white : _ink;
    final headSoft = onBand ? tint(0.25) : _grey;
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(shopName,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: headText)),
              const SizedBox(height: 4),
              for (final l in shopLines)
                Text(l.trim(),
                    style: TextStyle(fontSize: 8.5, color: headSoft)),
            ],
          ),
        ),
        const SizedBox(width: 20),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(estimate ? tr('ESTIMATE') : tr('INVOICE'),
                style: TextStyle(
                    fontSize: t == InvoiceTemplate.minimal ? 16 : 18,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w700,
                    color: onBand
                        ? Colors.white
                        : t == InvoiceTemplate.classic
                            ? accent
                            : _grey)),
            const SizedBox(height: 6),
            for (final (k, v) in facts)
              Padding(
                padding: const EdgeInsets.only(top: 1.5),
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                      text: '$k  ',
                      style: TextStyle(fontSize: 8.5, color: headSoft)),
                  TextSpan(
                      text: v,
                      style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: headText)),
                ])),
              ),
          ],
        ),
      ],
    );
    final top = switch (t) {
      InvoiceTemplate.modern => Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
              color: accent, borderRadius: BorderRadius.circular(6)),
          child: header),
      InvoiceTemplate.classic => Column(children: [
          header,
          const SizedBox(height: 12),
          Container(height: 2.5, color: accent),
        ]),
      InvoiceTemplate.minimal => Column(children: [
          header,
          const SizedBox(height: 14),
          Container(height: 0.6, color: _rule),
        ]),
    };

    // ── Bill to ──
    final billTo = [
      invoice.customerName,
      invoice.customerPhone,
      ...invoice.billToAddress.split('\n'),
    ].where((l) => l.trim().isNotEmpty).toList();

    // ── Items ──
    final headerFill = switch (t) {
      InvoiceTemplate.modern => accent,
      InvoiceTemplate.classic => tint(0.12),
      InvoiceTemplate.minimal => null,
    };
    final headStyle = TextStyle(
        fontSize: 8.5,
        fontWeight: FontWeight.w700,
        color: t == InvoiceTemplate.modern ? Colors.white : _ink);
    Widget cell(String text,
            {TextStyle? style, Alignment align = Alignment.centerLeft}) =>
        Container(
          alignment: align,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Text(text, style: style ?? body),
        );
    final table = Table(
      columnWidths: const {
        0: FixedColumnWidth(24),
        1: FlexColumnWidth(5),
        2: FlexColumnWidth(1.6),
        3: FlexColumnWidth(2.2),
        4: FlexColumnWidth(2.4),
      },
      border: t == InvoiceTemplate.classic
          ? TableBorder.all(color: _rule, width: 0.6)
          : const TableBorder(
              horizontalInside: BorderSide(color: _rule, width: 0.6),
              bottom: BorderSide(color: _rule, width: 0.6),
            ),
      children: [
        TableRow(
          decoration: headerFill == null
              ? const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _ink, width: 0.8)))
              : BoxDecoration(color: headerFill),
          children: [
            cell('#', style: headStyle),
            cell(tr('Item'), style: headStyle),
            cell(tr('Qty'), style: headStyle, align: Alignment.centerRight),
            cell(tr('Rate'), style: headStyle, align: Alignment.centerRight),
            cell(tr('Amount'), style: headStyle, align: Alignment.centerRight),
          ],
        ),
        for (var i = 0; i < invoice.lines.length; i++)
          TableRow(children: [
            cell('${i + 1}', style: small),
            cell(invoice.lines[i].name),
            cell(_quantity(invoice.lines[i]), align: Alignment.centerRight),
            cell(_money.format(invoice.lines[i].price),
                align: Alignment.centerRight),
            cell(_money.format(invoice.lines[i].total),
                align: Alignment.centerRight),
          ]),
      ],
    );

    // ── Totals ──
    final total = invoice.total;
    final balance = total - paid;
    Widget sum(String k, String v, {bool strong = false, Color? color}) {
      final style = strong
          ? TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700, color: color ?? _ink)
          : null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(children: [
          Expanded(child: Text(k, style: style ?? small)),
          Text(v, style: style ?? body),
        ]),
      );
    }

    final vat = shop.vatIn(total);
    final totals = Column(children: [
      sum(
          tr('Items: {count} · Qty: {units}', {
            'count': invoice.lines.length,
            'units': formatQty(invoice.units)
          }),
          ''),
      sum(tr('Subtotal'), _money.format(invoice.subtotal)),
      if (invoice.discount > 0)
        sum(tr('Discount'), '-${_money.format(invoice.discount)}'),
      Container(
          height: 1.2,
          color: t == InvoiceTemplate.minimal ? _ink : accent,
          margin: const EdgeInsets.symmetric(vertical: 4)),
      sum(tr('TOTAL (TZS)'), _money.format(total), strong: true),
      if (vat > 0) sum(ReceiptExtras.vatLabel, _money.format(vat)),
      if (!estimate && paid > 0) sum(tr('Paid'), _money.format(paid)),
      if (!estimate && !invoice.isCancelled && invoice.lines.isNotEmpty)
        sum(balance <= 0.5 ? tr('Paid in full') : tr('Balance due'),
            balance <= 0.5 ? '' : _money.format(balance),
            strong: true, color: balance <= 0.5 ? accent : _ink),
    ]);

    final lipa = ReceiptExtras.lipaLines(shop);
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('Amount in words'), style: label(accent)),
        const SizedBox(height: 3),
        Text(
            tr('{total} Tanzanian shillings only',
                {'total': amountInWords(total)}),
            style: const TextStyle(fontSize: 9, color: _ink)),
        if (lipa.isNotEmpty && !estimate) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(color: _rule, width: 0.8),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('HOW TO PAY'), style: label(accent)),
                const SizedBox(height: 3),
                for (final l in lipa) Text(l, style: body),
                Text(tr('Name: {shopName}', {'shopName': shopName}),
                    style: small),
              ],
            ),
          ),
        ],
      ],
    );

    final stamp = !estimate && invoice.isCancelled
        ? _stamp(tr('CANCELLED'), const Color(0xFFDC2626))
        : !estimate && balance <= 0.5 && invoice.lines.isNotEmpty
            ? _stamp(tr('PAID'), const Color(0xFF16A34A))
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        top,
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(estimate ? tr('QUOTE FOR') : tr('BILL TO'),
                      style: label(
                          t == InvoiceTemplate.minimal ? _grey : accent)),
                  const SizedBox(height: 3),
                  if (billTo.isEmpty)
                    Text(tr('Walk-in customer'), style: body)
                  else ...[
                    Text(billTo.first, style: bold),
                    for (final l in billTo.skip(1)) Text(l, style: body),
                  ],
                ],
              ),
            ),
            if (stamp != null) stamp,
          ],
        ),
        const SizedBox(height: 16),
        table,
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 5, child: left),
            const SizedBox(width: 24),
            Expanded(flex: 4, child: totals),
          ],
        ),
        if (invoice.notes.trim().isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(estimate ? tr('NOTES') : tr('TERMS & NOTES'),
              style: label(t == InvoiceTemplate.minimal ? _grey : accent)),
          const SizedBox(height: 3),
          Text(invoice.notes.trim(), style: body),
        ],
        if (estimate) ...[
          const SizedBox(height: 12),
          Text(
              due == null
                  ? tr('This is an estimate, not a bill.')
                  : tr(
                      'This is an estimate, not a bill. Prices hold until '
                      '{date}.',
                      {'date': _date.format(due)}),
              style: small),
        ],
        const SizedBox(height: 36),
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 180,
            child: Column(children: [
              Text(tr('For {shopName}', {'shopName': shopName}), style: small),
              const SizedBox(height: 30),
              Container(height: 0.8, color: _grey),
              const SizedBox(height: 3),
              Text(tr('Authorised signature'), style: small),
            ]),
          ),
        ),
        const Spacer(),
        const SizedBox(height: 24),
        Row(children: [
          Expanded(
            child: Text(
                shop.footerText.trim().isEmpty
                    ? tr('Thank you for your business.')
                    : shop.footerText.trim(),
                style: small),
          ),
          Text(
              tr('{number} · Page {pageNumber} of {count}', {
                'number': invoice.number,
                'pageNumber': 1,
                'count': 1,
              }),
              style: small),
        ]),
      ],
    );
  }

  static String _quantity(InvoiceLine line) {
    final unit = line.unit.trim();
    final plain = unit.isEmpty || unit == 'Piece' || unit == 'pc';
    return plain
        ? formatQty(line.quantity)
        : '${formatQty(line.quantity)} ${unitLabel(unit)}';
  }

  static Widget _stamp(String text, Color color) => Transform.rotate(
        angle: 0.12,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 2),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(text,
              style: TextStyle(
                  fontSize: 16,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w700,
                  color: color)),
        ),
      );
}
