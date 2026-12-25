import 'dart:math' as math;
import 'dart:typed_data';

import 'package:barcode/barcode.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../utils/barcode_generator.dart';
import '../utils/printer_helper.dart';
import '../../core/l10n/l10n.dart';
import '../../features/product/domain/entities/food_label.dart';
import '../utils/qty.dart';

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

/// The label of one packed food, and how many copies of it.
class FoodLabelRequest {
  final LabelRequest label;
  final FoodLabel details;
  final DateTime packedOn;

  /// Who packed it: the shop's name and phone.
  final String packedBy;

  const FoodLabelRequest({
    required this.label,
    required this.details,
    required this.packedOn,
    this.packedBy = '',
  });

  static final _date = DateFormat('d MMM y');

  /// Everything under the name, as (heading, text).
  List<(String, String)> get lines {
    final best = details.bestBefore(packedOn);
    return [
      if (details.netQuantity.isNotEmpty)
        (tr('Net quantity'), details.netQuantity),
      if (details.veg != null)
        ('', details.veg! ? tr('Vegetarian') : tr('Not vegetarian')),
      if (details.ingredients.isNotEmpty)
        (tr('Ingredients'), details.ingredients),
      if (details.allergens.isNotEmpty) (tr('Contains'), details.allergens),
      if (details.storage.isNotEmpty) (tr('Storage'), details.storage),
      (tr('Packed on'), _date.format(packedOn)),
      if (best != null) (tr('Best before'), _date.format(best)),
      if (packedBy.isNotEmpty) (tr('Packed by'), packedBy),
    ];
  }

