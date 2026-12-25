import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/data/app_files.dart';
import '../../core/l10n/l10n.dart';
import '../invoices/invoice_pdf.dart';
import '../product/domain/entities/product.dart';
import '../shop/domain/entities/shop.dart';
import '../shop/domain/receipt_extras.dart';
import 'catalogue.dart';

/// The whole photo as a small JPEG on white, or null when it can't be
/// read. Runs off the UI thread.
Uint8List? _smallPhoto(Uint8List photoBytes) {
  try {
    final photo = img.decodeImage(photoBytes);
    if (photo == null) return null;
    final whole = img.bakeOrientation(photo);
    final wide = whole.width >= whole.height;
    final small = img.copyResize(whole,
        width: wide ? 360 : null,
        height: wide ? null : 360,
        interpolation: img.Interpolation.average);
    // Cut-outs are see-through, which JPEG would turn black.
    final page = img.Image(width: small.width, height: small.height)
      ..clear(img.ColorRgb8(255, 255, 255));
    img.compositeImage(page, small);
    return img.encodeJpg(page, quality: 80);
  } catch (_) {
    return null;
  }
}

/// A catalogue to send: pages of A5, which can be read on a phone without
/// zooming and still print two to a sheet.
abstract final class CataloguePdf {
  static const _accent = PdfColor.fromInt(0xFF4F46E5);
  static const _accentSoft = PdfColor.fromInt(0xFFEEF2FF);
  static const _ink = PdfColor.fromInt(0xFF111827);
  static const _grey = PdfColor.fromInt(0xFF6B7280);
  static const _rule = PdfColor.fromInt(0xFFE5E7EB);

  static Future<Uint8List> build(
      List<Product> products, Shop shop, CatalogueOptions options,
      {DateTime? now}) async {
    final photos = <String, pw.MemoryImage>{};
    if (options.photos) {
      for (final p in products) {
        final path = p.imagePath;
        if (path == null || path.isEmpty || !AppFiles.exists(path)) continue;
        final bytes = await compute(_smallPhoto, await AppFiles.read(path));
        if (bytes != null) photos[p.id] = pw.MemoryImage(bytes);
      }
    }
    final groups = Catalogue.groups(products);
    final shopName =
        shop.name.trim().isEmpty ? tr('My shop') : shop.name.trim();
    final doc = pw.Document(title: shopName);
    final bold = pw.TextStyle(
        fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: _ink);

    doc.addPage(pw.MultiPage(
      theme: await InvoicePdf.theme(),
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(22),
      maxPages: 2000,
      header: (context) => context.pageNumber == 1
          ? _head(shopName, shop, options)
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Text(shopName,
                  style: const pw.TextStyle(fontSize: 9, color: _grey)),
            ),
      footer: (context) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              options.prices == CataloguePrices.none
                  ? DateFormat('d MMM y').format(now ?? DateTime.now())
                  : tr('Prices on {date}', {
                      'date':
                          DateFormat('d MMM y').format(now ?? DateTime.now())
                    }),
              style: const pw.TextStyle(fontSize: 8, color: _grey),
            ),
            pw.Text('${context.pageNumber} / ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 8, color: _grey)),
          ],
        ),
      ),
      build: (context) => [
        for (final g in groups) ...[
          if (Catalogue.heading(g, groups).isNotEmpty)
            pw.Container(
              margin: const pw.EdgeInsets.only(top: 4, bottom: 8),
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: pw.BoxDecoration(
                  color: _accentSoft, borderRadius: pw.BorderRadius.circular(5)),
              child: pw.Text(Catalogue.heading(g, groups),
                  style: pw.TextStyle(
                      fontSize: 11.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _accent)),
            ),
          if (options.photos)
            for (var i = 0; i < g.products.length; i += 2)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 10),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                        child: _card(g.products[i], photos, options, bold)),
                    pw.SizedBox(width: 10),
                    pw.Expanded(
                      child: i + 1 < g.products.length
                          ? _card(g.products[i + 1], photos, options, bold)
                          : pw.SizedBox(),
                    ),
                  ],
                ),
              )
          else
            for (final p in g.products) _line(p, options, bold),
          pw.SizedBox(height: 6),
        ],
      ],
    ));
    return doc.save();
  }

  static pw.Widget _head(String name, Shop shop, CatalogueOptions options) {
    const soft = PdfColor.fromInt(0xFFE0E7FF);
    final lines = [
      shop.addressLine1,
      shop.addressLine2,
      shop.phoneNumber.trim().isEmpty
          ? ''
          : tr('Order on {phone}', {'phone': shop.phoneNumber.trim()}),
      ...ReceiptExtras.lipaLines(shop),
    ].where((l) => l.trim().isNotEmpty);
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(bottom: 12),
      padding: const pw.EdgeInsets.all(16),
      decoration: pw.BoxDecoration(
          color: _accent, borderRadius: pw.BorderRadius.circular(8)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(name,
              style: pw.TextStyle(
                  fontSize: 19,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white)),
          pw.SizedBox(height: 3),
          for (final l in lines)
            pw.Text(l.trim(), style: const pw.TextStyle(fontSize: 9.5, color: soft)),
          if (options.note.trim().isNotEmpty) ...[
            pw.SizedBox(height: 7),
            pw.Text(options.note.trim(),
                style: pw.TextStyle(
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white)),
          ],
        ],
      ),
    );
  }

  static pw.Widget _price(Product p, CatalogueOptions options,
      {bool atEnd = false}) {
    final price = Catalogue.price(p, options.prices);
    final pack = Catalogue.packPrice(p, options.prices);
    return pw.Column(
      crossAxisAlignment: atEnd
          ? pw.CrossAxisAlignment.end
          : pw.CrossAxisAlignment.start,
      children: [
        if (price != null)
          pw.Text(price,
              style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: _accent)),
        if (pack != null)
          pw.Text(pack, style: const pw.TextStyle(fontSize: 8.5, color: _grey)),
        if (p.isOutOfStock)
          pw.Text(tr('Out of stock'),
              style: const pw.TextStyle(
                  fontSize: 8.5, color: PdfColor.fromInt(0xFFB91C1C))),
      ],
    );
  }

  static pw.Widget _card(Product p, Map<String, pw.MemoryImage> photos,
      CatalogueOptions options, pw.TextStyle bold) {
    final photo = photos[p.id];
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _rule, width: 0.8),
        borderRadius: pw.BorderRadius.circular(7),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            height: 118,
            width: double.infinity,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(
              color: photo == null ? _accentSoft : PdfColors.white,
              borderRadius:
                  const pw.BorderRadius.vertical(top: pw.Radius.circular(6)),
            ),
            child: photo == null
                ? pw.Text(
                    p.name.isEmpty
                        ? '?'
                        : String.fromCharCode(p.name.runes.first).toUpperCase(),
                    style: pw.TextStyle(
                        fontSize: 40,
                        fontWeight: pw.FontWeight.bold,
                        color: const PdfColor.fromInt(0xFFA5B4FC)))
                : pw.Image(photo, fit: pw.BoxFit.contain),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(9, 7, 9, 8),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(p.name, maxLines: 2, style: bold),
                pw.SizedBox(height: 2),
                _price(p, options),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _line(Product p, CatalogueOptions options, pw.TextStyle bold) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _rule, width: 0.6)),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(flex: 3, child: pw.Text(p.name, style: bold)),
            pw.SizedBox(width: 10),
            pw.Expanded(flex: 2, child: _price(p, options, atEnd: true)),
          ],
        ),
      );
}
