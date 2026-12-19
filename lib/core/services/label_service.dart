import 'dart:math' as math;
import 'dart:typed_data';

import 'package:barcode/barcode.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../utils/barcode_generator.dart';
import '../utils/printer_helper.dart';
import '../../core/l10n/l10n.dart';

/// One product to print, and how many copies of its label.
class LabelRequest {
  final String name;
  final String barcode;
  final double price;
  final int copies;

  const LabelRequest({
    required this.name,
    required this.barcode,
    required this.price,
    this.copies = 1,
  });
}

/// A4 PDF layouts.
enum LabelSheetLayout {
  /// Small stickers to put on items (3 × 8 per A4 page).
  stickers(columns: 3, rows: 8, titleEn: 'Sticker sheet'),

  /// Large codes for a laminated sheet kept at the till (2 × 5 per page).
  counter(columns: 2, rows: 5, titleEn: 'Counter sheet');

  const LabelSheetLayout({
    required this.columns,
    required this.rows,
    required this.titleEn,
  });

  final int columns;
  final int rows;
  final String titleEn;

  String get title => tr(titleEn);
}

class LabelService {
  static final NumberFormat _money = NumberFormat('#,##0');

  static String formatPrice(double price) => 'TZS ${_money.format(price)}';

  /// EAN-13 for valid 13-digit codes (incl. generated ones), Code 128 for
  /// anything else a user may have typed in.
  static Barcode symbologyFor(String code) =>
      BarcodeGenerator.isValidEan13(code) ? Barcode.ean13() : Barcode.code128();

  // ── PDF ──────────────────────────────────────────────────────────────────

