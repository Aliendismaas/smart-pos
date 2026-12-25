part of 'move_stock_page.dart';

/// Moving stock on a computer: a window over the page it was opened from,
/// with where from and to side by side, a search box that also takes a
/// barcode scanner, and the items as a table.
class _DesktopMove extends StatelessWidget {
  final _MoveStockPageState page;
  final PlacesBook book;
  final double Function(Product) there;
  final double units;
  final bool ready;
  final List<({Product product, double quantity})> rest;

  const _DesktopMove({
    required this.page,
    required this.book,
    required this.there,
    required this.units,
    required this.ready,
    required this.rest,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final size = MediaQuery.sizeOf(context);
    final canSave = ready && !p._saving;
    void close() => context.goBack('/inventory/places');
    void save() {
      if (canSave) p._save();
    }

    final places = <(String, String)>[
      ('', StockPlace.label(null)),
      for (final place in book.places) (place.id, place.name),
    ];
    StockPlace? placeOf(String id) =>
        id.isEmpty ? null : book.places.where((x) => x.id == id).firstOrNull;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): close,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
      },
      child: FocusScope(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 900,
                maxHeight: (size.height - 48).clamp(320, 1000),
              ),
              child: Material(
                key: const ValueKey('move-window'),
                color: colors.card,
                elevation: 18,
                shadowColor: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WindowHeader(title: tr('Move stock'), onClose: close),
                    Flexible(
                      child: book.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(30, 8, 30, 30),
                              child: EmptyState(
                                icon: Icons.warehouse_outlined,
                                title: tr('All your stock is in the shop'),
                                message: tr('Add a store room or a godown '
                                    'first, then move stock to it.'),
                              ),
                            )
                          : SingleChildScrollView(
                              padding:
                                  const EdgeInsets.fromLTRB(30, 4, 30, 24),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  WindowSection(tr('Where')),
                                  FieldPair(
                                    first: Labelled(
                                      label: tr('From'),
                                      child: ChoiceBox(
                                        key: const ValueKey('move-from'),
                                        value: StockPlace.label(p._from?.name),
                                        options: places,
                                        selected: p._from?.id ?? '',
                                        onPicked: (id) =>
                                            p._setFrom(placeOf(id)),
                                      ),
                                    ),
                                    second: Labelled(
                                      label: tr('To'),
                                      child: ChoiceBox(
                                        key: const ValueKey('move-to'),
                                        value: StockPlace.label(p._to?.name),
                                        options: places,
                                        selected: p._to?.id ?? '',
                                        onPicked: (id) => p._setTo(placeOf(id)),
                                      ),
                                    ),
                                  ),
                                  WindowSection(tr('Items')),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ProductSearchBox(
                                          keyPrefix: 'move',
                                          onPicked: (x) =>
                                              p._addProduct(x, book),
                                        ),
                                      ),
                                      if (rest.isNotEmpty) ...[
                                        const SizedBox(width: 12),
                                        OutlinedButton.icon(
                                          key: const ValueKey('move-all'),
                                          onPressed: () => p._set(() {
                                            for (final s in rest) {
                                              p._lines.add(
                                                  _Line(s.product, s.quantity));
                                            }
                                          }),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 50),
                                            side: BorderSide(
                                                color: colors.border),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                          ),
                                          icon: Icon(
                                              Icons.playlist_add_rounded,
                                              size: 19,
                                              color: colors.accent),
                                          label: Text(
                                              tr('Add everything in {place}',
                                                  {'place': p._from!.name}),
                                              style: TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.textPrimary)),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  _MoveLines(page: p, there: there),
                                  const SizedBox(height: 18),
                                  Labelled(
                                    label: tr('Note'),
                                    child: TextField(
                                      key: const ValueKey('move-note'),
                                      controller: p._note,
                                      minLines: 1,
                                      maxLines: 3,
                                      textCapitalization:
                                          TextCapitalization.sentences,
                                      style: windowFieldText(colors),
                                      decoration: windowBox(colors,
                                          hint: tr('Optional')),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                    _MoveFooter(
                      units: units,
                      to: StockPlace.label(p._to?.name),
                      onCancel: close,
                      onSave: canSave ? save : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _hereWidth = 150.0;
const _moveWidth = 120.0;

class _MoveLines extends StatelessWidget {
  final _MoveStockPageState page;
  final double Function(Product) there;

  const _MoveLines({required this.page, required this.there});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final from = StockPlace.label(p._from?.name);
    if (p._lines.isEmpty) {
      return Container(
        key: const ValueKey('move-empty'),
        padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
        decoration: BoxDecoration(
          color: colors.panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          children: [
            Icon(AppIcons.moved, size: 30, color: colors.textMuted),
            const SizedBox(height: 10),
            Text(tr('No items yet'),
                style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
            const SizedBox(height: 4),
            Text(tr('Search above, or scan, to add what you are moving.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: colors.textSecondary)),
          ],
        ),
      );
    }
    Widget head(String text, {bool end = false}) => Text(
          text.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: end ? TextAlign.end : TextAlign.start,
          style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
              color: colors.textMuted),
        );
    final small = windowBox(colors).copyWith(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              children: [
                Expanded(child: head(tr('Product'))),
                const SizedBox(width: 12),
                SizedBox(
                    width: _hereWidth,
                    child: head(tr('In {place}', {'place': from}), end: true)),
                const SizedBox(width: 16),
                SizedBox(width: _moveWidth, child: head(tr('Move'))),
                const SizedBox(width: 44),
              ],
            ),
          ),
          for (final (i, l) in p._lines.indexed) ...[
            Divider(height: 1, color: colors.divider),
            Padding(
              key: ValueKey('move-line-$i'),
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  ProductThumb(product: l.product, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.product.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary)),
                        if (l.quantity > there(l.product))
                          Text(tr('More than there is'),
                              style: TextStyle(
                                  fontSize: 13, color: colors.danger)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: _hereWidth,
                    child: Text(
                        qtyWithUnit(there(l.product), l.product.unit),
                        textAlign: TextAlign.end,
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textSecondary)),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: _moveWidth,
                    child: TextField(
                      key: ValueKey('move-qty-$i'),
                      controller: l.qty,
                      keyboardType: TextInputType.numberWithOptions(
                          decimal: l.product.allowsDecimals),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(
                            l.product.allowsDecimals ? r'[0-9.,]' : r'[0-9]')),
                      ],
                      onChanged: (_) => p._set(() {}),
                      style: windowFieldText(colors),
                      decoration: small,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: ValueKey('move-remove-$i'),
                    tooltip: tr('Remove'),
                    onPressed: () => p._set(() {
                      p._lines.removeAt(i);
                      l.qty.dispose();
                    }),
                    icon: Icon(AppIcons.close,
                        size: 18, color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MoveFooter extends StatelessWidget {
  final double units;
  final String to;
  final VoidCallback onCancel;
  final VoidCallback? onSave;

  const _MoveFooter({
    required this.units,
    required this.to,
    required this.onCancel,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    const label = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 14, 24, 16),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                key: const ValueKey('move-summary'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                TextSpan(children: [
                  TextSpan(
                      text: trnQty(units, '{n} unit', '{n} units'),
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary)),
                  TextSpan(
                      text: '  ·  ${tr('to {place}', {'place': to})}',
                      style: TextStyle(color: colors.textSecondary)),
                ]),
                style: const TextStyle(fontSize: 15),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              key: const ValueKey('move-cancel'),
              onPressed: onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(tr('Cancel'), style: label),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: 'Ctrl+S',
              child: FilledButton.icon(
                key: const ValueKey('move-save'),
                onPressed: onSave,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: Icon(AppIcons.moved,
                    size: 18, color: onSave == null ? null : Colors.white),
                label: Text(tr('Move'),
                    style: label.copyWith(
                        color: onSave == null ? null : Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
