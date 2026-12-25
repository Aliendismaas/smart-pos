part of 'stock_count_page.dart';

const _expectedWidth = 140.0;
const _countedWidth = 130.0;
const _diffWidth = 130.0;
const _valueWidth = 150.0;

/// Counting stock on a computer: how far the count has got on top, then
/// every product as a table row with a box to type what is on the shelf.
/// Tab moves to the next box; Ctrl+S saves.
class _DesktopCount extends StatelessWidget {
  final _StockCountPageState page;
  final List<Product> products;
  final List<Product> shown;
  final int counted;
  final int different;
  final bool hasPlaces;

  const _DesktopCount({
    required this.page,
    required this.products,
    required this.shown,
    required this.counted,
    required this.different,
    required this.hasPlaces,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final book = p._book;
    final places = context.select((InventoryCubit c) => c.state.places);
    final canSave = counted > 0 && !p._saving;
    void save() {
      if (canSave) p._save(products);
    }

    var valueChange = 0.0;
    for (final x in products) {
      final c = p._counted(x.id);
      if (c == null) continue;
      valueChange += book.countChange(x, p._place?.id, c) * x.costPrice;
    }

    final header = DetailHeader(
      title: tr('Stock count'),
      backTo: '/inventory',
      tag: hasPlaces
          ? DetailTag(
              label: StockPlace.label(p._place?.name),
              color: colors.accent,
              background: colors.accentSoft)
          : null,
      primary: BarAction(
        key: const ValueKey('count-save'),
        icon: AppIcons.check,
        label: p._saving ? tr('Saving…') : tr('Save count'),
        onTap: canSave ? save : null,
      ),
    );

    final totals = TotalGrid(children: [
      TotalCard(
        key: const ValueKey('count-progress'),
        icon: AppIcons.count,
        title: tr('Counted'),
        value: '$counted / ${products.length}',
        note: counted == products.length && counted > 0
            ? tr('Everything counted')
            : trn(products.length - counted, '{n} left to count',
                '{n} left to count'),
        color: colors.accent,
        tinted: true,
      ),
      TotalCard(
        key: const ValueKey('count-different'),
        icon: AppIcons.warning,
        title: tr('Different'),
        value: '$different',
        note: different == 0 ? tr('No differences') : null,
        color: different == 0 ? colors.success : colors.warning,
      ),
      TotalCard(
        key: const ValueKey('count-value'),
        icon: AppIcons.wallet,
        title: tr('Stock value change'),
        value: valueChange.abs() < 0.5
            ? formatTzs(0)
            : '${valueChange < 0 ? '−' : '+'}${formatTzs(valueChange.abs())}',
        note: tr('At cost price'),
        color: valueChange < -0.5 ? colors.danger : colors.success,
      ),
    ]);

    final table = TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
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
                    key: const ValueKey('count-show-all'),
                    label: tr('All'),
                    count: products.length,
                    selected: p._show == _Show.all,
                    onTap: () => p._set(() => p._show = _Show.all),
                  ),
                  const SizedBox(width: 8),
                  CountChip(
                    key: const ValueKey('count-show-left'),
                    label: tr('To count'),
                    count: products.length - counted,
                    selected: p._show == _Show.notCounted,
                    onTap: () => p._set(() => p._show = _Show.notCounted),
                  ),
                  const SizedBox(width: 8),
                  CountChip(
                    key: const ValueKey('count-show-different'),
                    label: tr('Different'),
                    count: different,
                    selected: p._show == _Show.different,
                    onTap: () => p._set(() => p._show = _Show.different),
                  ),
                  if (hasPlaces) ...[
                    const SizedBox(width: 12),
                    PickButton<String>(
                      key: const ValueKey('count-place'),
                      icon: Icons.warehouse_outlined,
                      label: StockPlace.label(p._place?.name),
                      selected: p._place?.id ?? '',
                      options: [
                        ('', StockPlace.label(null), null),
                        for (final x in places) (x.id, x.name, null),
                      ],
                      onPicked: (id) => p._setPlace(id.isEmpty
                          ? null
                          : places.where((x) => x.id == id).firstOrNull),
                    ),
                  ],
                ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: wide ? 280 : 200,
                    child: TableSearchBox(
                      key: const ValueKey('count-search'),
                      controller: p._search,
                      hint: tr('Search name or barcode'),
                      onChanged: () => p._set(() => p._query = p._search.text),
                    ),
                  ),
                ],
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              columns: [
                (tr('Product'), null, false),
                (tr('Expected'), _expectedWidth, true),
                (tr('Counted'), _countedWidth + 16, true),
                (tr('Difference'), _diffWidth, true),
                if (wide) (tr('Value'), _valueWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: products.isEmpty || shown.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: products.isEmpty
                            ? EmptyState(
                                icon: Icons.inventory_2_outlined,
                                title: tr('No stock to count'),
                                message: tr('Turn on stock counting for '
                                    'products, or receive stock first.'),
                              )
                            : EmptyState(
                                icon: Icons.search_off_rounded,
                                title: tr('Nothing here'),
                                message: p._show == _Show.different
                                    ? tr('No counted product differs from '
                                        'stock.')
                                    : tr('Try another search.'),
                              ),
                      ),
                    )
                  : ListView.separated(
                      key: const ValueKey('count-rows'),
                      primary: false,
                      padding: EdgeInsets.zero,
                      itemCount: shown.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: colors.divider),
                      itemBuilder: (context, i) {
                        final x = shown[i];
                        return _CountLine(
                          product: x,
                          expected: p._expected(x),
                          diff: p._change(x),
                          controller: p._controller(x.id),
                          wide: wide,
                          onChanged: () => p._set(() {}),
                        );
                      },
                    ),
            ),
          ],
        );
      }),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            context.goBack('/inventory'),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.panel,
          body: LayoutBuilder(builder: (context, box) {
            const padding = EdgeInsets.fromLTRB(28, 22, 28, 24);
            if (box.maxHeight >= 560) {
              return Padding(
                key: const ValueKey('count-page'),
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 20),
                    totals,
                    const SizedBox(height: 20),
                    Expanded(child: table),
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              key: const ValueKey('count-page'),
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  totals,
                  const SizedBox(height: 20),
                  SizedBox(height: 460, child: table),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _CountLine extends StatelessWidget {
  final Product product;
  final double expected;
  final double? diff;
  final TextEditingController controller;
  final bool wide;
  final VoidCallback onChanged;

  const _CountLine({
    required this.product,
    required this.expected,
    required this.diff,
    required this.controller,
    required this.wide,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final diff = this.diff;
    return Padding(
      key: ValueKey('count-row-${product.id}'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
                if (product.barcode.isNotEmpty)
                  Text(product.barcode,
                      style: TextStyle(
                          fontSize: 13, color: colors.textSecondary)),
              ],
            ),
          ),
          SizedBox(
            width: _expectedWidth,
            child: Text(qtyWithUnit(expected, product.unit),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 14.5, color: colors.textSecondary)),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: _countedWidth,
            child: Semantics(
              label: tr('Counted {name}', {'name': product.name}),
              child: TextField(
                key: ValueKey('count-${product.id}'),
                controller: controller,
                textAlign: TextAlign.right,
                keyboardType: product.allowsDecimals
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  product.allowsDecimals
                      ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                      : FilteringTextInputFormatter.digitsOnly,
                ],
                onChanged: (_) => onChanged(),
                style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary),
                decoration: InputDecoration(
                  hintText: '—',
                  isDense: true,
                  filled: true,
                  fillColor: colors.card,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: colors.accent, width: 1.5),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: _diffWidth,
            child: Align(
              alignment: Alignment.centerRight,
              child: diff == null
                  ? Text('—',
                      style: TextStyle(fontSize: 14.5, color: colors.textMuted))
                  : DetailTag(
                      label: diff == 0
                          ? tr('Matches')
                          : diff > 0
                              ? '+${formatQty(diff)}'
                              : formatQty(diff),
                      color: diff == 0 ? colors.success : colors.warning,
                      background:
                          diff == 0 ? colors.successSoft : colors.warningSoft,
                    ),
            ),
          ),
          if (wide)
            SizedBox(
              width: _valueWidth,
              child: Text(
                  product.costPrice > 0
                      ? formatTzs(expected * product.costPrice)
                      : '—',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 14.5, color: colors.textPrimary)),
            ),
        ],
      ),
    );
  }
}