  Future<Uint8List> buildPdf(
    List<LabelRequest> requests, {
    required LabelSheetLayout layout,
    required bool showPrice,
  }) {
    final labels = _expand(requests);
    final doc = pw.Document(title: tr('Product labels'));

    const format = PdfPageFormat.a4;
    const margin = 10 * PdfPageFormat.mm;
    final cellWidth = (format.width - 2 * margin) / layout.columns;
    final cellHeight = (format.height - 2 * margin) / layout.rows;
    final perPage = layout.columns * layout.rows;

    for (var start = 0; start < labels.length; start += perPage) {
      final page =
          labels.sublist(start, math.min(start + perPage, labels.length));
      doc.addPage(
        pw.Page(
          pageFormat: format,
          margin: const pw.EdgeInsets.all(margin),
          build: (_) => pw.Column(
            children: [
              for (var row = 0; row < layout.rows; row++)
                pw.Row(
                  children: [
                    for (var col = 0; col < layout.columns; col++)
                      _pdfCell(
                        row * layout.columns + col < page.length
                            ? page[row * layout.columns + col]
                            : null,
                        width: cellWidth,
                        height: cellHeight,
                        large: layout == LabelSheetLayout.counter,
                        showPrice: showPrice,
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }

  pw.Widget _pdfCell(
    LabelRequest? label, {
    required double width,
    required double height,
    required bool large,
    required bool showPrice,
  }) {
    if (label == null) return pw.SizedBox(width: width, height: height);

    final padding = large ? 10.0 : 5.0;
    final barcodeWidth = math.min(
      width - 2 * padding,
      (large ? 70 : 45) * PdfPageFormat.mm,
    );

    return pw.Container(
      width: width,
      height: height,
      padding: pw.EdgeInsets.all(padding),
      // Light cut guide, useful when printing on plain paper.
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
      ),
      child: pw.Column(
        children: [
          pw.Text(
            _latin1(_truncate(label.name, large ? 28 : 26)),
            maxLines: 1,
            style: pw.TextStyle(
              fontSize: large ? 14 : 8,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (showPrice)
            pw.Text(
              formatPrice(label.price),
              style: pw.TextStyle(fontSize: large ? 12 : 8),
            ),
          pw.SizedBox(height: large ? 6 : 2),
          pw.Expanded(
            child: pw.BarcodeWidget(
              data: label.barcode,
              barcode: symbologyFor(label.barcode),
              width: barcodeWidth,
              textStyle: pw.TextStyle(fontSize: large ? 10 : 7),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the system print dialog (which also offers "Save as PDF").
  Future<bool> printPdf(Uint8List bytes) => Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'Product labels',
      );

  /// Opens the share sheet (WhatsApp, email, Drive…).
  Future<bool> sharePdf(Uint8List bytes) => Printing.sharePdf(
        bytes: bytes,
        filename:
            'labels_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf',
      );

  // ── Bluetooth thermal printer (ESC/POS) ──────────────────────────────────

  /// Prints labels one by one; returns an error message, or null on success.
  Future<String?> printThermal(
    List<LabelRequest> requests, {
    required bool showPrice,
    required String? savedPrinterMac,
  }) async {
    final printer = PrinterHelper();
    if (!await printer.ensureConnected(savedPrinterMac)) {
      return savedPrinterMac == null
          ? tr('No printer set up. Connect one in Settings › Hardware.')
          : tr('Could not connect to the printer. Is it switched on?');
    }

    final labels = _expand(requests);
    if (!await printer.writeBytes(EscPos.init)) {
      return tr('The printer did not respond.');
    }
    for (var i = 0; i < labels.length; i++) {
      final ok = await printer
          .writeBytes(thermalLabelBytes(labels[i], showPrice: showPrice));
      if (!ok) {
        return tr('Printing stopped after {i} of {count} labels.', {'i': i, 'count': labels.length});
      }
    }
    return null;
  }

  /// ESC/POS bytes for a single label: name, optional price, barcode.
  List<int> thermalLabelBytes(LabelRequest label, {required bool showPrice}) {
    return [
      ...EscPos.alignCenter,
      ...EscPos.boldOn,
      ..._ascii(_truncate(label.name, 32)),
      ...EscPos.lineFeed,
      ...EscPos.boldOff,
      if (showPrice) ...[
        ..._ascii(formatPrice(label.price)),
        ...EscPos.lineFeed,
      ],
      ..._barcodeCommand(label.barcode),
      // Feed past the tear bar.
      ...EscPos.lineFeed,
      ...EscPos.lineFeed,
      ...EscPos.lineFeed,
    ];
  }

  List<int> _barcodeCommand(String code) {
    // GS h: height 80 dots (~10 mm) · GS H 2: digits below · GS f 0: font A
    const height = [0x1D, 0x68, 80];
    const digitsBelow = [0x1D, 0x48, 0x02, 0x1D, 0x66, 0x00];

    if (BarcodeGenerator.isValidEan13(code)) {
      // GS w 3: 95 modules × 3 dots ≈ 36 mm, fits 58 mm and 80 mm paper.
      // GS k 67 n: EAN-13 with the first 12 digits; the printer adds the
      // check digit itself, which is the most widely supported form.
      final data = code.substring(0, 12).codeUnits;
      return [
        ...height,
        0x1D,
        0x77,
        3,
        ...digitsBelow,
        0x1D,
        0x6B,
        67,
        data.length,
        ...data,
        ...EscPos.lineFeed,
      ];
    }

    // GS k 73 n: Code 128, code set B ("{B" prefix).
    final data = '{B${_asciiString(code)}'.codeUnits;
    // ~11 modules per character plus start/check/stop; keep within ~45 mm.
    final modules = (data.length + 1) * 11 + 13;
    final moduleWidth = modules * 3 <= 360 ? 3 : (modules * 2 <= 360 ? 2 : 1);
    return [
      ...height,
      0x1D,
      0x77,
      moduleWidth,
      ...digitsBelow,
      0x1D,
      0x6B,
      73,
      data.length,
      ...data,
      ...EscPos.lineFeed,
    ];
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  List<LabelRequest> _expand(List<LabelRequest> requests) => [
        for (final r in requests)
          for (var i = 0; i < r.copies; i++) r,
      ];

  static String _truncate(String text, int max) =>
      text.length <= max ? text : '${text.substring(0, max - 1)}…';

  /// The built-in PDF font only covers Latin-1.
  static String _latin1(String text) => String.fromCharCodes(
        text.replaceAll('…', '...').runes.map((r) => r < 256 ? r : 0x3F),
      );

  /// Thermal printers expect plain ASCII.
  static String _asciiString(String text) => String.fromCharCodes(
        text.replaceAll('…', '...').runes.map((r) => r < 128 ? r : 0x3F),
      );

  static List<int> _ascii(String text) => _asciiString(text).codeUnits;
}
