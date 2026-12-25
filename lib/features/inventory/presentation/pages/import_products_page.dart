import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/services/table_reader.dart';
import '../../../../core/services/xlsx.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/detail_parts.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../safety/pages/export_page.dart';
import '../../domain/product_import.dart';
import '../inventory_cubit.dart';
import '../widgets/inventory_widgets.dart';
import '../widgets/stock_ui.dart';

part 'import_products_desktop.dart';

/// Where the file comes from and how it is read (replaced in tests).
abstract final class ImportFiles {
  /// The chosen file, or null when closed.
  static Future<({String name, Uint8List bytes})?> Function() pick = _pick;

  /// Off the main thread: a big file takes a moment.
  static Future<List<TableSheet>> Function(Uint8List bytes) read = _read;

  static Future<({String name, Uint8List bytes})?> _pick() async {
    final result = await FilePicker.pickFiles(withData: true);
    final file = result?.files.singleOrNull;
    if (file == null) return null;
    final bytes = file.bytes ??
        (file.path == null ? null : await File(file.path!).readAsBytes());
    return bytes == null ? null : (name: file.name, bytes: bytes);
  }

  static Future<List<TableSheet>> _read(Uint8List bytes) =>
      compute(TableReader.read, bytes);
}

/// Adds and updates products from an Excel or CSV file: choose the file,
/// check what will happen, then save. Route: /inventory/import.
class ImportProductsPage extends StatefulWidget implements DesktopLayout {
  const ImportProductsPage({super.key});

  @override
  State<ImportProductsPage> createState() => _ImportProductsPageState();
}

class _ImportProductsPageState extends State<ImportProductsPage> {
  String _fileName = '';
  ProductImport? _import;
  List<ImportRow> _rows = const [];
  ImportAction? _show;
  bool _updateStock = false;

  bool _busy = false;

  /// How many are saved, while saving.
  int? _done;
  ImportResult? _result;

  void _set(VoidCallback change) => setState(change);

  int _count(ImportAction a) => _rows.where((r) => r.action == a).length;

  int get _toSave => _count(ImportAction.add) + _count(ImportAction.update);

  static String _problem(TableProblem p) => switch (p) {
        TableProblem.oldExcel =>
          tr('This is an old Excel file (.xls). Open it and save it as .xlsx, '
              'then choose that file.'),
        TableProblem.unreadable =>
          tr("This file can't be read. Choose an Excel (.xlsx) or CSV file."),
        TableProblem.empty => tr('This file is empty.'),
      };

