import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// One sheet of a spreadsheet, as text. Rows can have different lengths.
class TableSheet {
  final String name;
  final List<List<String>> rows;

  const TableSheet(this.name, this.rows);
}

enum TableProblem {
  /// The old .xls format.
  oldExcel,

  /// Not a spreadsheet, or damaged.
  unreadable,
  empty,
}

class TableException implements Exception {
  final TableProblem problem;

  const TableException(this.problem);

  @override
  String toString() => 'TableException: ${problem.name}';
}

/// Reads .xlsx and .csv files. Only values are read: no formulas, colours
/// or dates.
abstract final class TableReader {
  /// The sheets that have something in them, in order.
  static List<TableSheet> read(Uint8List bytes) {
    final List<TableSheet> sheets;
    if (_starts(bytes, const [0x50, 0x4B])) {
      sheets = _xlsx(bytes);
    } else if (_starts(bytes, const [0xD0, 0xCF, 0x11, 0xE0])) {
      throw const TableException(TableProblem.oldExcel);
    } else {
      sheets = [TableSheet('', parseCsv(_decode(bytes)))];
    }
    final filled = sheets.where((s) => s.rows.isNotEmpty).toList();
    if (filled.isEmpty) throw const TableException(TableProblem.empty);
    return filled;
  }

  static bool _starts(Uint8List bytes, List<int> start) {
    if (bytes.length < start.length) return false;
    for (var i = 0; i < start.length; i++) {
      if (bytes[i] != start[i]) return false;
    }
    return true;
  }

  // ---------------------------------------------------------------- xlsx

  static List<TableSheet> _xlsx(Uint8List bytes) {
    try {
      final zip = ZipDecoder().decodeBytes(bytes);
      XmlDocument? part(String path) {
        final file = zip.findFile(path);
        return file == null
            ? null
            : XmlDocument.parse(utf8.decode(file.content as List<int>));
      }

      final book = part('xl/workbook.xml');
      if (book == null) throw const TableException(TableProblem.unreadable);
      final targets = {
        for (final r in part('xl/_rels/workbook.xml.rels')
                ?.descendantElements
                .where((e) => e.localName == 'Relationship') ??
            const <XmlElement>[])
          r.getAttribute('Id'): r.getAttribute('Target') ?? '',
      };
      final shared = [
        for (final si in part('xl/sharedStrings.xml')
                ?.rootElement
                .childElements
                .where((e) => e.localName == 'si') ??
            const <XmlElement>[])
          _text(si),
      ];

      final sheets = <TableSheet>[];
      for (final s
          in book.descendantElements.where((e) => e.localName == 'sheet')) {
        if ((s.getAttribute('state') ?? 'visible') != 'visible') continue;
        final id = s.attributes
            .where((a) => a.localName == 'id')
            .map((a) => a.value)
            .firstOrNull;
        final target = targets[id];
        if (target == null) continue;
        final doc = part(
            target.startsWith('/') ? target.substring(1) : 'xl/$target');
        if (doc == null) continue;
        sheets.add(TableSheet(
            s.getAttribute('name') ?? '', _tidy(_rows(doc, shared))));
      }
      return sheets;
    } on TableException {
      rethrow;
    } catch (_) {
      throw const TableException(TableProblem.unreadable);
    }
  }

  /// All text under [e], leaving out the reading aids Excel adds to
  /// Japanese.
  static String _text(XmlElement e) => [
        for (final t in e.descendantElements)
          if (t.localName == 't' &&
              !t.ancestorElements.any((a) => a.localName == 'rPh'))
            t.innerText,
      ].join();

  static List<List<String>> _rows(XmlDocument doc, List<String> shared) {
    final rows = <List<String>>[];
    for (final r in doc.descendantElements.where((e) => e.localName == 'row')) {
      // Empty rows are left out of the file; keep their place so row
      // numbers match what Excel shows.
      final number = int.tryParse(r.getAttribute('r') ?? '');
      if (number != null && number > rows.length + 1 && number < 100000) {
        rows.addAll(List.generate(number - rows.length - 1, (_) => []));
      }
      final row = <String>[];
      for (final c in r.childElements.where((e) => e.localName == 'c')) {
        final column = _column(c.getAttribute('r')) ?? row.length;
        while (row.length < column && row.length < 500) {
          row.add('');
        }
        final value = _cell(c, shared);
        row.length > column ? row[column] = value : row.add(value);
      }
      rows.add(row);
    }
    return rows;
  }

  /// "C5" → 2.
  static int? _column(String? ref) {
    final letters = RegExp(r'^[A-Z]+').firstMatch(ref ?? '')?[0];
    if (letters == null) return null;
    var n = 0;
    for (final c in letters.codeUnits) {
      n = n * 26 + c - 64;
    }
    return n - 1;
  }

  static String _cell(XmlElement c, List<String> shared) {
    final type = c.getAttribute('t') ?? 'n';
    if (type == 'inlineStr') return _text(c).trim();
    final v = c.childElements
            .where((e) => e.localName == 'v')
            .firstOrNull
            ?.innerText
            .trim() ??
        '';
    switch (type) {
      case 's':
        final i = int.tryParse(v);
        return i == null || i < 0 || i >= shared.length
            ? ''
            : shared[i].trim();
      case 'e': // #REF! and friends.
        return '';
      case 'n':
        // Barcodes typed as numbers are stored like 6.2012345678901E12.
        final n = double.tryParse(v);
        if (n == null) return v;
        return n == n.roundToDouble() && n.abs() < 9e15
            ? n.toInt().toString()
            : double.parse(n.toStringAsPrecision(15)).toString();
      default:
        return v;
    }
  }

  // ----------------------------------------------------------------- csv

  static String _decode(Uint8List bytes) {
    if (_starts(bytes, const [0xFF, 0xFE]) ||
        _starts(bytes, const [0xFE, 0xFF])) {
      // "Unicode text" saved by Excel.
      final little = bytes[0] == 0xFF;
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          little
              ? bytes[i] | bytes[i + 1] << 8
              : bytes[i] << 8 | bytes[i + 1],
      ]);
    }
    if (bytes.contains(0)) {
      throw const TableException(TableProblem.unreadable);
    }
    try {
      final text = utf8.decode(bytes);
      return text.startsWith('\uFEFF') ? text.substring(1) : text;
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// Rows of a CSV text; the separator (comma, semicolon or tab) is worked
  /// out from the first line.
  static List<List<String>> parseCsv(String text) {
    final separator = _separator(text);
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;

    void endCell() {
      row.add(cell.toString().trim());
      cell.clear();
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c != '"') {
          cell.write(c);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"' && cell.toString().trim().isEmpty) {
        cell.clear();
        quoted = true;
      } else if (c == separator) {
        endCell();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        endCell();
        rows.add(row);
        row = [];
      } else {
        cell.write(c);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      endCell();
      rows.add(row);
    }
    return _tidy(rows);
  }

  static String _separator(String text) {
    final line = text
        .split(RegExp(r'[\r\n]'))
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '')
        .replaceAll(RegExp('"[^"]*"'), '');
    var best = ',';
    var most = 0;
    for (final s in [',', ';', '\t']) {
      final n = s.allMatches(line).length;
      if (n > most) (best, most) = (s, n);
    }
    return best;
  }

  /// Without the empty rows at the end.
  static List<List<String>> _tidy(List<List<String>> rows) {
    var end = rows.length;
    while (end > 0 && rows[end - 1].every((c) => c.isEmpty)) {
      end--;
    }
    return rows.sublist(0, end);
  }
}
