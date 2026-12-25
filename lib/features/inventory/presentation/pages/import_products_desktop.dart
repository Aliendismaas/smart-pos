part of 'import_products_page.dart';

/// Importing on a computer: choose a file beside the tips; then counts on
/// top, the rows as a list beside the columns found; then the result.
class _DesktopImport extends StatelessWidget {
  final _ImportProductsPageState page;
  final bool saving;
  final bool working;

  const _DesktopImport({
    required this.page,
    required this.saving,
    required this.working,
  });

  @override
  Widget build(BuildContext context) {
    final p = page;
    final import = p._import;
    final result = p._result;
    final checking = result == null && import != null;
    final canImport =
        checking && import.hasName && !working && p._toSave > 0;

    return DetailScaffold(
      listKey: const ValueKey('import-page'),
      header: DetailHeader(
        title: tr('Import products'),
        backTo: '/inventory',
        tag: checking
            ? DetailTag(
                label: p._fileName,
                color: PosColors.of(context).accent,
                background: PosColors.of(context).accentSoft)
            : null,
        actions: [
          if (checking)
            BarAction(
              key: const ValueKey('import-change-file'),
              icon: Icons.upload_file_outlined,
              label: tr('Change file'),
              onTap: saving ? null : p._choose,
            ),
        ],
        primary: checking && import.hasName
            ? BarAction(
                key: const ValueKey('import-save'),
                icon: AppIcons.check,
                label: saving
                    ? '${tr('Saving…')} ${p._done} / ${p._toSave}'
                    : tr('Import {n}', {'n': p._toSave}),
                onTap: canImport ? p._save : null,
              )
            : null,
      ),
      children: [
        if (working) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 16),
        ],
        if (result != null)
          _DesktopImportDone(page: p, result: result)
        else if (import == null)
          _DesktopImportStart(page: p)
        else
          _DesktopImportCheck(page: p, import: import, saving: saving),
      ],
    );
  }
}

class _DesktopImportStart extends StatelessWidget {
  final _ImportProductsPageState page;

  const _DesktopImportStart({required this.page});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final choose = DetailPanel(
      key: const ValueKey('import-choose'),
      title: tr('Choose a file'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Bring in your products from an Excel or CSV file: a list you '
                'already have, or one from another program. You see what '
                'happens before anything is saved.'),
            style: TextStyle(
                fontSize: 14.5, height: 1.45, color: colors.textSecondary),
          ),
          const SizedBox(height: 22),
          Material(
            color: colors.panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey('choose-file'),
              onTap: p._busy ? null : p._choose,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 34),
                child: Column(
                  children: [
                    IconChip(
                      icon: Icons.upload_file_outlined,
                      color: colors.accent,
                      background: colors.accentSoft,
                      size: 56,
                      iconSize: 28,
                    ),
                    const SizedBox(height: 12),
                    Text(tr('Choose file'),
                        style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                    const SizedBox(height: 4),
                    Text(tr('Excel (.xlsx) or CSV'),
                        style: TextStyle(
                            fontSize: 14, color: colors.textSecondary)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(tr('No list yet?'),
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
              ),
              TextButton.icon(
                key: const ValueKey('empty-file'),
                onPressed: p._busy ? null : p._emptyFile,
                icon: Icon(Icons.table_view_outlined,
                    size: 18, color: colors.accent),
                label: Text(tr('Get an empty file'),
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.accent)),
              ),
            ],
          ),
        ],
      ),
    );
    final tips = DetailPanel(
      key: const ValueKey('import-tips'),
      title: tr('Good to know'),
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
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_rounded, size: 18, color: colors.success),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(text,
                        style: TextStyle(
                            fontSize: 14.5,
                            height: 1.4,
                            color: colors.textPrimary)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    return DetailColumns(main: choose, side: tips, sideWidth: 400);
  }
}

class _DesktopImportCheck extends StatelessWidget {
  final _ImportProductsPageState page;
  final ProductImport import;
  final bool saving;