  Future<void> _choose() async {
    setState(() => _busy = true);
    final products = context.read<ProductBloc>().state.products;
    try {
      final file = await ImportFiles.pick();
      if (file == null) return;
      final sheets = await ImportFiles.read(file.bytes);
      if (!mounted) return;
      setState(() {
        _fileName = file.name;
        _result = null;
        _show = null;
        _updateStock = false;
        _import = ProductImport.detect(sheets);
        _rows = _import!.plan(products);
      });
    } on TableException catch (e) {
      if (mounted) showStockMessage(context, _problem(e.problem), error: true);
    } catch (e) {
      debugPrint('Import: $e');
      if (mounted) {
        showStockMessage(context, _problem(TableProblem.unreadable),
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _replan({ProductImport? import, bool? updateStock}) {
    final products = context.read<ProductBloc>().state.products;
    setState(() {
      _import = import ?? _import;
      _updateStock = updateStock ?? _updateStock;
      _rows = _import!.plan(products, updateStock: _updateStock);
      if (_show != null && _count(_show!) == 0) _show = null;
    });
  }

  Future<void> _pickColumn(ImportField field) async {
    final import = _import!;
    final picked = await showAppPickerSheet<int>(
      context: context,
      title: field.label,
      selected: import.columns[field] ?? -1,
      searchHint: tr('Search columns'),
      options: [
        if (field != ImportField.name)
          PickerOption(-1, tr('Not in the file'), icon: Icons.block_rounded),
        for (final c in import.choices)
          PickerOption(
            c.index,
            c.heading.isEmpty
                ? tr('Column {n}', {'n': c.index + 1})
                : c.heading,
            icon: Icons.view_column_outlined,
            tag: c.example.isEmpty
                ? null
                : c.example.length > 14
                    ? '${c.example.substring(0, 13)}…'
                    : c.example,
          ),
      ],
    );
    if (picked != null && mounted) {
      _replan(import: import.withColumn(field, picked < 0 ? null : picked));
    }
  }

  /// A file with only the headings, to fill in.
  Future<void> _emptyFile() async {
    final name = '${tr('Products')}.xlsx';
    final bytes = Xlsx.encode([
      XlsxSheet(tr('Products'),
          [for (final f in ImportField.values) f.label], const []),
    ]);
    final choice = await showAppSheet<bool>(
      context: context,
      title: tr('Empty file'),
      subtitle: tr('It has the headings. Put one product on each row; only '
          'the name and price are needed.'),
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton(
              label: tr('Send it to a computer'),
              icon: Icons.ios_share_rounded,
              onPressed: () => Navigator.of(sheet).pop(true),
            ),
            const SizedBox(height: 10),
            AppButton(
              label: tr('Save to this phone'),
              icon: Icons.save_alt_rounded,
              style: AppButtonStyle.secondary,
              onPressed: () => Navigator.of(sheet).pop(false),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    try {
      await (choice ? ExportFiles.share : ExportFiles.save)(bytes, name);
    } catch (e) {
      if (mounted) {
        showStockMessage(context, tr('Something went wrong: {e}', {'e': e}),
            error: true);
      }
    }
  }

  Future<void> _save() async {
    final products = context.read<ProductBloc>();
    setState(() => _done = 0);
    try {
      final result = await context.read<InventoryCubit>().importProducts(
        _rows,
        onProgress: (done) {
          // Every product would redraw the page hundreds of times.
          if (mounted && done % 10 == 0) setState(() => _done = done);
        },
      );
      if (mounted) setState(() => _result = result);
    } on InventoryException catch (e) {
      if (mounted) {
        showStockMessage(context, e.message, error: true);
        // Part of it may be saved; the same file picks up from there.
        setState(() => _import = null);
      }
    } finally {
      products.add(LoadProducts());
      if (mounted) setState(() => _done = null);
    }
  }

  Future<void> _undo() async {
    final result = _result!;
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Undo this import?'),
      message: tr('New products are removed and changed ones get their old '
          'details back.'),
      keepLabel: tr('Keep it'),
      actionLabel: tr('Undo import'),
    );
    if (!yes || !mounted) return;
    final products = context.read<ProductBloc>();
    setState(() => _busy = true);
    try {
      await context.read<InventoryCubit>().undoImport(result);
      if (!mounted) return;
      showStockMessage(context, tr('Import undone'));
      setState(() {
        _result = null;
        _import = null;
        _rows = const [];
      });
    } on InventoryException catch (e) {
      if (mounted) showStockMessage(context, e.message, error: true);
    } finally {
      products.add(LoadProducts());
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final saving = _done != null;
    final working = saving || _busy;
    if (DesktopScope.of(context)) {
      return PopScope(
        canPop: !saving,
        child: _DesktopImport(page: this, saving: saving, working: working),
      );
    }
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        backgroundColor: colors.panel,
        bottomNavigationBar:
            _import == null || _result != null || !_import!.hasName
                ? null
                : StockBottomBar(
                    title: saving
                        ? '$_done / $_toSave'
                        : '${_count(ImportAction.add)} ${tr('new')}',
                    subtitle: tr('{n} changed',
                        {'n': _count(ImportAction.update)}),
                    label: saving ? tr('Saving…') : tr('Import'),
                    onPressed: working || _toSave == 0 ? null : _save,
                  ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              InventoryHeader(title: tr('Import products')),
              if (working) const LinearProgressIndicator(minHeight: 3),
              Expanded(
                child: _result != null
                    ? _doneView(_result!)
                    : _import == null
                        ? _start(colors)
                        : _check(colors, _import!),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _start(PosColors colors) => ListView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
        children: [
          Text(
            tr('Bring in your products from an Excel or CSV file: a list you '
                'already have, or one from another program. You see what '
                'happens before anything is saved.'),
            style: TextStyle(
                fontSize: 14.5, height: 1.45, color: colors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            key: const ValueKey('choose-file'),
            label: tr('Choose file'),
            icon: Icons.upload_file_outlined,
            height: 56,
            onPressed: _busy ? null : _choose,
          ),
          SectionTitle(tr('No list yet?')),
          MenuGroup(children: [
            MenuTile(
              key: const ValueKey('empty-file'),
              icon: Icons.table_view_outlined,
              title: tr('Get an empty file'),
              subtitle: tr('Fill it in on a computer, then choose it here'),
              onTap: _busy ? null : _emptyFile,
            ),
          ]),
          SectionTitle(tr('Good to know')),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final text in [
                  tr('The first row should have headings, like Name, Price '
                      'and Stock.'),
                  tr('Products you already have are found by barcode, then by '
                      'name, and updated instead of added twice.'),
                  tr('Empty cells change nothing.'),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.check_rounded,
                            size: 18, color: colors.success),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(text,
                              style: TextStyle(
                                  fontSize: 14,
                                  height: 1.4,
                                  color: colors.textPrimary)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      );

  Widget _check(PosColors colors, ProductImport import) {
    final saving = _done != null;
    final headings = {for (final c in import.choices) c.index: c.heading};
    final shown = _show == null
        ? _rows
        : _rows.where((r) => r.action == _show).toList();
    final changesStock = import.columns.containsKey(ImportField.stock) &&
        _rows.any((r) => r.before != null);

    final top = <Widget>[
      MenuGroup(children: [
        MenuTile(
          icon: Icons.description_outlined,
          title: _fileName,
          subtitle: trn(import.rowCount, '{n} row', '{n} rows'),
          value: tr('Change'),
          onTap: saving ? null : _choose,
        ),
      ]),
      if (import.rowCount > ProductImport.maxRows) ...[
        const SizedBox(height: AppSpacing.md),
        _Notice(tr('Only the first {n} rows are used. Split the file to bring '
            'in the rest.', {'n': ProductImport.maxRows})),
      ],
      if (!import.hasName) ...[
        const SizedBox(height: AppSpacing.md),
        _Notice(tr('Which column has the product names? Tap Name below and '
            'choose it.')),
      ],
      SectionTitle(tr('Columns')),
      SectionCard(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in ImportField.values)
              _ColumnChip(
                key: ValueKey('column-${f.name}'),
                label: f.label,
                heading: import.columns[f] == null
                    ? null
                    : (headings[import.columns[f]] ?? ''),
                onTap: saving ? null : () => _pickColumn(f),
              ),
          ],
        ),
      ),
      if (changesStock) ...[
        const SizedBox(height: AppSpacing.md),
        Material(
          color: colors.card,
          borderRadius: BorderRadius.circular(AppRadius.field),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            key: const ValueKey('update-stock'),
            value: _updateStock,
            onChanged: saving ? null : (v) => _replan(updateStock: v),
            activeThumbColor: Colors.white,
            activeTrackColor: AppTheme.primaryColor,
            title: Text(
              tr('Also change stock of products you have'),
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            subtitle: Text(
              tr('Turn on only if the stock in the file is right today'),
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
          ),
        ),
      ],
      if (import.hasName) ...[
        SectionTitle(tr('What will happen')),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (a, label) in [
              (null, tr('All')),
              (ImportAction.add, tr('New')),
              (ImportAction.update, tr('Changed')),
              (ImportAction.same, tr('No change')),
              (ImportAction.skip, tr('Left out')),
            ])
              if (a == null || _count(a) > 0)
                ChoiceChip(
                  key: ValueKey('show-${a?.name ?? 'all'}'),
                  label: Text(
                      '$label ${a == null ? _rows.length : _count(a)}'),
                  selected: _show == a,
                  selectedColor: AppTheme.primaryColor,
                  showCheckmark: false,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _show == a ? Colors.white : colors.textPrimary,
                  ),
                  onSelected: (_) => setState(() => _show = a),
                ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
      itemCount: top.length + shown.length,
      itemBuilder: (context, i) => i < top.length
          ? top[i]
          : Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: _RowCard(shown[i - top.length]),
            ),
    );
  }

  Widget _doneView(ImportResult result) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              EmptyState(
                icon: Icons.check_circle_outline_rounded,
                title: trn(result.count, '{n} product imported',
                    '{n} products imported'),
                message: tr('{added} new, {updated} changed', {
                  'added': result.added.length,
                  'updated': result.updated.length,
                }),
              ),
              AppButton(
                label: tr('See products'),
                icon: Icons.inventory_2_outlined,
                onPressed: _busy ? null : () => context.go('/products'),
              ),
              const SizedBox(height: 10),
              AppButton(
                key: const ValueKey('undo-import'),
                label: tr('Undo import'),
                icon: Icons.undo_rounded,
                style: AppButtonStyle.secondary,
                onPressed: _busy || result.count == 0 ? null : _undo,
              ),
              const SizedBox(height: 10),
              Text(
                tr('You can undo until you leave this page.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13,
                    color: PosColors.of(context).textSecondary),
              ),
            ],
          ),
        ),
      );
}

class _Notice extends StatelessWidget {
  final String text;

  const _Notice(this.text);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.warningSoft,
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: colors.warning, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 14, height: 1.35, color: colors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

/// A field and the heading it is read from.
class _ColumnChip extends StatelessWidget {
  final String label;

  /// Null when the file doesn't have it.
  final String? heading;
  final VoidCallback? onTap;

  const _ColumnChip({
    super.key,
    required this.label,
    required this.heading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final found = heading != null;
    final text = found && heading!.isNotEmpty && heading != label
        ? '$label ← $heading'
        : label;
    return Material(
      color: found ? colors.accentSoft : colors.stepperBg,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(found ? Icons.check_rounded : Icons.add_rounded,
                  size: 16,
                  color: found ? colors.accent : colors.textSecondary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: found ? colors.accent : colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  final ImportRow row;

  /// Without its own card (a row in a list on a computer).
  final bool plain;

  const _RowCard(this.row, {this.plain = false});

  static List<String> _changes(Product a, Product b) => [
        if (a.name != b.name) '${a.name} → ${b.name}',
        if (a.price != b.price)
          '${tr('Price')}: ${formatAmount(a.price)} → ${formatAmount(b.price)}',
        if (a.costPrice != b.costPrice)
          '${tr('Cost price')}: ${formatAmount(a.costPrice)} → '
              '${formatAmount(b.costPrice)}',
        if (a.stock != b.stock || a.trackStock != b.trackStock)
          '${tr('Stock')}: ${a.trackStock ? formatQty(a.stock) : '—'} → '
              '${formatQty(b.stock)}',
        if (a.wholesalePrice != b.wholesalePrice) tr('Wholesale price'),
        if (a.barcode != b.barcode) tr('Barcode'),
        if (a.category != b.category) tr('Category'),
        if (a.unit != b.unit) tr('Unit'),
        if (a.reorderLevel != b.reorderLevel) tr('Alert level'),
        if (a.shelf != b.shelf) tr('Shelf'),
        if (a.description != b.description) tr('Description'),
      ];

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = row.product;
    final (label, color, background) = switch (row.action) {
      ImportAction.add => (tr('New'), colors.success, colors.successSoft),
      ImportAction.update => (tr('Changed'), colors.accent, colors.accentSoft),
      ImportAction.same => (
          tr('No change'),
          colors.textSecondary,
          colors.stepperBg
        ),
      ImportAction.skip => (tr('Left out'), colors.danger, colors.dangerSoft),
    };
    final details = switch (row.action) {
      ImportAction.add => [
          formatTzs(p!.price),
          if (p.trackStock)
            tr('{stock} left', {'stock': qtyWithUnit(p.stock, p.unit)}),
          if (p.category.isNotEmpty) trData(p.category),
        ].join(' · '),
      ImportAction.update => _changes(row.before!, p!).join(' · '),
      _ => '',
    };
    final content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.title.isEmpty
                      ? tr('Row {n}', {'n': row.number})
                      : row.before?.name ?? row.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                if (details.isNotEmpty)
                  Text(details,
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: colors.textSecondary)),
                if (row.note != null)
                  Text(
                    row.title.isEmpty
                        ? row.note!
                        : '${tr('Row {n}', {'n': row.number})}: ${row.note}',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: row.action == ImportAction.skip
                          ? colors.danger
                          : colors.warning,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusTag(label: label, color: color, background: background),
        ],
      );
    const padding = EdgeInsets.fromLTRB(16, 12, 12, 12);
    return plain
        ? Padding(padding: padding, child: content)
        : SectionCard(padding: padding, child: content);
  }
}
