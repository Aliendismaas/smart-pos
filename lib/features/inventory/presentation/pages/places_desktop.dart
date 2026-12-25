part of 'places_page.dart';

typedef _Held = ({Product product, double quantity});

double _valueOf(List<_Held> stock) =>
    stock.fold(0.0, (sum, s) => sum + s.quantity * s.product.costPrice);

/// Every place stock is kept on a computer: totals, then a card per place.
class _DesktopPlaces extends StatelessWidget {
  final PlacesPage page;
  final PlacesBook book;
  final List<Product> products;

  const _DesktopPlaces(
      {required this.page, required this.book, required this.products});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final shop = book.stockIn(null, products);
    final others = [
      for (final p in book.places) (p, book.stockIn(p.id, products)),
    ];
    final outside = others.fold(0.0, (sum, o) => sum + _valueOf(o.$2));
    final all = _valueOf(shop) + outside;

    return Scaffold(
      backgroundColor: colors.panel,
      body: ListView(
        key: const ValueKey('places-page'),
        primary: false,
        padding: const EdgeInsets.fromLTRB(28, 22, 28, 32),
        children: [
          DesktopPageHeader(
            icon: AppIcons.places,
            title: tr('Stock places'),
            actions: [
              if (!book.isEmpty)
                BarAction(
                  key: const ValueKey('move-stock'),
                  icon: AppIcons.moved,
                  label: tr('Move stock'),
                  onTap: () => context.push('/inventory/move'),
                ),
            ],
            primary: BarAction(
              key: const ValueKey('add-place'),
              icon: AppIcons.add,
              label: tr('Add place'),
              onTap: () => page._add(context),
            ),
          ),
          const SizedBox(height: 20),
          TotalGrid(children: [
            TotalCard(
              key: const ValueKey('places-count'),
              icon: AppIcons.places,
              title: tr('Places'),
              value: '${book.places.length + 1}',
              note: tr('The shop and {n} more', {'n': book.places.length}),
              color: colors.accent,
              tinted: true,
            ),
            TotalCard(
              key: const ValueKey('places-value'),
              icon: AppIcons.wallet,
              title: tr('Stock value'),
              value: formatTzs(all),
              note: tr('At cost price'),
              color: colors.accent,
            ),
            TotalCard(
              key: const ValueKey('places-shop'),
              icon: AppIcons.shop,
              title: tr('In the shop'),
              value: formatTzs(_valueOf(shop)),
              note: trn(shop.length, '{n} product', '{n} products'),
              color: colors.success,
            ),
            TotalCard(
              key: const ValueKey('places-outside'),
              icon: Icons.warehouse_outlined,
              title: tr('Kept elsewhere'),
              value: formatTzs(outside),
              note: tr('Bring it over before it runs out in the shop'),
              color: colors.warning,
            ),
          ]),
          const SizedBox(height: 20),
          LayoutBuilder(builder: (context, box) {
            final columns = box.maxWidth >= 1150
                ? 3
                : box.maxWidth >= 700
                    ? 2
                    : 1;
            const gap = 16.0;
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(
                  width: width,
                  child: _PlaceCard(place: null, stock: shop),
                ),
                for (final (p, stock) in others)
                  SizedBox(
                    width: width,
                    child: _PlaceCard(place: p, stock: stock),
                  ),
                if (book.isEmpty)
                  SizedBox(
                    width: width,
                    child: _AddPlaceCard(onTap: () => page._add(context)),
                  ),
              ],
            );
          }),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(AppIcons.info, size: 18, color: colors.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Sales always come out of the shop, so record what you '
                      'bring over from a store.'),
                  style: TextStyle(fontSize: 14, color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlaceCard extends StatelessWidget {
  final StockPlace? place;
  final List<_Held> stock;

  const _PlaceCard({required this.place, required this.stock});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final id = place?.id ?? 'shop';
    final value = _valueOf(stock);
    final units = stock.fold(0.0, (sum, s) => sum + s.quantity);
    Widget figure(String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary)),
              const SizedBox(height: 2),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
            ],
          ),
        );
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('place-$id'),
        onTap: () => context.push('/inventory/places/$id'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconChip(
                    icon: place == null
                        ? Icons.storefront_outlined
                        : Icons.warehouse_outlined,
                    color: place == null ? colors.success : colors.accent,
                    background:
                        place == null ? colors.successSoft : colors.accentSoft,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(StockPlace.label(place?.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary)),
                        Text(
                            place == null
                                ? tr('Where sales come from')
                                : stock.isEmpty
                                    ? tr('Empty')
                                    : trn(stock.length, '{n} product',
                                        '{n} products'),
                            style: TextStyle(
                                fontSize: 13.5,
                                color: colors.textSecondary)),
                      ],
                    ),
                  ),
                  Icon(AppIcons.forward, size: 18, color: colors.textMuted),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: colors.divider),
              const SizedBox(height: 14),
              Row(
                children: [
                  figure(tr('Products'), '${stock.length}'),
                  figure(tr('Units'), formatQty(units)),
                  figure(tr('Value'), formatTzs(value)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddPlaceCard extends StatelessWidget {
  final VoidCallback onTap;

  const _AddPlaceCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('add-place-card'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              IconChip(
                  icon: AppIcons.add,
                  color: colors.accent,
                  background: colors.accentSoft),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Add place'),
                        style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                    Text(
                        tr('Do you also keep stock in a store room or a '
                            'godown? Add it here to see how much is where, '
                            'and what to bring to the shop.'),
                        style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: colors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What is in one place on a computer: totals and a table of its stock.
class _DesktopPlace extends StatelessWidget {
  final _PlacePageState state;
  final StockPlace? place;
  final PlacesBook book;
  final List<_Held> stock;
  final List<_Held> shown;
  final double value;

  const _DesktopPlace({
    required this.state,
    required this.place,
    required this.book,
    required this.stock,
    required this.shown,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final place = this.place;
    final units = stock.fold(0.0, (sum, s) => sum + s.quantity);
    final low = stock.where((s) => s.product.isLowStock).length;
    TextStyle cell({bool bold = false, Color? color}) => TextStyle(
        fontSize: 14.5,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: color ?? colors.textPrimary);

    final table = DetailPanel(
      key: const ValueKey('place-stock'),
      title: tr('Stock here'),
      action: stock.length > 6
          ? SizedBox(
              width: 280,
              child: TableSearchBox(
                key: const ValueKey('place-search'),
                controller: state._search,
                hint: tr('Search name or barcode'),
                onChanged: state._searchChanged,
              ),
            )
          : null,
      padding: EdgeInsets.zero,
      child: stock.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
              child: EmptyState(
                icon: Icons.inventory_2_outlined,
                title: tr('Nothing here yet'),
                message: place == null
                    ? null
                    : tr('Move stock here from the shop, or choose this '
                        'place when a delivery arrives.'),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TableHead(columns: [
                  (tr('Product'), null, false),
                  (tr('Here'), 120, true),
                  (tr('Elsewhere'), 220, true),
                  (tr('Value'), 140, true),
                ], padding: const EdgeInsets.fromLTRB(22, 4, 22, 10)),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
                    child: Text(tr('Nothing matches'),
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textSecondary)),
                  ),
                for (final s in shown)
                  Container(
                    key: ValueKey('place-row-${s.product.id}'),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: colors.divider)),
                    ),
                    padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.product.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: cell(bold: true)),
                              if (s.product.barcode.isNotEmpty)
                                Text(s.product.barcode,
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: colors.textSecondary)),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 120,
                          child: Text(
                              qtyWithUnit(s.quantity, s.product.unit),
                              textAlign: TextAlign.right,
                              style: cell(bold: true)),
                        ),
                        SizedBox(
                          width: 220,
                          child: Text(
                              [
                                for (final p in <StockPlace?>[
                                  null,
                                  ...book.places
                                ])
                                  if (p?.id != place?.id &&
                                      book.quantity(s.product, p?.id) > 0)
                                    '${StockPlace.label(p?.name)}: '
                                        '${formatQty(book.quantity(s.product, p?.id))}',
                              ].join(' · ').ifEmpty('—'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  color: colors.textSecondary)),
                        ),
                        SizedBox(
                          width: 140,
                          child: Text(
                              s.product.costPrice > 0
                                  ? formatTzs(s.quantity * s.product.costPrice)
                                  : '—',
                              textAlign: TextAlign.right,
                              style: cell()),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );

    return DetailScaffold(
      listKey: const ValueKey('place-page'),
      header: DetailHeader(
        title: StockPlace.label(place?.name),
        backTo: '/inventory/places',
        actions: [
          BarAction(
            key: const ValueKey('place-count'),
            icon: AppIcons.count,
            label: tr('Stock count'),
            onTap: () => context.push('/inventory/count', extra: place),
          ),
          if (place != null)
            BarAction(
              key: const ValueKey('place-rename'),
              icon: AppIcons.edit,
              label: tr('Rename'),
              onTap: () => state._rename(place),
            ),
        ],
        danger: place == null
            ? null
            : BarAction(
                key: const ValueKey('place-remove'),
                icon: AppIcons.delete,
                label: stock.isEmpty
                    ? tr('Remove this place')
                    : tr('Move its stock out first'),
                onTap: stock.isEmpty ? () => state._remove(place) : null,
              ),
        primary: stock.isNotEmpty
            ? BarAction(
                key: const ValueKey('place-move'),
                icon: AppIcons.moved,
                label: tr('Move'),
                onTap: () => context.push('/inventory/move',
                    extra: MoveStart(from: place)),
              )
            : place != null
                ? BarAction(
                    key: const ValueKey('place-move-here'),
                    icon: AppIcons.moved,
                    label: tr('Move stock here'),
                    onTap: () => context.push('/inventory/move',
                        extra: MoveStart(to: place)),
                  )
                : null,
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('place-products'),
            icon: AppIcons.stock,
            title: tr('Products'),
            value: '${stock.length}',
            note: tr('{qty} units', {'qty': formatQty(units)}),
            color: colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('place-value'),
            icon: AppIcons.wallet,
            title: tr('Stock value'),
            value: formatTzs(value),
            note: tr('At cost price'),
            color: colors.accent,
          ),
          TotalCard(
            key: const ValueKey('place-low'),
            icon: AppIcons.warning,
            title: tr('Running low'),
            value: '$low',
            note: tr('In the shop'),
            color: low > 0 ? colors.warning : colors.success,
            tinted: low > 0,
          ),
        ]),
        const SizedBox(height: 20),
        table,
      ],
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
