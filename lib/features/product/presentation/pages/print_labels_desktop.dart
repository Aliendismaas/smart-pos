part of 'print_labels_page.dart';

/// Print labels on a computer: the products as a table on the left, with
/// how many copies of each; the sheet, a sample label and the buttons on
/// the right. Printing goes through the computer's print dialog; "Open
/// PDF" opens the sheet in the PDF viewer. (The Bluetooth label printer is
/// a phone thing.)
class _DesktopLabels extends StatelessWidget {
  final _PrintLabelsPageState page;

  const _DesktopLabels(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final all = context.select((ProductBloc b) => b.state.products);
    final visible = p._visible(all);
    final allSelected =
        visible.isNotEmpty && visible.every((x) => p._copies.containsKey(x.id));
    final inStore =
        all.where((x) => BarcodeGenerator.isInStoreCode(x.barcode)).length;
    final chosen = [for (final x in all) if (p._copies.containsKey(x.id)) x];

    final table = _LabelsTable(
      page: p,
      visible: visible,
      total: all.length,
      inStore: inStore,
      allSelected: allSelected,
    );
    final side = _SheetPanel(page: p, chosen: chosen, all: all);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            p._searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f1):
            p._searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
            p._desktopOutput(all, print: true),
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: LayoutBuilder(builder: (context, box) {
          const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
          final header = _LabelsHeader(chosen: chosen.length);
          if (box.maxWidth >= 1000 && box.maxHeight >= 560) {
            return Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: table),
                        const SizedBox(width: 20),
                        SizedBox(
                          width: box.maxWidth >= 1300 ? 380 : 340,
                          child: SingleChildScrollView(child: side),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          // Narrow or short: the products, then the sheet, in one scroll;
          // the table keeps its own height.
          return SingleChildScrollView(
            key: const ValueKey('labels-page'),
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 20),
                SizedBox(height: 460, child: table),
                const SizedBox(height: 20),
                side,
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _LabelsHeader extends StatelessWidget {
  final int chosen;

  const _LabelsHeader({required this.chosen});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(AppIcons.labels, size: 21, color: colors.accent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(tr('Print labels'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: colors.textPrimary)),
        ),
      ],
    );
  }
}

// ── Products ───────────────────────────────────────────────────────────────

const _tickWidth = 44.0;
const _codeWidth = 150.0;
const _priceWidth = 110.0;
const _copiesWidth = 130.0;

class _LabelsTable extends StatelessWidget {
  final _PrintLabelsPageState page;
  final List<Product> visible;
  final int total;
  final int inStore;
  final bool allSelected;

  const _LabelsTable({
    required this.page,
    required this.visible,
    required this.total,
    required this.inStore,
    required this.allSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 680;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          CountChip(
                            key: const ValueKey('labels-filter-instore'),
                            label: tr('In-store codes'),
                            count: inStore,
                            selected: p._inStoreOnly,
                            onTap: () =>
                                p._set(() => p._inStoreOnly = true),
                          ),
                          const SizedBox(width: 8),
                          CountChip(
                            key: const ValueKey('labels-filter-all'),
                            label: tr('All products'),
                            count: total,
                            selected: !p._inStoreOnly,
                            onTap: () =>
                                p._set(() => p._inStoreOnly = false),
                          ),
                          if (visible.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            TextButton(
                              key: const ValueKey('labels-select-all'),
                              onPressed: () =>
                                  p._toggleAll(visible, allSelected),
                              child: Text(
                                  allSelected
                                      ? tr('Clear')
                                      : tr('Select all'),
                                  style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: wide ? 260 : 200,
                    child: TableSearchBox(
                      key: const ValueKey('labels-search'),
                      controller: p._searchController,
                      focusNode: p._searchFocus,
                      onChanged: () => p._set(() =>
                          p._query = p._searchController.text.trim()),
                    ),
                  ),
                ],
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(16, 4, 20, 12),
              columns: [
                ('', _tickWidth + 52, false),
                (tr('Product'), null, false),
                if (wide) (tr('Barcode'), _codeWidth, false),
                (tr('Price'), _priceWidth, true),
                ('', 16, false),
                (tr('Copies'), _copiesWidth, false),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: visible.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: _EmptyState(
                          colors: colors,
                          inStoreOnly: p._inStoreOnly && p._query.isEmpty,
                          onShowAll: () =>
                              p._set(() => p._inStoreOnly = false),
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('labels-list'),
                      padding: EdgeInsets.zero,
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final x = visible[i];
                        return _LabelRow(
                          key: ValueKey('labels-${x.id}'),
                          product: x,
                          copies: p._copies[x.id] ?? 0,
                          wide: wide,
                          onTap: () => p._setCopies(
                              x.id, p._copies.containsKey(x.id) ? 0 : 1),
                          onCopies: (n) => p._setCopies(x.id, n),
                        );
                      },
                    ),
            ),
          ],
        );
      }),
    );
  }
}

class _LabelRow extends StatelessWidget {
  final Product product;
  final int copies;
  final bool wide;
  final VoidCallback onTap;
  final ValueChanged<int> onCopies;

