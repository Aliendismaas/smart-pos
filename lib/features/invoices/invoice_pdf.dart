import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../shop/domain/entities/shop.dart';
import '../shop/domain/receipt_extras.dart';
import 'domain/invoice.dart';
import '../../core/l10n/l10n.dart';
import '../../core/utils/qty.dart';

/// "Twelve thousand five hundred" for whole shillings.
String amountInWords(double amount) {
  if (L10n.isSwahili) return amountInSwahili(amount);
  const ones = [
    'zero',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
    'thirteen',
    'fourteen',
    'fifteen',
    'sixteen',
    'seventeen',
    'eighteen',
    'nineteen',
  ];
  const tens = [
    '',
    '',
    'twenty',
    'thirty',
    'forty',
    'fifty',
    'sixty',
    'seventy',
    'eighty',
    'ninety',
  ];
  String under1000(int n) {
    final parts = <String>[];
    if (n >= 100) {
      parts.add('${ones[n ~/ 100]} hundred');
      n %= 100;
    }
    if (n >= 20) {
      parts.add(
          n % 10 == 0 ? tens[n ~/ 10] : '${tens[n ~/ 10]}-${ones[n % 10]}');
    } else if (n > 0) {
      parts.add(ones[n]);
    }
    return parts.join(' ');
  }

  var n = amount.round();
  if (n == 0) return 'Zero';
  final parts = <String>[];
  for (final (size, name) in const [
    (1000000000, 'billion'),
    (1000000, 'million'),
    (1000, 'thousand'),
  ]) {
    if (n >= size) {
      parts.add('${under1000(n ~/ size)} $name');
      n %= size;
    }
  }
  if (n > 0) parts.add(under1000(n));
  final text = parts.join(' ');
  return text[0].toUpperCase() + text.substring(1);
}

/// [amount] in Swahili words, in lower case, as written on cheques:
/// 1,250,000 → "milioni moja, laki mbili na elfu hamsini".
String amountInSwahili(double amount) {
  const ones = [
    '',
    'moja',
    'mbili',
    'tatu',
    'nne',
    'tano',
    'sita',
    'saba',
    'nane',
    'tisa',
  ];
  const tens = [
    '',
    'kumi',
    'ishirini',
    'thelathini',
    'arobaini',
    'hamsini',
    'sitini',
    'sabini',
    'themanini',
    'tisini',
  ];
  String under100(int n) {
    final t = tens[n ~/ 10], o = ones[n % 10];
    if (t.isEmpty) return o;
    return o.isEmpty ? t : '$t na $o';
  }

  String under1000(int n) {
    if (n < 100) return under100(n);
    final rest = n % 100;
    final hundreds = 'mia ${ones[n ~/ 100]}';
    if (rest == 0) return hundreds;
    return rest < 10 ? '$hundreds na ${ones[rest]}' : '$hundreds ${under100(rest)}';
  }

  /// 1 to 999,999: laki for the hundred thousands, then elfu.
  String thousands(int n) {
    final lakh = n ~/ 100000, elfu = (n % 100000) ~/ 1000, rest = n % 1000;
    final parts = <String>[];
    if (lakh > 0) {
      parts.add(elfu > 0
          ? 'laki ${ones[lakh]} na elfu ${under100(elfu)}'
          : 'laki ${ones[lakh]}');
    } else if (elfu > 0) {
      parts.add('elfu ${under100(elfu)}');
    }
    if (rest > 0) parts.add(under1000(rest));
    return parts.join(', ');
  }

  var n = amount.round();
  if (n == 0) return 'sifuri';
  final parts = <String>[];
  for (final (size, name) in const [
    (1000000000, 'bilioni'),
    (1000000, 'milioni'),
  ]) {
    if (n >= size) {
      parts.add('$name ${thousands(n ~/ size)}');
      n %= size;
    }
  }
  if (n > 0) parts.add(thousands(n));
  return parts.join(', ');
}

/// An A4 invoice or estimate in one of three looks.
class InvoicePdf {
  static final NumberFormat _money = NumberFormat('#,##0.00');
  static final DateFormat _date = DateFormat('d MMM y');

  /// Replaced in tests, where the bundled fonts can't be loaded.
  static Future<pw.ThemeData> Function() theme = () async {
    final regular =
        pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Regular.ttf'));
    final bold =
        pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Bold.ttf'));
    return pw.ThemeData.withFont(base: regular, bold: bold);
  };