  const _DesktopImportCheck({
    required this.page,
    required this.import,
    required this.saving,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final headings = {for (final c in import.choices) c.index: c.heading};
    final shown = p._show == null
        ? p._rows
        : p._rows.where((r) => r.action == p._show).toList();
    final changesStock = import.columns.containsKey(ImportField.stock) &&
        p._rows.any((r) => r.before != null);

    final rows = DetailPanel(
      key: const ValueKey('import-rows'),
      title: tr('What will happen'),
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
      child: !import.hasName
          ? Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
              child: _Notice(tr('Which column has the product names? Click '
                  'Name on the right and choose it.')),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                  child: Wrap(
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
                        if (a == null || p._count(a) > 0)
                          CountChip(
                            key: ValueKey('show-${a?.name ?? 'all'}'),
                            label: label,
                            count: a == null ? p._rows.length : p._count(a),
                            selected: p._show == a,
                            onTap: () => p._set(() => p._show = a),
                          ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.divider),
                if (shown.length <= 8)
                  for (final (i, r) in shown.indexed) ...[
                    if (i > 0) Divider(height: 1, color: colors.divider),
                    _ImportLine(r),
                  ]
                else
                SizedBox(
                  height: 520,
                  child: ListView.separated(
                    key: const ValueKey('import-list'),
                    primary: false,
                    padding: EdgeInsets.zero,
                    itemCount: shown.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: colors.divider),
                    itemBuilder: (context, i) => _ImportLine(shown[i]),
                  ),
                ),
              ],
            ),
    );

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (import.rowCount > ProductImport.maxRows) ...[
          _Notice(tr('Only the first {n} rows are used. Split the file to '
              'bring in the rest.', {'n': ProductImport.maxRows})),
          const SizedBox(height: 16),
        ],
        DetailPanel(
          key: const ValueKey('import-columns'),
          title: tr('Columns'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Click one to choose the column it is read from.'),
                  style:
                      TextStyle(fontSize: 13.5, color: colors.textSecondary)),
              const SizedBox(height: 12),
              Wrap(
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
                      onTap: saving ? null : () => p._pickColumn(f),
                    ),
                ],
              ),
              if (changesStock) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: colors.divider),
                SwitchListTile(
                  key: const ValueKey('update-stock'),
                  contentPadding: EdgeInsets.zero,
                  value: p._updateStock,
                  onChanged: saving ? null : (v) => p._replan(updateStock: v),
                  activeThumbColor: Colors.white,
                  activeTrackColor: colors.accent,
                  title: Text(tr('Also change stock of products you have'),
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                  subtitle: Text(
                      tr('Turn on only if the stock in the file is right '
                          'today'),
                      style: TextStyle(
                          fontSize: 13, color: colors.textSecondary)),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('import-count-rows'),
            icon: Icons.description_outlined,
            title: tr('Rows'),
            value: '${import.rowCount}',
            note: p._fileName,
            color: colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('import-count-new'),
            icon: AppIcons.add,
            title: tr('New'),
            value: '${p._count(ImportAction.add)}',
            color: colors.success,
          ),
          TotalCard(
            key: const ValueKey('import-count-changed'),
            icon: AppIcons.edit,
            title: tr('Changed'),
            value: '${p._count(ImportAction.update)}',
            color: colors.accent,
          ),
          TotalCard(
            key: const ValueKey('import-count-skipped'),
            icon: Icons.block_rounded,
            title: tr('Left out'),
            value: '${p._count(ImportAction.skip)}',
            color: colors.danger,
          ),
        ]),
        const SizedBox(height: 20),
        DetailColumns(main: rows, side: side, sideWidth: 400),
      ],
    );
  }
}

/// One row of the file and what happens to it.
class _ImportLine extends StatelessWidget {
  final ImportRow row;

  const _ImportLine(this.row);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: _RowCard(row, plain: true),
      );
}

class _DesktopImportDone extends StatelessWidget {
  final _ImportProductsPageState page;
  final ImportResult result;

  const _DesktopImportDone({required this.page, required this.result});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return DetailPanel(
      key: const ValueKey('import-done'),
      title: tr('Done'),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('undo-import'),
                onPressed: p._busy || result.count == 0 ? null : p._undo,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  side: BorderSide(color: colors.border),
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: Text(tr('Undo import'),
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const ValueKey('see-products'),
                onPressed: p._busy ? null : () => context.go('/products'),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.inventory_2_outlined,
                    size: 18, color: Colors.white),
                label: Text(tr('See products'),
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(tr('You can undo until you leave this page.'),
              style: TextStyle(fontSize: 13.5, color: colors.textSecondary)),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
