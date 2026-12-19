import 'package:uuid/uuid.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/sw.dart';
import '../../../core/services/table_reader.dart';
import '../../../core/utils/qty.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/product_catalog.dart';

/// What a column of the file can hold. The label is also the heading in
/// the empty file people can fill in; [_aliases] are headings other
/// programs use, in lower case without spaces.
enum ImportField {
  name('Name', [
    'product',
    'productname',
    'item',
    'itemname',
    'itemdescription',
    'particulars',
    'jina',
    'bidhaa',
    'jinalabidhaa',
  ]),
  price('Price', [
    'sellingprice',
    'saleprice',
    'salesprice',
    'retailprice',
    'retail',
    'unitprice',
    'rate',
    'sp',
    'beiyakuuza',
    'beiyakuuzia',
  ]),
  costPrice('Cost price', [
    'cost',
    'unitcost',
    'buyingprice',
    'purchaseprice',
    'buyprice',
    'bp',
    'beiyakununulia',
  ]),
  stock('Stock', [
    'qty',
    'quantity',
    'onhand',
    'quantityonhand',
    'stockquantity',
    'openingstock',
    'currentstock',
    'closingstock',
    'balance',
    'idadi',
    'kiasi',
  ]),
  barcode('Barcode', [
    'code',
    'sku',
    'ean',
    'upc',
    'gtin',
    'itemcode',
    'productcode',
    'msimbo',
  ]),
  category('Category', ['group', 'productgroup', 'itemgroup', 'department']),
  unit('Unit', ['uom', 'units', 'measure', 'unitofmeasure']),
  wholesalePrice('Wholesale price', ['wholesale', 'beiyajumla', 'jumla']),
  reorderLevel('Alert level', [
    'reorderlevel',
    'reorderpoint',
    'minstock',
    'minimumstock',
    'lowstock',
    'alertquantity',
  ]),
  shelf('Shelf', ['location', 'rack', 'rafu']),
  description('Description', ['details', 'notes', 'note', 'maelezo']);

  final String _label;
  final List<String> _aliases;

  const ImportField(this._label, this._aliases);

  String get label => tr(_label);