  const _LabelRow({
    super.key,
    required this.product,
    required this.copies,
    required this.wide,
    required this.onTap,
    required this.onCopies,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final x = product;
    final on = copies > 0;
    return Material(
      color: on ? colors.accentSoft.withValues(alpha: 0.55) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.divider)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 20, 8),
            child: Row(
              children: [
                SizedBox(
                  width: _tickWidth,
                  child: Checkbox(value: on, onChanged: (_) => onTap()),
                ),
                ProductThumb(product: x, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(x.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary)),
                      if (!wide)
                        Text(x.barcode,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5, color: colors.textMuted)),
                    ],
                  ),
                ),
                if (wide)
                  SizedBox(
                    width: _codeWidth,
                    child: Text(x.barcode.isEmpty ? '—' : x.barcode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14,
                            letterSpacing: 0.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: colors.textSecondary)),
                  ),
                SizedBox(
                  width: _priceWidth,
                  child: Text('TZS ${_money.format(x.price)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: _copiesWidth,
                  child: on
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: QuantityStepper(
                            key: ValueKey('labels-copies-${x.id}'),
                            quantity: copies.toDouble(),
                            colors: colors,
                            onIncrement: () => onCopies(copies + 1),
                            onDecrement: () => onCopies(copies - 1),
                          ),
                        )
                      : Text('—',
                          style: TextStyle(
                              fontSize: 15, color: colors.textMuted)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Sheet ──────────────────────────────────────────────────────────────────

class _SheetPanel extends StatelessWidget {
  final _PrintLabelsPageState page;
  final List<Product> chosen;
  final List<Product> all;

  const _SheetPanel(
      {required this.page, required this.chosen, required this.all});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final labels = p._labelCount;
    final ready = labels > 0 && !p._busy;
    final perPage = p._layout.columns * p._layout.rows;
    final pages = labels == 0 ? 0 : (labels / perPage).ceil();
    const label = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    return Container(
      key: const ValueKey('labels-sheet'),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Sheet'),
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary)),
          const SizedBox(height: 14),
          for (final l in LabelSheetLayout.values) ...[
            if (l != LabelSheetLayout.values.first) const SizedBox(height: 8),
            KeyedSubtree(
              key: ValueKey('labels-layout-${l.name}'),
              child: _LayoutOption(
                colors: colors,
                layout: l,
                selected: p._layout == l,
                onTap: () => p._set(() {
                  p._layout = l;
                  // Counter sheets are read by the cashier, so prices
                  // help; item stickers usually skip them.
                  p._showPrice = l == LabelSheetLayout.counter;
                }),
              ),
            ),
          ],
          const SizedBox(height: 8),
          ToggleRow(
            key: const ValueKey('labels-price'),
            title: tr('Show price on label'),
            value: p._showPrice,
            onChanged: (v) => p._set(() => p._showPrice = v),
          ),
          const SizedBox(height: 10),
          _SampleLabel(
            product: chosen.isNotEmpty
                ? chosen.first
                : (all.isEmpty ? null : all.first),
            showPrice: p._showPrice,
          ),
          const SizedBox(height: 18),
          Text(
            labels == 0
                ? tr('Tick the products to print.')
                : [
                    trn(labels, '{n} label', '{n} labels'),
                    trn(pages, '{n} page', '{n} pages'),
                  ].join(' · '),
            key: const ValueKey('labels-summary'),
            style: TextStyle(
                fontSize: 15,
                fontWeight: labels == 0 ? FontWeight.w400 : FontWeight.w700,
                color: labels == 0 ? colors.textSecondary : colors.textPrimary),
          ),
          const SizedBox(height: 12),
          Tooltip(
            message: 'Ctrl+P',
            child: FilledButton.icon(
              key: const ValueKey('labels-print'),
              onPressed: ready ? () => p._desktopOutput(all, print: true) : null,
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: p._busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Icon(AppIcons.printer,
                      size: 18, color: ready ? Colors.white : null),
              label: Text(tr('Print'),
                  style: label.copyWith(color: ready ? Colors.white : null)),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('labels-pdf'),
            onPressed: ready ? () => p._desktopOutput(all, print: false) : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.textPrimary,
              side: BorderSide(color: colors.border),
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(AppIcons.share, size: 18),
            label: Text(tr('Open PDF'), style: label),
          ),
        ],
      ),
    );
  }
}

/// What one label will look like, drawn with the product's own code.
class _SampleLabel extends StatelessWidget {
  final Product? product;
  final bool showPrice;

  const _SampleLabel({required this.product, required this.showPrice});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final x = product;
    return Container(
      key: const ValueKey('labels-sample'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Sample'),
              style: TextStyle(
                  fontSize: 12,
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w600,
                  color: colors.textMuted)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDDDDDD)),
            ),
            child: x == null
                ? const SizedBox(height: 80)
                : Column(
                    children: [
                      Text(x.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.black)),
                      if (showPrice)
                        Text(LabelService.formatPrice(x.price),
                            style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.black)),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 64,
                        child: x.barcode.isEmpty
                            ? const SizedBox.shrink()
                            : BarcodeWidget(
                                barcode: LabelService.symbologyFor(x.barcode),
                                data: x.barcode,
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.black),
                                errorBuilder: (_, __) => Center(
                                  child: Text(x.barcode,
                                      style: const TextStyle(
                                          color: Colors.black)),
                                ),
                              ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
