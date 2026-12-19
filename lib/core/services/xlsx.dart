import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One sheet of an Excel workbook: a header row and rows of text, numbers,
/// dates or nulls.
class XlsxSheet {
  final String name;
  final List<String> header;
  final List<List<Object?>> rows;

  const XlsxSheet(this.name, this.header, this.rows);
}

/// Writes a plain Excel workbook (.xlsx), which Excel, Google Sheets and
/// LibreOffice open. Text stays text (never a formula), numbers and dates
/// can be added up and sorted.
abstract final class Xlsx {
  static const mimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  // Cell styles, in the order of cellXfs below.
  static const _header = 1;
  static const _date = 2;
  static const _number = 3;

  static Uint8List encode(List<XlsxSheet> sheets) {
    final names = _sheetNames(sheets);
    final archive = Archive();
    void add(String path, String xml) => archive.addFile(ArchiveFile.string(
        path, '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n$xml'));

    add(
        '[Content_Types].xml',
        [
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
          '<Default Extension="xml" ContentType="application/xml"/>',
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
          '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
          for (var i = 1; i <= sheets.length; i++)
            '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
          '</Types>',
        ].join());
    add('_rels/.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>');
    add(
        'xl/workbook.xml',
        [
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>',
          for (var i = 0; i < sheets.length; i++)
            '<sheet name="${_escape(names[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
          '</sheets></workbook>',
        ].join());
    add(
        'xl/_rels/workbook.xml.rels',
        [
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
          for (var i = 1; i <= sheets.length; i++)
            '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>',
          '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>',
          '</Relationships>',
        ].join());
    add(
        'xl/styles.xml',
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            '<numFmts count="2"><numFmt numFmtId="164" formatCode="dd/mm/yyyy\\ hh:mm"/><numFmt numFmtId="165" formatCode="#,##0.###"/></numFmts>'
            '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>'
            '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF3733CF"/></patternFill></fill></fills>'
            '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
            '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
            '<cellXfs count="4">'
            '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
            '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
            '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
            '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
            '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>');
    for (var i = 0; i < sheets.length; i++) {
      add('xl/worksheets/sheet${i + 1}.xml', _sheet(sheets[i]));
    }
    return ZipEncoder().encodeBytes(archive);
  }

  static String _sheet(XlsxSheet s) {
    final out = StringBuffer(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        // The header stays in view while scrolling.
        '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>');
    for (var c = 0; c < s.header.length; c++) {
      var width = s.header[c].length;
      for (final row in s.rows.take(200)) {
        final v = c < row.length ? row[c] : null;
        final w = v is DateTime ? 16 : '${v ?? ''}'.length;
        if (w > width) width = w;
      }
      out.write('<col min="${c + 1}" max="${c + 1}" '
          'width="${(width + 3).clamp(8, 50)}" customWidth="1"/>');
    }
    out.write('</cols><sheetData>');
    _row(out, 1, s.header, header: true);
    for (var r = 0; r < s.rows.length; r++) {
      _row(out, r + 2, s.rows[r]);
    }
    out.write('</sheetData>');
    if (s.rows.isNotEmpty) {
      out.write('<autoFilter ref="A1:${_column(s.header.length - 1)}'
          '${s.rows.length + 1}"/>');
    }
    out.write('</worksheet>');
    return out.toString();
  }

  static void _row(StringBuffer out, int number, List<Object?> cells,
      {bool header = false}) {
    out.write('<row r="$number">');
    for (var c = 0; c < cells.length; c++) {
      final v = cells[c];
      final ref = '${_column(c)}$number';
      switch (v) {
        case null || '':
          break;
        case final num n when n.isFinite:
          out.write('<c r="$ref" s="$_number"><v>$n</v></c>');
        case final DateTime d:
          out.write('<c r="$ref" s="$_date"><v>${_serial(d)}</v></c>');
        default:
          out.write('<c r="$ref"${header ? ' s="$_header"' : ''} '
              't="inlineStr"><is><t xml:space="preserve">'
              '${_escape('$v')}</t></is></c>');
      }
    }
    out.write('</row>');
  }

  /// Days since 30 Dec 1899, as the clock on the wall showed it.
  static double _serial(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day, d.hour, d.minute, d.second)
          .difference(DateTime.utc(1899, 12, 30))
          .inSeconds /
      86400;

  static String _column(int index) {
    var n = index + 1;
    var name = '';
    while (n > 0) {
      name = String.fromCharCode(65 + (n - 1) % 26) + name;
      n = (n - 1) ~/ 26;
    }
    return name;
  }

  /// Sheet names: 31 characters, no []:*?/\ and all different.
  static List<String> _sheetNames(List<XlsxSheet> sheets) {
    final used = <String>{};
    return [
      for (final s in sheets)
        () {
          var base = s.name.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
          if (base.isEmpty) base = 'Sheet';
          if (base.length > 28) base = base.substring(0, 28).trim();
          var name = base;
          for (var n = 2; !used.add(name.toLowerCase()); n++) {
            name = '$base $n';
          }
          return name;
        }(),
    ];
  }

  static String _escape(String s) => s
      // Characters XML doesn't allow, and lone halves of emoji.
      .replaceAll(
          RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'
              r'|[\uD800-\uDBFF](?![\uDC00-\uDFFF])'
              r'|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]'),
          '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
