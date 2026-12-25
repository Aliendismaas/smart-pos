import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../features/shop/domain/entities/shop.dart';
import '../../features/shop/domain/receipt_extras.dart';
import '../../core/l10n/l10n.dart';
import 'receipt_doc.dart';

/// A till-roll style PDF of one sale, for sending to a customer on
/// WhatsApp, email and so on.
class ReceiptPdfService {
  static final NumberFormat _money = NumberFormat('#,##0.##');

  Future<Uint8List> build(SaleTransaction sale, Shop shop) async {
    final regular =
        pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Regular.ttf'));
    final bold =
        pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Bold.ttf'));
    final theme = pw.ThemeData.withFont(base: regular, bold: bold);

    const grey = PdfColor.fromInt(0xFF6B7280);
    const small = pw.TextStyle(fontSize: 8, color: grey);
    const normal = pw.TextStyle(fontSize: 9);
    final strong = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);

    pw.Widget row(String left, String right, {pw.TextStyle? style}) => pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: pw.Text(left, style: style ?? normal)),
            pw.SizedBox(width: 8),
            pw.Text(right, style: style ?? normal),
          ],
        );

    pw.Widget divider() => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 6),
          child: pw.Divider(height: 1, thickness: 0.5, color: grey),
        );

    final receipt = ReceiptDoc.of(sale, shop);
    final isBold = receipt.layout == ReceiptLayout.bold;
    final compact = receipt.layout == ReceiptLayout.compact;
    // The bold layout's heading and total sit on dark panels.
    const ink = PdfColor.fromInt(0xFF1F2937);
    final onPanel = isBold ? PdfColors.white : PdfColors.black;
    final onPanelSmall = isBold
        ? const pw.TextStyle(fontSize: 8, color: PdfColors.grey300)
        : small;

    pw.Widget panel(pw.Widget child) => isBold
        ? pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: const pw.BoxDecoration(
              color: ink,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: child,
          )
        : child;

    pw.Widget centered(String text, pw.TextStyle style) =>
        pw.Text(text, textAlign: pw.TextAlign.center, style: style);

    final doc = pw.Document(title: tr('Receipt {receiptNumber}', {'receiptNumber': sale.receiptNumber}));
    doc.addPage(
      pw.Page(
        theme: theme,
        pageFormat: PdfPageFormat.roll80.copyWith(
          marginLeft: 5 * PdfPageFormat.mm,
          marginRight: 5 * PdfPageFormat.mm,
          marginTop: 6 * PdfPageFormat.mm,
          marginBottom: 6 * PdfPageFormat.mm,
        ),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            panel(pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                centered(
                  receipt.shopName,
                  pw.TextStyle(
                    fontSize: compact ? 11 : 13,
                    fontWeight: pw.FontWeight.bold,
                    color: onPanel,
                  ),
                ),
                for (final line in receipt.heading)
                  centered(line, onPanelSmall),
              ],
            )),
            pw.SizedBox(height: compact ? 3 : 6),
            if (receipt.isRefund)
              centered(
                tr('REFUND'),
                pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
              ),
            if (receipt.numberLine != null)
              centered(receipt.numberLine!, strong),
            if (receipt.returnLine != null)
              centered(receipt.returnLine!, small),
            centered(
                DateFormat('d MMM y, HH:mm').format(receipt.date), small),
            divider(),
            for (final item in receipt.items)
              if (compact)
                row('${item.quantity} x ${item.name}',
                    _money.format(item.total),
                    style: small.copyWith(color: PdfColors.black))
              else ...[
                pw.Text(item.name, style: isBold ? strong : normal),
                row(
                  '  ${item.quantity} x ${_money.format(item.price)}',
                  _money.format(item.total),
                  style: small,
                ),
                pw.SizedBox(height: 3),
              ],
            divider(),
            if (receipt.hasBreakdown) ...[
              row(tr('Subtotal'), _money.format(receipt.subtotal)),
              if (receipt.discount > 0)
                row(tr('Discount'), '-${_money.format(receipt.discount)}'),
              if (receipt.pointsValue > 0)
                row(receipt.pointsLabel,
                    '-${_money.format(receipt.pointsValue)}'),
              for (final c in receipt.charges)
                row(c.name, _money.format(c.amount)),
              pw.SizedBox(height: isBold ? 6 : 2),
            ],
            panel(row(
              receipt.totalLabel,
              _money.format(receipt.total),
              style: pw.TextStyle(
                fontSize: isBold ? 14 : 11,
                fontWeight: pw.FontWeight.bold,
                color: onPanel,
              ),
            )),
            if (isBold) pw.SizedBox(height: 6),
            for (final (label, value) in receipt.details)
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(label, style: small),
                  pw.SizedBox(width: 8),
                  pw.Expanded(
                    child: pw.Text(value,
                        textAlign: pw.TextAlign.right, style: small),
                  ),
                ],
              ),
            if (receipt.vat > 0)
              row(ReceiptExtras.vatLabel, _money.format(receipt.vat),
                  style: small),
            if (receipt.lipa.isNotEmpty) ...[
              pw.SizedBox(height: compact ? 4 : 8),
              for (final line in receipt.lipa) centered(line, small),
            ],
            if (receipt.footer.isNotEmpty) ...[
              pw.SizedBox(height: compact ? 4 : 10),
              centered(receipt.footer, small),
            ],
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// Opens the print window with the receipt: how a browser prints.
  Future<bool> print(SaleTransaction sale, Shop shop) async {
    final bytes = await build(sale, shop);
    return Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'receipt_${sale.receiptNumber}',
      format: PdfPageFormat.roll80,
    );
  }

  /// Opens the share sheet with the receipt PDF.
  Future<bool> share(SaleTransaction sale, Shop shop) async {
    final bytes = await build(sale, shop);
    return Printing.sharePdf(
      bytes: bytes,
      filename: 'receipt_${sale.receiptNumber}.pdf',
    );
  }
}