  /// Nutrition per 100 g, as (name, amount).
  List<(String, String)> get nutrition => [
        for (final e in FoodLabel.nutrients.entries)
          if (details.nutrition[e.key] != null)
            (trData(e.value), formatQty(details.nutrition[e.key]!)),
      ];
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
    bool qr = false,
  }) =>
      _sheets(
        _expand(requests),
        columns: layout.columns,
        rows: layout.rows,
        cell: (label, width, height) => _pdfCell(
          label,
          width: width,
          height: height,
          large: layout == LabelSheetLayout.counter,
          showPrice: showPrice,
          qr: qr,
        ),
      );

  /// Food labels, 2 × 4 on an A4 page.
  Future<Uint8List> buildFoodPdf(FoodLabelRequest request) => _sheets(
        List.filled(request.label.copies, request),
        columns: 2,
        rows: 4,
        cell: _pdfFoodCell,
      );

  Future<Uint8List> _sheets<T>(
    List<T> labels, {
    required int columns,
    required int rows,
    required pw.Widget Function(T? label, double width, double height) cell,
  }) {
    final doc = pw.Document(title: tr('Product labels'));

    const format = PdfPageFormat.a4;
    const margin = 10 * PdfPageFormat.mm;
    final cellWidth = (format.width - 2 * margin) / columns;
    final cellHeight = (format.height - 2 * margin) / rows;
    final perPage = columns * rows;

    for (var start = 0; start < labels.length; start += perPage) {
      final page =
          labels.sublist(start, math.min(start + perPage, labels.length));
      doc.addPage(
        pw.Page(
          pageFormat: format,
          margin: const pw.EdgeInsets.all(margin),
          build: (_) => pw.Column(
            children: [
              for (var row = 0; row < rows; row++)
                pw.Row(
                  children: [
                    for (var col = 0; col < columns; col++)
                      cell(
                        row * columns + col < page.length
                            ? page[row * columns + col]
                            : null,
                        cellWidth,
                        cellHeight,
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
    bool qr = false,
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
              barcode: qr ? Barcode.qrCode() : symbologyFor(label.barcode),
              width: qr ? null : barcodeWidth,
              drawText: !qr,
              textStyle: pw.TextStyle(fontSize: large ? 10 : 7),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _pdfFoodCell(
      FoodLabelRequest? request, double width, double height) {
    if (request == null) return pw.SizedBox(width: width, height: height);
    const padding = 8.0;
    final inner = width - 2 * padding;
    pw.TextStyle style({bool bold = false}) => pw.TextStyle(
        fontSize: 7.5,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
    final nutrition = request.nutrition;

    return pw.Container(
      width: width,
      height: height,
      padding: const pw.EdgeInsets.all(padding),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(children: [
            pw.Expanded(
              child: pw.Text(
                _latin1(_truncate(request.label.name, 34)),
                maxLines: 1,
                style: pw.TextStyle(
                    fontSize: 12, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Text(formatPrice(request.label.price),
                style: pw.TextStyle(
                    fontSize: 11, fontWeight: pw.FontWeight.bold)),
          ]),
          pw.SizedBox(height: 3),
          // Long ingredients make everything smaller instead of being cut.
          pw.Expanded(
            child: pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              alignment: pw.Alignment.topLeft,
              child: pw.SizedBox(
                width: inner,
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      flex: 3,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          for (final (heading, text) in request.lines)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(bottom: 2),
                              child: pw.RichText(
                                text: pw.TextSpan(children: [
                                  if (heading.isNotEmpty)
                                    pw.TextSpan(
                                        text: '${_latin1(heading)}: ',
                                        style: style(bold: true)),
                                  pw.TextSpan(
                                      text: _latin1(text), style: style()),
                                ]),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (nutrition.isNotEmpty) ...[
                      pw.SizedBox(width: 8),
                      pw.Expanded(
                        flex: 2,
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(_latin1(tr('Nutrition per 100 g')),
                                style: style(bold: true)),
                            pw.Divider(height: 4, thickness: 0.5),
                            for (final (name, amount) in nutrition)
                              pw.Row(children: [
                                pw.Expanded(
                                    child: pw.Text(_latin1(name),
                                        style: style())),
                                pw.Text(amount, style: style(bold: true)),
                              ]),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Center(
            child: pw.BarcodeWidget(
              data: request.label.barcode,
              barcode: symbologyFor(request.label.barcode),
              width: math.min(inner, 45 * PdfPageFormat.mm),
              height: 34,
              textStyle: const pw.TextStyle(fontSize: 7),
            ),
          ),
        ],
      ),
    );
  }

  /// Tests swap this in to see what would go to the printer or viewer
  /// (true = print dialog) without opening either.
  @visibleForTesting
  static Future<bool> Function(Uint8List bytes, bool print)? output;

  /// Opens the system print dialog (which also offers "Save as PDF").
  Future<bool> printPdf(Uint8List bytes) =>
      output?.call(bytes, true) ??
      Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'Product labels',
      );

  /// Opens the share sheet (WhatsApp, email, Drive…).
  Future<bool> sharePdf(Uint8List bytes) =>
      output?.call(bytes, false) ??
      Printing.sharePdf(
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
    bool qr = false,
  }) =>
      _sendThermal([
        for (final l in _expand(requests))
          thermalLabelBytes(l, showPrice: showPrice, qr: qr),
      ], savedPrinterMac);

  /// Like [printThermal], for the labels of a packed food.
  Future<String?> printFoodThermal(FoodLabelRequest request,
          {required String? savedPrinterMac}) =>
      _sendThermal(
          List.filled(request.label.copies, thermalFoodBytes(request)),
          savedPrinterMac);

  Future<String?> _sendThermal(
      List<List<int>> labels, String? savedPrinterMac) async {
    final printer = PrinterHelper();
    if (!await printer.ensureConnected(savedPrinterMac)) {
      return savedPrinterMac == null
          ? tr('No printer set up. Connect one in Settings › Hardware.')
          : tr('Could not connect to the printer. Is it switched on?');
    }

    if (!await printer.writeBytes(EscPos.init)) {
      return tr('The printer did not respond.');
    }
    for (var i = 0; i < labels.length; i++) {
      final ok = await printer.writeBytes(labels[i]);
      if (!ok) {
        return tr('Printing stopped after {i} of {count} labels.', {'i': i, 'count': labels.length});
      }
    }
    return null;
  }

  /// ESC/POS bytes for a single label: name, optional price, barcode.
  List<int> thermalLabelBytes(LabelRequest label,
      {required bool showPrice, bool qr = false}) {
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
      if (qr) ...[
        ..._qrCommand(label.barcode),
        ..._ascii(label.barcode),
        ...EscPos.lineFeed,
      ] else
        ..._barcodeCommand(label.barcode),
      // Feed past the tear bar.
      ...EscPos.lineFeed,
      ...EscPos.lineFeed,
      ...EscPos.lineFeed,
    ];
  }

  /// ESC/POS bytes for the label of one packed food.
  List<int> thermalFoodBytes(FoodLabelRequest request) {
    final nutrition = request.nutrition;
    return [
      ...EscPos.alignCenter,
      ...EscPos.boldOn,
      for (final line in _wrap(request.label.name)) ..._textLine(line),
      ...EscPos.boldOff,
      ..._textLine(formatPrice(request.label.price)),
      ...EscPos.alignLeft,
      for (final (heading, text) in request.lines)
        for (final line
            in _wrap(heading.isEmpty ? text : '$heading: $text'))
          ..._textLine(line),
      if (nutrition.isNotEmpty) ...[
        ..._textLine('-' * _thermalWidth),
        ...EscPos.boldOn,
        ..._textLine(tr('Nutrition per 100 g')),
        ...EscPos.boldOff,
        for (final (name, amount) in nutrition)
          ..._textLine(
              name.padRight(_thermalWidth - amount.length) + amount),
      ],
      ...EscPos.alignCenter,
      ...EscPos.lineFeed,
      ..._barcodeCommand(request.label.barcode),
      ...EscPos.lineFeed,
      ...EscPos.lineFeed,
      ...EscPos.lineFeed,
    ];
  }

  /// Characters on a line of 58 mm paper.
  static const _thermalWidth = 32;

  static List<int> _textLine(String text) =>
      [..._ascii(text), ...EscPos.lineFeed];

  /// [text] in lines that fit, broken between words.
  static List<String> _wrap(String text) {
    final lines = <String>[];
    var line = '';
    for (var word in text.trim().split(RegExp(r'\s+'))) {
      while (word.length > _thermalWidth) {
        if (line.isNotEmpty) lines.add(line);
        line = '';
        lines.add(word.substring(0, _thermalWidth));
        word = word.substring(_thermalWidth);
      }
      if (line.isEmpty) {
        line = word;
      } else if (line.length + 1 + word.length <= _thermalWidth) {
        line = '$line $word';
      } else {
        lines.add(line);
        line = word;
      }
    }
    if (line.isNotEmpty) lines.add(line);
    return lines;
  }

  /// GS ( k: model 2, 8 dots a module (~25 mm), error correction M.
  List<int> _qrCommand(String code) {
    final data = _ascii(code);
    final size = data.length + 3;
    return [
      ...[0x1D, 0x28, 0x6B, 4, 0, 0x31, 0x41, 0x32, 0],
      ...[0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x43, 8],
      ...[0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x45, 0x31],
      ...[0x1D, 0x28, 0x6B, size & 0xFF, size >> 8, 0x31, 0x50, 0x30],
      ...data,
      ...[0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x51, 0x30],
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