  static String _plain(String heading) => heading
      .toLowerCase()
      // "Price (TZS)", "Bei TSh".
      .replaceAll(RegExp(r'\(.*?\)|\b(tzs|tsh|tshs|sh)\b'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  static final _byHeading = {
    for (final f in values) ...{
      for (final a in f._aliases) a: f,
      _plain(swahili[f._label] ?? f._label): f,
      _plain(f._label): f,
    },
  };

  static ImportField? ofHeading(String heading) => _byHeading[_plain(heading)];
}

/// What happens with one row.
enum ImportAction { add, update, same, skip }

class ImportRow {
  /// As Excel numbers them.
  final int number;
  final ImportAction action;

  /// The product as it will be saved; null when skipped.
  final Product? product;

  /// The product as it is now, for updates.
  final Product? before;

  /// Why it's skipped, or what was left out.
  final String? note;

  /// What the row calls it, also when skipped.
  final String title;

  const ImportRow({
    required this.number,
    required this.action,
    required this.title,
    this.product,
    this.before,
    this.note,
  });
}

/// A file being imported: which row has the headings, which column is
/// what, and what that does to the products.
class ProductImport {
  final TableSheet sheet;

  /// Index of the row with the headings.
  final int headerRow;

  /// Column index of each field that was found or chosen.
  final Map<ImportField, int> columns;

  const ProductImport({
    required this.sheet,
    required this.headerRow,
    required this.columns,
  });

  static const maxRows = 5000;

  /// The sheet and headings that look most like a product list.
  factory ProductImport.detect(List<TableSheet> sheets) {
    ProductImport? best;
    for (final sheet in sheets) {
      for (var r = 0; r < sheet.rows.length && r < 15; r++) {
        final columns = <ImportField, int>{};
        for (final (c, heading) in sheet.rows[r].indexed) {
          final field = ImportField.ofHeading(heading);
          if (field != null) columns.putIfAbsent(field, () => c);
        }
        if (columns.length > (best?.columns.length ?? 0)) {
          best = ProductImport(sheet: sheet, headerRow: r, columns: columns);
        }
      }
    }
    if (best != null) return best;
    // No heading was recognised: the first row with text has them, and the
    // person says what they mean.
    final sheet = sheets.first;
    final first = sheet.rows.indexWhere((r) => r.any((c) => c.isNotEmpty));
    return ProductImport(
        sheet: sheet, headerRow: first < 0 ? 0 : first, columns: const {});
  }

  /// With [field] read from [column]; null for "not in the file".
  ProductImport withColumn(ImportField field, int? column) {
    final next = {...columns}..removeWhere((f, c) => f == field || c == column);
    if (column != null) next[field] = column;
    return ProductImport(sheet: sheet, headerRow: headerRow, columns: next);
  }

  /// Each column with its heading and a first value as an example.
  List<({int index, String heading, String example})> get choices {
    final header = headerRow < sheet.rows.length
        ? sheet.rows[headerRow]
        : const <String>[];
    var width = header.length;
    for (final r in sheet.rows.skip(headerRow + 1).take(20)) {
      if (r.length > width) width = r.length;
    }
    return [
      for (var c = 0; c < width; c++)
        (
          index: c,
          heading: c < header.length ? header[c] : '',
          example: sheet.rows
                  .skip(headerRow + 1)
                  .where((r) => c < r.length && r[c].isNotEmpty)
                  .map((r) => r[c])
                  .firstOrNull ??
              '',
        ),
    ].where((c) => c.heading.isNotEmpty || c.example.isNotEmpty).toList();
  }

  int get rowCount => sheet.rows
      .skip(headerRow + 1)
      .where((r) => r.any((c) => c.isNotEmpty))
      .length;

  bool get hasName => columns.containsKey(ImportField.name);

  /// What importing does, row by row. Products are recognised by barcode,
  /// then by name. For products that exist only filled cells change them,
  /// and their stock only with [updateStock].
  List<ImportRow> plan(List<Product> existing, {bool updateStock = false}) {
    if (!hasName) return const [];
    final byBarcode = {
      for (final p in existing)
        if (p.barcode.isNotEmpty) p.barcode: p,
    };
    final byName = {for (final p in existing) _key(p.name): p};
    final categories = {
      for (final p in existing)
        if (p.category.isNotEmpty) ...{
          // As our own export writes it in Swahili.
          _key(trData(p.category)): p.category,
          _key(p.category): p.category,
        },
    };
    // Which row used a product or a new name/barcode already.
    final used = <String, int>{};
    final rows = <ImportRow>[];

    for (final (i, cells) in sheet.rows.indexed.skip(headerRow + 1)) {
      if (cells.every((c) => c.isEmpty)) continue;
      if (rows.length == maxRows) break;
      final number = i + 1;
      String text(ImportField f) {
        final c = columns[f];
        return c == null || c >= cells.length ? '' : cells[c].trim();
      }

      final name = text(ImportField.name).replaceAll(RegExp(r'\s+'), ' ');
      void skip(String why) => rows.add(ImportRow(
          number: number, action: ImportAction.skip, title: name, note: why));

      if (name.isEmpty) {
        skip(tr('No name'));
        continue;
      }

      final notes = <String>[];
      var barcode = text(ImportField.barcode).replaceAll(' ', '');
      if (RegExp(r'^\d([.,]\d+)?E\+?\d+$', caseSensitive: false)
          .hasMatch(barcode)) {
        // 6.20123E+12: a CSV saved by Excel has lost the last digits.
        barcode = '';
        notes.add(tr('Barcode left out: Excel shortened it'));
      }

      double? number0(ImportField f) {
        final raw = text(f);
        if (raw.isEmpty) return null;
        final n = parseNumber(raw);
        if (n == null || n < 0) {
          notes.add(tr('{field} "{text}" is not a number',
              {'field': f.label, 'text': raw}));
          return null;
        }
        return n;
      }

      // The same name with another barcode is another product.
      var old = barcode.isEmpty ? null : byBarcode[barcode];
      if (old == null) {
        final same = byName[_key(name)];
        if (same != null &&
            (barcode.isEmpty || same.barcode.isEmpty)) {
          old = same;
        }
      }

      final keys = [
        if (old != null) 'id:${old.id}',
        if (barcode.isNotEmpty) 'b:$barcode' else 'n:${_key(name)}',
      ];
      final earlier = keys.map((k) => used[k]).nonNulls.firstOrNull;
      if (earlier != null) {
        skip(tr('Same product as row {row}', {'row': earlier}));
        continue;
      }

      final price = number0(ImportField.price);
      if (old == null && (price == null || price == 0)) {
        skip(notes.isEmpty ? tr('No selling price') : notes.first);
        continue;
      }
      for (final k in keys) {
        used[k] = number;
      }

      final cost = number0(ImportField.costPrice);
      final stock = number0(ImportField.stock);
      final wholesale = number0(ImportField.wholesalePrice);
      final alert = number0(ImportField.reorderLevel);
      final unit = _unit(text(ImportField.unit));
      final rawCategory = text(ImportField.category);
      final category = rawCategory.isEmpty
          ? null
          : categories.putIfAbsent(_key(rawCategory), () => rawCategory);
      final shelf = text(ImportField.shelf);
      final description = text(ImportField.description);
      final newStock = stock == null ? null : roundQty(stock);

      final base = old ??
          Product(
            id: const Uuid().v4(),
            name: name,
            barcode: barcode,
            price: price!,
            stock: newStock ?? 0,
            trackStock: newStock != null,
          );
      final product = base.copyWith(
        name: name,
        barcode: barcode.isEmpty ? null : barcode,
        price: price == 0 ? null : price,
        costPrice: cost,
        wholesalePrice: wholesale,
        reorderLevel: alert,
        unit: unit,
        category: category,
        shelf: shelf.isEmpty ? null : shelf,
        description: description.isEmpty ? null : description,
        stock: old != null && updateStock ? newStock : null,
        trackStock: old != null && updateStock && newStock != null ? true : null,
      );
      rows.add(ImportRow(
        number: number,
        action: old == null
            ? ImportAction.add
            : product == old
                ? ImportAction.same
                : ImportAction.update,
        title: name,
        product: product,
        before: old,
        note: notes.isEmpty ? null : notes.join('. '),
      ));
    }
    return rows;
  }

  static String _key(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static const _units = {
    'Piece': ['piece', 'pieces', 'pc', 'pcs', 'each', 'ea', 'kipande'],
    'Kg': ['kg', 'kgs', 'kilo', 'kilos', 'kilogram', 'kilograms'],
    'Gram': ['g', 'gm', 'gms', 'gram', 'grams', 'gramu'],
    'Litre': ['l', 'lt', 'ltr', 'ltrs', 'litre', 'litres', 'liter', 'lita'],
    'ml': ['ml', 'mls', 'millilitre'],
    'Dozen': ['dozen', 'dozens', 'doz', 'dazeni'],
    'Box': ['box', 'boxes', 'bx', 'boksi'],
    'Packet': ['packet', 'packets', 'pkt', 'pkts', 'pakiti'],
    'Bottle': ['bottle', 'bottles', 'btl', 'chupa'],
  };

  /// The app's own name for a unit; others stay as typed.
  static String? _unit(String text) {
    if (text.isEmpty) return null;
    final key = _key(text).replaceAll('.', '');
    for (final u in builtInUnits) {
      if (_key(u.name) == key || _key(swahili[u.name] ?? '') == key) {
        return u.name;
      }
    }
    for (final e in _units.entries) {
      if (e.value.contains(key)) return e.key;
    }
    return text;
  }

  /// "3,500", "TZS 3,500/=", "3500.50" and "3.500,50" as numbers; null
  /// when there is no number in it.
  static double? parseNumber(String text) {
    var t = text
        .replaceAll(RegExp(r'(tzs|tshs?|sh)\.?', caseSensitive: false), '')
        .replaceAll(RegExp(r'/[=-]?'), '')
        .replaceAll(RegExp(r'[\s\u00A0]'), '');
    if (!RegExp(r'^-?[\d.,]+$').hasMatch(t) || !t.contains(RegExp(r'\d'))) {
      return null;
    }
    final comma = t.lastIndexOf(','), dot = t.lastIndexOf('.');
    if (comma > dot) {
      // 3,500 or 1,234,567 against 3,5 and 1.234,50.
      final decimals = t.length - comma - 1;
      t = dot >= 0 || (decimals != 3 && ','.allMatches(t).length == 1)
          ? t.replaceAll('.', '').replaceAll(',', '.')
          : t.replaceAll(',', '');
    } else {
      t = t.replaceAll(',', '');
      // 1.234.567
      if ('.'.allMatches(t).length > 1) t = t.replaceAll('.', '');
    }
    return double.tryParse(t);
  }
}

/// What an import did, so it can be undone.
class ImportResult {
  final List<Product> added;

  /// Products that existed, as they were before and as they are now.
  final List<({Product before, Product after})> updated;

  const ImportResult(this.added, this.updated);

  int get count => added.length + updated.length;
}
