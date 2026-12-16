import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../features/shop/domain/entities/shop.dart';
import '../../features/shop/domain/receipt_extras.dart';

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

    final shopName = shop.name.trim().isEmpty ? 'Receipt' : shop.name.trim();
    final doc = pw.Document(title: 'Receipt ${sale.receiptNumber}');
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
            pw.Text(
              shopName,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            for (final line in [
              shop.addressLine1,
              shop.addressLine2,
              shop.phoneNumber,
              ...ReceiptExtras.taxIds(shop),
            ])
              if (line.trim().isNotEmpty)
                pw.Text(line.trim(),
                    textAlign: pw.TextAlign.center, style: small),
            pw.SizedBox(height: 6),
            pw.Text(
              'Receipt #${sale.receiptNumber}',
              textAlign: pw.TextAlign.center,
              style: strong,
            ),
            pw.Text(
              DateFormat('d MMM y, HH:mm').format(sale.dateTime),
              textAlign: pw.TextAlign.center,
              style: small,
            ),
            divider(),
            for (final item in sale.items) ...[
              pw.Text(item.productName, style: normal),
              row(
                '  ${item.quantity} x ${_money.format(item.price)}',
                _money.format(item.total),
                style: small,
              ),
              pw.SizedBox(height: 3),
            ],
            divider(),
            if (sale.discountAmount > 0) ...[
              row('Subtotal', _money.format(sale.subtotal)),
              row('Discount', '-${_money.format(sale.discountAmount)}'),
              pw.SizedBox(height: 2),
            ],
            row(
              'TOTAL (TZS)',
              _money.format(sale.totalAmount),
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
            if ((sale.customerName ?? '').isNotEmpty)
              row('Customer', sale.customerName!, style: small),
            if ((sale.servedByName ?? '').isNotEmpty)
              row('Served by', sale.servedByName!, style: small),
            if (sale.isPayLater)
              row('Payment', 'On credit (not paid)', style: small)
            else if (sale.paymentMethod.trim().isNotEmpty)
              row('Paid by', sale.paymentMethod, style: small),
            if (shop.vatIn(sale.totalAmount) > 0)
              row(ReceiptExtras.vatLabel,
                  _money.format(shop.vatIn(sale.totalAmount)),
                  style: small),
            if (ReceiptExtras.lipaLines(shop).isNotEmpty) ...[
              pw.SizedBox(height: 8),
              for (final line in ReceiptExtras.lipaLines(shop))
                pw.Text(line, textAlign: pw.TextAlign.center, style: small),
            ],
            if (shop.footerText.trim().isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                shop.footerText.trim(),
                textAlign: pw.TextAlign.center,
                style: small,
              ),
            ],
          ],
        ),
      ),
    );
    return doc.save();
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