  static String fileName(Invoice invoice) =>
      '${invoice.kind.label}_${invoice.number}.pdf';

  /// [paid] is what has been paid so far (invoices only).
  static Future<Uint8List> build(Invoice invoice, Shop shop,
      {double paid = 0}) async {
    final doc = pw.Document(title: '${invoice.kind.label} ${invoice.number}');
    final accent = PdfColor.fromInt(invoice.color);
    // PDF fills ignore alpha, so tints are mixed with white by hand.
    PdfColor tint(double amount) => PdfColor(
          1 - (1 - accent.red) * amount,
          1 - (1 - accent.green) * amount,
          1 - (1 - accent.blue) * amount,
        );
    final light = tint(0.12);
    const grey = PdfColor.fromInt(0xFF6B7280);
    const ink = PdfColor.fromInt(0xFF111827);
    const rule = PdfColor.fromInt(0xFFE5E7EB);
    final t = invoice.template;
    final estimate = invoice.isEstimate;

    const small = pw.TextStyle(fontSize: 8.5, color: grey);
    const body = pw.TextStyle(fontSize: 9.5, color: ink);
    final bold =
        pw.TextStyle(fontSize: 9.5, color: ink, fontWeight: pw.FontWeight.bold);
    pw.TextStyle label(PdfColor c) => pw.TextStyle(
        fontSize: 8,
        color: c,
        fontWeight: pw.FontWeight.bold,
        letterSpacing: 1);

    final shopName = shop.name.trim().isEmpty ? tr('My shop') : shop.name.trim();
    final shopLines = [
      shop.addressLine1,
      shop.addressLine2,
      shop.phoneNumber.trim().isEmpty ? '' : tr('Tel: {phoneNumber}', {'phoneNumber': shop.phoneNumber.trim()}),
      ...ReceiptExtras.taxIds(shop),
    ].where((l) => l.trim().isNotEmpty).toList();
    final title = estimate ? tr('ESTIMATE') : tr('INVOICE');
    final due = invoice.dueDate;
    final facts = <(String, String)>[
      (estimate ? tr('Estimate no.') : tr('Invoice no.'), invoice.number),
      (tr('Date'), _date.format(invoice.date)),
      if (due != null) (estimate ? tr('Valid until') : tr('Due by'), _date.format(due)),
    ];

    // ── Header ──
    final onBand = t == InvoiceTemplate.modern;
    final headText = onBand ? PdfColors.white : ink;
    final headSoft = onBand ? tint(0.25) : grey;
    final header = pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(shopName,
                  style: pw.TextStyle(
                      fontSize: 17,
                      fontWeight: pw.FontWeight.bold,
                      color: headText)),
              pw.SizedBox(height: 4),
              for (final l in shopLines)
                pw.Text(l.trim(),
                    style: pw.TextStyle(fontSize: 8.5, color: headSoft)),
            ],
          ),
        ),
        pw.SizedBox(width: 20),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(title,
                style: pw.TextStyle(
                    fontSize: t == InvoiceTemplate.minimal ? 16 : 18,
                    letterSpacing: 2,
                    fontWeight: pw.FontWeight.bold,
                    color: onBand
                        ? PdfColors.white
                        : t == InvoiceTemplate.classic
                            ? accent
                            : grey)),
            pw.SizedBox(height: 6),
            for (final (k, v) in facts)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 1.5),
                child: pw.Row(
                  mainAxisSize: pw.MainAxisSize.min,
                  children: [
                    pw.Text('$k  ',
                        style: pw.TextStyle(fontSize: 8.5, color: headSoft)),
                    pw.Text(v,
                        style: pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                            color: headText)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
    final top = switch (t) {
      InvoiceTemplate.modern => pw.Container(
          padding: const pw.EdgeInsets.all(18),
          decoration: pw.BoxDecoration(
              color: accent, borderRadius: pw.BorderRadius.circular(6)),
          child: header),
      InvoiceTemplate.classic => pw.Column(children: [
          header,
          pw.SizedBox(height: 12),
          pw.Container(height: 2.5, color: accent),
        ]),
      InvoiceTemplate.minimal => pw.Column(children: [
          header,
          pw.SizedBox(height: 14),
          pw.Container(height: 0.6, color: rule),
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
      InvoiceTemplate.classic => light,
      InvoiceTemplate.minimal => null,
    };
    final headerInk = t == InvoiceTemplate.modern ? PdfColors.white : ink;
    pw.Widget cell(String text,
            {pw.TextStyle? style,
            pw.Alignment align = pw.Alignment.centerLeft}) =>
        pw.Container(
          alignment: align,
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: pw.Text(text, style: style ?? body),
        );
    final headStyle = pw.TextStyle(
        fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: headerInk);
    final table = pw.Table(
      columnWidths: const {
        0: pw.FixedColumnWidth(24),
        1: pw.FlexColumnWidth(5),
        2: pw.FlexColumnWidth(1.6),
        3: pw.FlexColumnWidth(2.2),
        4: pw.FlexColumnWidth(2.4),
      },
      border: t == InvoiceTemplate.classic
          ? pw.TableBorder.all(color: rule, width: 0.6)
          : const pw.TableBorder(
              horizontalInside: pw.BorderSide(color: rule, width: 0.6),
              bottom: pw.BorderSide(color: rule, width: 0.6),
            ),
      children: [
        pw.TableRow(
          decoration: headerFill == null
              ? const pw.BoxDecoration(
                  border:
                      pw.Border(bottom: pw.BorderSide(color: ink, width: 0.8)))
              : pw.BoxDecoration(color: headerFill),
          children: [
            cell('#', style: headStyle),
            cell(tr('Item'), style: headStyle),
            cell(tr('Qty'), style: headStyle, align: pw.Alignment.centerRight),
            cell(tr('Rate'), style: headStyle, align: pw.Alignment.centerRight),
            cell(tr('Amount'), style: headStyle, align: pw.Alignment.centerRight),
          ],
        ),
        for (var i = 0; i < invoice.lines.length; i++)
          pw.TableRow(children: [
            cell('${i + 1}', style: small),
            cell(invoice.lines[i].name),
            cell(_quantity(invoice.lines[i]), align: pw.Alignment.centerRight),
            cell(_money.format(invoice.lines[i].price),
                align: pw.Alignment.centerRight),
            cell(_money.format(invoice.lines[i].total),
                align: pw.Alignment.centerRight),
          ]),
      ],
    );

    // ── Totals ──
    final total = invoice.total;
    final balance = total - paid;
    pw.Widget sum(String k, String v, {bool strong = false, PdfColor? color}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
          child: pw.Row(children: [
            pw.Expanded(
                child: pw.Text(k,
                    style: strong
                        ? pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                            color: color ?? ink)
                        : small)),
            pw.Text(v,
                style: strong
                    ? pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: color ?? ink)
                    : body),
          ]),
        );
    final vat = shop.vatIn(total);
    final totals = pw.Column(children: [
      sum(tr('Items: {count} · Qty: {units}', {'count': invoice.lines.length, 'units': formatQty(invoice.units)}), ''),
      sum(tr('Subtotal'), _money.format(invoice.subtotal)),
      if (invoice.discount > 0)
        sum(tr('Discount'), '-${_money.format(invoice.discount)}'),
      pw.Container(
          height: 1.2,
          color: t == InvoiceTemplate.minimal ? ink : accent,
          margin: const pw.EdgeInsets.symmetric(vertical: 4)),
      sum(tr('TOTAL (TZS)'), _money.format(total), strong: true),
      if (vat > 0) sum(ReceiptExtras.vatLabel, _money.format(vat)),
      if (!estimate && paid > 0) sum(tr('Paid'), _money.format(paid)),
      if (!estimate && !invoice.isCancelled)
        sum(balance <= 0.5 ? tr('Paid in full') : tr('Balance due'),
            balance <= 0.5 ? '' : _money.format(balance),
            strong: true, color: balance <= 0.5 ? accent : ink),
    ]);

    final lipa = ReceiptExtras.lipaLines(shop);
    final left = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(tr('Amount in words'), style: label(accent)),
        pw.SizedBox(height: 3),
        pw.Text(tr('{total} Tanzanian shillings only', {'total': amountInWords(total)}),
            style: const pw.TextStyle(fontSize: 9, color: ink)),
        if (lipa.isNotEmpty && !estimate) ...[
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: rule, width: 0.8),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(tr('HOW TO PAY'), style: label(accent)),
                pw.SizedBox(height: 3),
                for (final l in lipa) pw.Text(l, style: body),
                pw.Text(tr('Name: {shopName}', {'shopName': shopName}), style: small),
              ],
            ),
          ),
        ],
      ],
    );

    doc.addPage(pw.MultiPage(
      theme: await theme(),
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 30),
      footer: (context) => pw.Row(children: [
        pw.Expanded(
          child: pw.Text(
              shop.footerText.trim().isEmpty
                  ? tr('Thank you for your business.')
                  : shop.footerText.trim(),
              style: small),
        ),
        pw.Text(
            tr('{number} · Page {pageNumber} of '
            '{count}', {'number': invoice.number, 'pageNumber': context.pageNumber, 'count': context.pagesCount}),
            style: small),
      ]),
      build: (context) => [
        top,
        pw.SizedBox(height: 18),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(estimate ? tr('QUOTE FOR') : tr('BILL TO'),
                      style:
                          label(t == InvoiceTemplate.minimal ? grey : accent)),
                  pw.SizedBox(height: 3),
                  if (billTo.isEmpty)
                    pw.Text(tr('Walk-in customer'), style: body)
                  else ...[
                    pw.Text(billTo.first, style: bold),
                    for (final l in billTo.skip(1)) pw.Text(l, style: body),
                  ],
                ],
              ),
            ),
            if (!estimate && invoice.isCancelled)
              _stamp(tr('CANCELLED'), const PdfColor.fromInt(0xFFDC2626))
            else if (!estimate && balance <= 0.5)
              _stamp(tr('PAID'), const PdfColor.fromInt(0xFF16A34A)),
          ],
        ),
        pw.SizedBox(height: 16),
        table,
        pw.SizedBox(height: 14),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(flex: 5, child: left),
            pw.SizedBox(width: 24),
            pw.Expanded(flex: 4, child: totals),
          ],
        ),
        if (invoice.notes.trim().isNotEmpty) ...[
          pw.SizedBox(height: 18),
          pw.Text(estimate ? tr('NOTES') : tr('TERMS & NOTES'),
              style: label(t == InvoiceTemplate.minimal ? grey : accent)),
          pw.SizedBox(height: 3),
          pw.Text(invoice.notes.trim(), style: body),
        ],
        if (estimate) ...[
          pw.SizedBox(height: 12),
          pw.Text(
              due == null
                  ? tr('This is an estimate, not a bill.')
                  : tr('This is an estimate, not a bill. Prices hold until '
                      '{date}.', {'date': _date.format(due)}),
              style: small),
        ],
        pw.SizedBox(height: 36),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.SizedBox(
            width: 180,
            child: pw.Column(children: [
              pw.Text(tr('For {shopName}', {'shopName': shopName}), style: small),
              pw.SizedBox(height: 30),
              pw.Container(height: 0.8, color: grey),
              pw.SizedBox(height: 3),
              pw.Text(tr('Authorised signature'), style: small),
            ]),
          ),
        ),
      ],
    ));
    return doc.save();
  }

  /// "3", or "2 Kg" when sold by a unit other than the piece.
  static String _quantity(InvoiceLine line) {
    final unit = line.unit.trim();
    final plain = unit.isEmpty || unit == 'Piece' || unit == 'pc';
    return plain
        ? formatQty(line.quantity)
        : '${formatQty(line.quantity)} ${unitLabel(unit)}';
  }

  static pw.Widget _stamp(String text, PdfColor color) => pw.Transform.rotate(
        angle: 0.12,
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: color, width: 2),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Text(text,
              style: pw.TextStyle(
                  fontSize: 16,
                  letterSpacing: 2,
                  fontWeight: pw.FontWeight.bold,
                  color: color)),
        ),
      );

  /// Opens the share sheet with the PDF.
  static Future<bool> share(Invoice invoice, Shop shop,
          {double paid = 0}) async =>
      Printing.sharePdf(
        bytes: await build(invoice, shop, paid: paid),
        filename: fileName(invoice),
      );

  /// Opens the phone's print screen (Wi-Fi or PDF printers).
  static Future<bool> print(Invoice invoice, Shop shop, {double paid = 0}) =>
      Printing.layoutPdf(
        name: fileName(invoice),
        format: PdfPageFormat.a4,
        onLayout: (_) => build(invoice, shop, paid: paid),
      );
}
