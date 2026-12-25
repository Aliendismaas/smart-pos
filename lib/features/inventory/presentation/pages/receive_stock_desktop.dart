part of 'receive_stock_page.dart';

/// Receiving a delivery on a computer: a window over the inventory page,
/// with the supplier and note on top, a search box that also takes a
/// barcode scanner, and the items as a table. Same saving as on a phone.
class _DesktopReceive extends StatelessWidget {
  final _ReceiveStockPageState page;

  const _DesktopReceive(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final size = MediaQuery.sizeOf(context);
    final order = p.widget.order;
    final units = p._units;
    final canSave = units > 0 && !p._saving;
    void close() => context.goBack('/inventory');
    void save() {
      if (canSave) p._save();
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): close,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
      },
      // Its own scope: a field that loses focus hands it to the window,
      // so the keys above still work.
      child: FocusScope(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 1080,
              maxHeight: (size.height - 48).clamp(320, 1000),
            ),
            child: Material(
              key: const ValueKey('receive-window'),
              color: colors.card,
              elevation: 18,
              shadowColor: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WindowHeader(
                    title: order?.number ?? tr('Receive stock'),
                    onClose: close,
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(30, 4, 30, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          WindowSection(tr('Details')),
                          _ReceiveDetails(page: p),
                          WindowSection(tr('Items')),
                          if (order != null) ...[
                            Text(
                              [
                                tr('Change the numbers to what really arrived. The '
                                    'rest stays on the order.'),
                                if (p._gone.isNotEmpty)
                                  tr('No longer in your products: {names}',
                                      {'names': p._gone.join(', ')}),
                              ].join(' '),
                              style: TextStyle(
                                  fontSize: 14,
                                  height: 1.4,
                                  color: colors.textSecondary),
                            ),
                            const SizedBox(height: 12),
                          ],
                          ProductSearchBox(keyPrefix: 'receive', onPicked: p._add),
                          const SizedBox(height: 14),
                          _ReceiveLines(page: p),
                          WindowSection(tr('Payment')),
                          ToggleRow(
                            key: const ValueKey('receive-drawer'),
                            title: tr('Paid from the cash drawer'),
                            subtitle:
                                tr('Shows as cash taken out at end of day'),
                            value: p._fromDrawer,
                            onChanged: (v) => p._set(() => p._fromDrawer = v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _ReceiveFooter(
                    units: units,
                    total: p._total,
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

/// Supplier and note side by side; where it goes when there are places.
class _ReceiveDetails extends StatelessWidget {
  final _ReceiveStockPageState page;

  const _ReceiveDetails({required this.page});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final state = context.watch<InventoryCubit>().state;
    final supplier = Labelled(
      label: tr('Supplier'),
      child: ChoiceBox(
        key: const ValueKey('receive-supplier'),
        value: p._supplier?.name ?? tr('No supplier'),
        options: [
          ('', tr('No supplier')),
          for (final s in state.suppliers) (s.id, s.name),
        ],
        selected: p._supplier?.id ?? '',
        onPicked: (id) => p._set(() => p._supplier =
            state.suppliers.where((s) => s.id == id).firstOrNull),
        newLabel: tr('New supplier'),
        onNew: () async {
          final added = await editSupplier(context);
          if (added != null) p._set(() => p._supplier = added);
        },
      ),
    );
    final note = Labelled(
      label: tr('Note'),
      child: TextField(
        key: const ValueKey('receive-note'),
        controller: p._note,
        textCapitalization: TextCapitalization.sentences,
        style: windowFieldText(colors),
        decoration: windowBox(colors, hint: tr('e.g. invoice number')),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldPair(first: supplier, second: note),
        if (state.places.isNotEmpty) ...[
          const SizedBox(height: 16),
          FieldPair(
            first: Labelled(
              label: tr('Where does it go?'),
              child: ChoiceBox(
                key: const ValueKey('receive-place'),
                value: StockPlace.label(p._place?.name),
                options: [
                  ('', StockPlace.label(null)),
                  for (final place in state.places)
                    (place.id, StockPlace.label(place.name)),
                ],
                selected: p._place?.id ?? '',
                onPicked: (id) => p._set(() => p._place =
                    state.places.where((s) => s.id == id).firstOrNull),
              ),
            ),
            second: const SizedBox.shrink(),
          ),
        ],
      ],
    );
  }
}

// Column widths of the items table.
const _qtyWidth = 110.0;
const _costWidth = 140.0;
const _expiryWidth = 190.0;
const _totalWidth = 130.0;

/// The items on the delivery, one row each.
class _ReceiveLines extends StatelessWidget {
  final _ReceiveStockPageState page;

  const _ReceiveLines({required this.page});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    if (p._lines.isEmpty) {
      return Container(
        key: const ValueKey('receive-empty'),
        padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
        decoration: BoxDecoration(
          color: colors.panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          children: [
            Icon(AppIcons.purchases, size: 30, color: colors.textMuted),
            const SizedBox(height: 10),
            Text(tr('No items yet'),
                style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
            const SizedBox(height: 4),
            Text(tr('Scan a barcode or search above to add what arrived.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: colors.textSecondary)),
          ],
        ),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      // Narrow: the expiry date goes under the product's name.
      final wide = box.maxWidth >= 760;
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          children: [
            _LinesHead(wide: wide),
            for (final (i, l) in p._lines.indexed) ...[
              Divider(height: 1, color: colors.divider),
              _LineRow(
                key: ObjectKey(l),
                index: i,
                line: l,
                wide: wide,
                now: p.widget.now,
                onChanged: () => p._set(() {}),
                onExpiry: () => p._editExpiry(l),
                onOtherDate: () => p._splitDate(i),
                onRemove: () => p._set(() => p._lines.removeAt(i).dispose()),
              ),
            ],
          ],
        ),
      );
    });
  }
}

class _LinesHead extends StatelessWidget {
  final bool wide;

  const _LinesHead({required this.wide});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Expanded(child: head(tr('Product'))),
          const SizedBox(width: 12),
          SizedBox(width: _qtyWidth, child: head(tr('Quantity'))),
          const SizedBox(width: 12),
          SizedBox(width: _costWidth, child: head(tr('Unit cost'))),
          if (wide) ...[
            const SizedBox(width: 12),
            SizedBox(width: _expiryWidth, child: head(tr('Expiry date'))),
          ],
          const SizedBox(width: 12),
          SizedBox(width: _totalWidth, child: head(tr('Total'), end: true)),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  final int index;
  final _Line line;
  final bool wide;
  final DateTime? now;
  final VoidCallback onChanged;
  final VoidCallback onExpiry;
  final VoidCallback onOtherDate;
  final VoidCallback onRemove;

  const _LineRow({
    super.key,
    required this.index,
    required this.line,
    required this.wide,
    required this.now,
    required this.onChanged,
    required this.onExpiry,
    required this.onOtherDate,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = line.product;
    final qty = line.quantity;
    final cost = line.unitCost;
    InputDecoration small({String? hint}) => windowBox(colors, hint: hint)
        .copyWith(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 12));
    final expiry = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExpiryButton(
          key: ValueKey('expiry-$index'),
          expiry: line.expiry,
          batchNo: line.batchNo,
          now: now,
          onTap: onExpiry,
        ),
        if (line.expiry != null)
          TextButton(
            key: ValueKey('receive-split-$index'),
            onPressed: onOtherDate,
            style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8)),
            child: Text(tr('Some have another date'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600)),
          ),
      ],
    );
    final row = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ProductThumb(product: p, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
                const SizedBox(height: 2),
                Text(tr('Now: {p}', {'p': stockLabel(p)}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 13, color: colors.textSecondary)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: _qtyWidth,
            child: TextField(
              key: ValueKey('receive-qty-$index'),
              controller: line.qty,
              keyboardType:
                  TextInputType.numberWithOptions(decimal: p.allowsDecimals),
              inputFormatters: [
                p.allowsDecimals
                    ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                    : FilteringTextInputFormatter.digitsOnly,
              ],
              textAlign: TextAlign.center,
              style: windowFieldText(colors),
              decoration: small(),
              onChanged: (_) => onChanged(),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: _costWidth,
            child: TextField(
              key: ValueKey('receive-cost-$index'),
              controller: line.cost,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              textAlign: TextAlign.end,
              style: windowFieldText(colors),
              decoration: small(hint: tr('Cost')),
              onChanged: (_) => onChanged(),
            ),
          ),
          if (wide) ...[
            const SizedBox(width: 12),
            SizedBox(width: _expiryWidth, child: expiry),
          ],
          const SizedBox(width: 12),
          SizedBox(
            width: _totalWidth,
            child: Text(
              qty > 0 && cost > 0 ? formatTzs(qty * cost) : '—',
              key: ValueKey('receive-total-$index'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary),
            ),
          ),
          SizedBox(
            width: 44,
            child: IconButton(
              key: ValueKey('receive-remove-$index'),
              tooltip: tr('Remove'),
              onPressed: onRemove,
              icon: Icon(AppIcons.close, size: 18, color: colors.textMuted),
            ),
          ),
        ],
      );
    return Padding(
      key: ValueKey('receive-line-$index'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: wide
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                // Narrow: the date on its own line, under the name.
                Padding(
                  padding: const EdgeInsets.only(left: 52, top: 6),
                  child: expiry,
                ),
              ],
            ),
    );
  }
}

class _ReceiveFooter extends StatelessWidget {
  final double units;
  final double total;
  final VoidCallback onCancel;
  final VoidCallback? onSave;

  const _ReceiveFooter({
    required this.units,
    required this.total,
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
              child: units <= 0
                  ? Text(tr('No items yet'),
                      key: const ValueKey('receive-summary'),
                      style: TextStyle(
                          fontSize: 15, color: colors.textSecondary))
                  : Text.rich(
                      key: const ValueKey('receive-summary'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      TextSpan(children: [
                        TextSpan(
                            text: '${formatQty(units)} ${tr('units')}  ·  ',
                            style: TextStyle(color: colors.textSecondary)),
                        TextSpan(
                            text: formatTzs(total),
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary)),
                      ]),
                      style: const TextStyle(fontSize: 15),
                    ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              key: const ValueKey('receive-cancel'),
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
                key: const ValueKey('receive-save'),
                onPressed: onSave,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(AppIcons.receive, size: 18),
                label: Text(tr('Receive stock'),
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
