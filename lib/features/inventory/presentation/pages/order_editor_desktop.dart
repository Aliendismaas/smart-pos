part of 'order_editor_page.dart';

/// Writing an order on a computer: a window over the orders list, with
/// the supplier, date and note on top, a search box that also takes a
/// barcode scanner, and the items as a table. Same saving as on a phone.
class _DesktopOrderEditor extends StatelessWidget {
  final _OrderEditorPageState page;

  const _DesktopOrderEditor(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final size = MediaQuery.sizeOf(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final state = context.watch<InventoryCubit>().state;
    final low = p._low(products, state);
    final canSave = p._ready && !p._saving;
    void close() => context.goBack('/inventory/orders');
    void save() {
      if (canSave) p._save();
    }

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
                maxWidth: 1000,
                maxHeight: (size.height - 48).clamp(320, 1000),
              ),
              child: Material(
                key: const ValueKey('order-window'),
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
                      title: p._old?.number ?? tr('New order'),
                      onClose: close,
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(30, 4, 30, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            WindowSection(tr('Details')),
                            _OrderDetails(page: p),
                            WindowSection(tr('Items')),
                            if (low.isNotEmpty) ...[
                              _RunningLow(
                                count: low.length,
                                onAdd: () => p._addLow(low),
                              ),
                              const SizedBox(height: 12),
                            ],
                            ProductSearchBox(
                                keyPrefix: 'order', onPicked: p._add),
                            const SizedBox(height: 14),
                            _OrderLines(page: p),
                            const SizedBox(height: 10),
                            Text(
                              tr('Costs are only for you. They are not in the '
                                  'message to the supplier.'),
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: colors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _OrderFooter(
                      count: p._lines.length,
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

/// Supplier and delivery date side by side, the note under them.
class _OrderDetails extends StatelessWidget {
  final _OrderEditorPageState page;

  const _OrderDetails({required this.page});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final state = context.watch<InventoryCubit>().state;
    final suppliers = [
      ...state.suppliers,
      // One the order names that has been deleted since.
      if (p._supplier != null &&
          !state.suppliers.any((s) => s.id == p._supplier!.id))
        p._supplier!,
    ];
    final expected = p._expected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldPair(
          first: Labelled(
            label: tr('Supplier'),
            child: ChoiceBox(
              key: const ValueKey('order-supplier'),
              value: p._supplier?.name ?? tr('No supplier'),
              options: [
                ('', tr('No supplier')),
                for (final s in suppliers) (s.id, s.name),
              ],
              selected: p._supplier?.id ?? '',
              onPicked: (id) => p._set(() => p._supplier =
                  suppliers.where((s) => s.id == id).firstOrNull),
              newLabel: tr('New supplier'),
              onNew: () async {
                final added = await editSupplier(context);
                if (added != null) p._set(() => p._supplier = added);
              },
            ),
          ),
          second: Labelled(
            label: tr('Deliver by'),
            child: InkWell(
              key: const ValueKey('order-date'),
              onTap: p._pickDate,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: windowBox(colors),
                child: Row(
                  children: [
                    Icon(Icons.event_outlined,
                        size: 18, color: colors.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        expected == null
                            ? tr('No date')
                            : DateFormat('d MMM yyyy').format(expected),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: expected == null
                            ? windowFieldText(colors)
                                .copyWith(color: colors.textMuted)
                            : windowFieldText(colors),
                      ),
                    ),
                    if (expected != null)
                      Tooltip(
                        message: tr('Remove'),
                        child: InkWell(
                          key: const ValueKey('order-date-clear'),
                          onTap: () => p._set(() => p._expected = null),
                          borderRadius: BorderRadius.circular(8),
                          child: Icon(AppIcons.close,
                              size: 18, color: colors.textMuted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Labelled(
          label: tr('Note for the supplier'),
          child: TextField(
            key: const ValueKey('order-note'),
            controller: p._note,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            style: windowFieldText(colors),
            decoration: windowBox(colors, hint: tr('Optional')),
          ),
        ),
      ],
    );
  }
}

/// Products running low that are not on the order or coming already.
class _RunningLow extends StatelessWidget {
  final int count;
  final VoidCallback onAdd;

  const _RunningLow({required this.count, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      decoration: BoxDecoration(
        color: colors.warningSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.trending_down_rounded, size: 20, color: colors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              trn(count, '{n} product is running low',
                  '{n} products are running low'),
              style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary),
            ),
          ),
          TextButton.icon(
            key: const ValueKey('add-low'),
            onPressed: onAdd,
            icon: Icon(AppIcons.add, size: 18, color: colors.accent),
            label: Text(trn(count, 'Add {n} running low', 'Add {n} running low'),
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.accent)),
          ),
        ],
      ),
    );
  }
}

// Column widths of the items table.
const _qtyWidth = 110.0;
const _costWidth = 140.0;
const _totalWidth = 130.0;

/// The items on the order, one row each.
class _OrderLines extends StatelessWidget {
  final _OrderEditorPageState page;

  const _OrderLines({required this.page});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    if (p._lines.isEmpty) {
      return Container(
        key: const ValueKey('order-empty'),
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
            Text(tr('Search above to add what you want to order.'),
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
                SizedBox(width: _qtyWidth, child: head(tr('Quantity'))),
                const SizedBox(width: 12),
                SizedBox(width: _costWidth, child: head(tr('Unit cost'))),
                const SizedBox(width: 12),
                SizedBox(
                    width: _totalWidth, child: head(tr('Total'), end: true)),
                const SizedBox(width: 44),
              ],
            ),
          ),
          for (final (i, l) in p._lines.indexed) ...[
            Divider(height: 1, color: colors.divider),
            _OrderRow(
              key: ObjectKey(l),
              index: i,
              line: l,
              sold: p._sold[l.productId] ?? 0,
              onChanged: () => p._set(() {}),
              onRemove: () => p._set(() => p._lines.removeAt(i).dispose()),
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  final int index;
  final _Line line;
  final double sold;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  const _OrderRow({
    super.key,
    required this.index,
    required this.line,
    required this.sold,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = line.product;
    final decimal = p?.allowsDecimals ?? true;
    final qty = line.quantity;
    final cost = line.unitCost;
    final small = windowBox(colors).copyWith(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12));
    final detail = p == null
        ? tr('No longer in your products')
        : [
            stockLabel(p),
            if (sold > 0)
              tr('Sold {soldLately} in 30 days',
                  {'soldLately': qtyWithUnit(sold, p.unit)}),
          ].join(' · ');
    return Padding(
      key: ValueKey('order-line-$index'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          if (p != null)
            ProductThumb(product: p, size: 40)
          else
            IconChip(
              icon: AppIcons.products,
              color: colors.textMuted,
              background: colors.stepperBg,
              size: 40,
              iconSize: 20,
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
                const SizedBox(height: 2),
                Text(detail,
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
              key: ValueKey('order-qty-$index'),
              controller: line.qty,
              keyboardType: TextInputType.numberWithOptions(decimal: decimal),
              inputFormatters: [
                decimal
                    ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                    : FilteringTextInputFormatter.digitsOnly,
              ],
              textAlign: TextAlign.center,
              style: windowFieldText(colors),
              decoration: small,
              onChanged: (_) => onChanged(),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: _costWidth,
            child: TextField(
              key: ValueKey('order-cost-$index'),
              controller: line.cost,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              textAlign: TextAlign.end,
              style: windowFieldText(colors),
              decoration: small.copyWith(hintText: tr('Cost')),
              onChanged: (_) => onChanged(),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: _totalWidth,
            child: Text(
              qty > 0 && cost > 0 ? formatTzs(qty * cost) : '—',
              key: ValueKey('order-total-$index'),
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
              key: ValueKey('order-remove-$index'),
              tooltip: tr('Remove'),
              onPressed: onRemove,
              icon: Icon(AppIcons.close, size: 18, color: colors.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderFooter extends StatelessWidget {
  final int count;
  final double total;
  final VoidCallback onCancel;
  final VoidCallback? onSave;

  const _OrderFooter({
    required this.count,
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
              child: count == 0
                  ? Text(tr('No items yet'),
                      key: const ValueKey('order-summary'),
                      style: TextStyle(
                          fontSize: 15, color: colors.textSecondary))
                  : Text.rich(
                      key: const ValueKey('order-summary'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      TextSpan(children: [
                        TextSpan(
                            text:
                                '${trn(count, '{n} product', '{n} products')}  ·  ',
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
              key: const ValueKey('order-cancel'),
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
                key: const ValueKey('order-save'),
                onPressed: onSave,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(AppIcons.check, size: 18),
                label: Text(tr('Save order'),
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
