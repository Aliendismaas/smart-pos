part of 'product_page.dart';

/// One product on a computer: name and actions on top, four totals, then
/// the details beside the code, sales and history.
class _DesktopProduct extends StatelessWidget {
  final ProductPage page;
  final Product product;

  const _DesktopProduct({required this.page, required this.product});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    final staff = StaffSession.instance;
    final canEdit = staff.can(Permission.manageProducts);
    final profit = p.unitProfit;
    final details = _DesktopDetails(page: page, product: p);
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.barcode.isNotEmpty) ...[
          _CodeCard(product: p, onCopy: () => page._copy(context, p)),
          const SizedBox(height: 16),
        ],
        if (staff.can(Permission.viewReports)) ...[
          _SalesCard(product: p),
          const SizedBox(height: 16),
        ],
        _DesktopHistory(
            product: p, canSeeAll: staff.can(Permission.manageStock)),
      ],
    );
    return Scaffold(
      backgroundColor: colors.panel,
      body: LayoutBuilder(builder: (context, box) {
        final twoColumns = box.maxWidth >= 980;
        return ListView(
          key: const ValueKey('product-page'),
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
          children: [
            _DesktopHeader(page: page, product: p, canEdit: canEdit),
            const SizedBox(height: 20),
            TotalGrid(children: [
              TotalCard(
                key: const ValueKey('product-price'),
                icon: AppIcons.price,
                title: tr('Price'),
                value: formatTzs(p.price),
                note: p.unit.isEmpty || p.unit == 'Piece'
                    ? null
                    : tr('per {unit}', {'unit': unitLabel(p.unit).toLowerCase()}),
                color: colors.accent,
                tinted: true,
              ),
              TotalCard(
                key: const ValueKey('product-stock'),
                icon: AppIcons.stock,
                title: tr('Stock'),
                value: p.trackStock ? qtyWithUnit(p.stock, p.unit) : '—',
                note: !p.trackStock
                    ? tr('Not counted')
                    : p.isOutOfStock
                        ? tr('Out of stock')
                        : p.isLowStock
                            ? tr('Low stock')
                            : tr('Alert at {qty}',
                                {'qty': qtyWithUnit(p.alertLevel, p.unit)}),
                color: p.isOutOfStock
                    ? colors.danger
                    : p.isLowStock
                        ? colors.warning
                        : colors.success,
                tinted: p.isOutOfStock || p.isLowStock,
              ),
              TotalCard(
                key: const ValueKey('product-margin'),
                icon: AppIcons.trend,
                title: tr('Margin / unit'),
                value: profit == null ? '—' : formatTzs(profit),
                note: p.costPrice > 0
                    ? tr('Cost {amount}', {'amount': formatTzs(p.costPrice)})
                    : tr('No cost price'),
                color: profit != null && profit < 0
                    ? colors.danger
                    : colors.accent,
                tinted: profit != null && profit < 0,
              ),
              TotalCard(
                key: const ValueKey('product-value'),
                icon: AppIcons.wallet,
                title: tr('Stock value'),
                value: p.trackStock && p.costPrice > 0
                    ? formatTzs(p.stock * p.costPrice)
                    : '—',
                note: tr('At cost price'),
                color: colors.accent,
              ),
            ]),
            const SizedBox(height: 20),
            if (twoColumns)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: details),
                  const SizedBox(width: 20),
                  Expanded(flex: 4, child: side),
                ],
              )
            else ...[
              details,
              const SizedBox(height: 16),
              side,
            ],
          ],
        );
      }),
    );
  }
}

/// A white card with a title, the desktop way.
class _Panel extends StatelessWidget {
  final String title;
  final Widget? action;
  final Widget child;
  final EdgeInsets padding;

  const _Panel({
    required this.title,
    required this.child,
    this.action,
    this.padding = const EdgeInsets.fromLTRB(22, 0, 22, 18),
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary)),
                ),
                if (action != null) action!,
              ],
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class _DesktopHeader extends StatelessWidget {
  final ProductPage page;
  final Product product;
  final bool canEdit;

  const _DesktopHeader(
      {required this.page, required this.product, required this.canEdit});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    final sub = [
      if (p.category.isNotEmpty) p.category,
      if (p.barcode.isNotEmpty) p.barcode,
    ].join(' · ');
    // Measured, not guessed: Swahili labels are longer than English ones.
    final family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    double measure(String text, double size) {
      final painter = TextPainter(
        text: TextSpan(
            text: text,
            style: TextStyle(
                fontFamily: family,
                fontSize: size,
                fontWeight: FontWeight.w600)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final labels = [
      if (canEdit) tr('Print label'),
      tr('Share'),
      if (p.barcode.isNotEmpty) ...[tr('Copy code'), tr('Print QR')],
    ];
    // Icon 18, gap 8, padding 2 × 14, a divider; the border.
    final toolsWide = labels.fold<double>(
            2, (sum, l) => sum + measure(l, 14.5) + 18 + 8 + 28 + 1) +
        8;
    // Delete, Edit and Add to cart with their gaps.
    final rightWidth = (canEdit
            ? 10 + 46 + 10 + measure(tr('Edit'), 15) + 18 + 8 + 32 + 4
            : 0) +
        10 + measure(tr('Add to cart'), 15) + 18 + 8 + 36 + 4;
    return LayoutBuilder(builder: (context, box) {
      // One line when the name still gets room, else buttons go under it;
      // they lose their labels only if even that line is short.
      const minTitle = 64 + 16 + 260 + 12;
      final twoLines =
          box.maxWidth < minTitle + toolsWide + rightWidth;
      final compact = twoLines &&
          box.maxWidth < toolsWide + rightWidth + 24;
      Widget tool(String key, IconData icon, String label, VoidCallback onTap) {
        final button = InkWell(
          key: ValueKey(key),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 14, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: colors.accent),
                if (!compact) ...[
                  const SizedBox(width: 8),
                  Text(label,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                ],
              ],
            ),
          ),
        );
        return compact ? Tooltip(message: label, child: button) : button;
      }

      final tools = [
        if (canEdit)
          tool('product-label', AppIcons.price, tr('Print label'),
              () => context.push('/products/labels', extra: [p.id])),
        tool('product-share', AppIcons.share, tr('Share'),
            () => page._share(context, p)),
        if (p.barcode.isNotEmpty) ...[
          tool('product-copy', AppIcons.copy, tr('Copy code'),
              () => page._copy(context, p)),
          tool('product-qr', AppIcons.qr, tr('Print QR'),
              () => ProductLabelPrinter.qr(context, p)),
        ],
      ];
      final title = Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ProductThumb(product: p, size: 52),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: colors.textPrimary)),
                if (sub.isNotEmpty)
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14.5, color: colors.textSecondary)),
              ],
            ),
          ),
        ],
      );
      final buttons = [
          Container(
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < tools.length; i++) ...[
                    if (i > 0) VerticalDivider(width: 1, color: colors.border),
                    tools[i],
                  ],
                ],
              ),
            ),
          ),
          if (canEdit) ...[
            const SizedBox(width: 10),
            IconButton(
              key: const ValueKey('product-delete'),
              tooltip: tr('Delete product'),
              style: IconButton.styleFrom(
                backgroundColor: colors.dangerSoft,
                minimumSize: const Size(46, 46),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => deleteProduct(context, p),
              icon: Icon(AppIcons.delete, size: 19, color: colors.danger),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('product-edit'),
              onPressed: () =>
                  context.push('/products/edit/${p.id}', extra: p),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
                backgroundColor: colors.card,
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: Icon(AppIcons.edit, size: 18, color: colors.accent),
              label: Text(tr('Edit'),
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ],
          const SizedBox(width: 10),
          FilledButton.icon(
            key: const ValueKey('product-cart'),
            onPressed: () => addToCart(context, p),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(AppIcons.cart, size: 18, color: Colors.white),
            label: Text(tr('Add to cart'),
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ),
      ];
      if (twoLines) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            title,
            const SizedBox(height: 16),
            Row(children: [buttons.first, const Spacer(), ...buttons.skip(1)]),
          ],
        );
      }
      return Row(children: [
        Expanded(child: title),
        const SizedBox(width: 12),
        ...buttons,
      ]);
    });
  }
}

/// The product's facts in two columns, then the food label.
class _DesktopDetails extends StatelessWidget {
  final ProductPage page;
  final Product product;

  const _DesktopDetails({required this.page, required this.product});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    final facts = <(IconData, String, String)>[
      (
        AppIcons.price,
        tr('Category'),
        p.category.isEmpty ? tr('No category') : p.category
      ),
      (AppIcons.weight, tr('Sold by'), unitLabel(p.unit)),
      (AppIcons.barcode, tr('Product code'), p.barcode.isEmpty ? '—' : p.barcode),
      (
        AppIcons.tracked,
        tr('Tracks stock'),
        p.trackStock ? tr('Yes') : tr('No')
      ),
      (
        AppIcons.bell,
        tr('Low-stock alert'),
        p.trackStock
            ? tr('At {qty}', {'qty': qtyWithUnit(p.alertLevel, p.unit)})
            : tr('Off')
      ),
      if (p.hasWholesale)
        (AppIcons.percent, tr('Wholesale price'), formatTzs(p.wholesalePrice)),
      if (p.mrp > 0) (AppIcons.note, 'MRP', formatTzs(p.mrp)),
      if (p.hasPack)
        (
          AppIcons.layers,
          '${unitLabel(p.packName)} (${formatQty(p.packSize)})',
          formatTzs(p.packPriceFor())
        ),
      if (p.shelf.isNotEmpty) (AppIcons.places, tr('Shelf'), p.shelf),
      if (p.addedAt case final DateTime added)
        (
          AppIcons.calendar,
          tr('Added on'),
          DateFormat('d MMM y').format(added)
        ),
    ];
    final description = p.description.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          title: tr('Details'),
          child: LayoutBuilder(builder: (context, box) {
            final perRow = box.maxWidth >= 640 ? 2 : 1;
            final width = (box.maxWidth - 16 * (perRow - 1)) / perRow;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 16,
                  children: [
                    for (final (icon, label, value) in facts)
                      SizedBox(
                        width: width,
                        child: _Fact(icon: icon, label: label, value: value),
                      ),
                  ],
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(tr('Description'),
                      style: TextStyle(
                          fontSize: 13.5, color: colors.textSecondary)),
                  const SizedBox(height: 4),
                  Text(description,
                      style: TextStyle(
                          fontSize: 15,
                          height: 1.45,
                          color: colors.textPrimary)),
                ],
              ],
            );
          }),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                MenuTile(
                  key: const ValueKey('food-label'),
                  icon: AppIcons.food,
                  title: tr('Food label details'),
                  subtitle: ProductPage._foodSummary(p.foodLabel),
                  onTap: () => context.push('/products/view/${p.id}/food'),
                ),
                if (p.foodLabel != null)
                  MenuTile(
                    icon: AppIcons.printer,
                    title: tr('Print food label'),
                    onTap: () => ProductLabelPrinter.food(context, p),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _Fact({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        children: [
          IconChip(icon: icon),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14.5, color: colors.textSecondary)),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

/// A QR code a phone can scan off the screen, with the code under it.
class _CodeCard extends StatelessWidget {
  final Product product;
  final VoidCallback onCopy;

  const _CodeCard({required this.product, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    return _Panel(
      title: tr('Product code'),
      action: IconButton(
        tooltip: tr('Copy code'),
        onPressed: onCopy,
        icon: Icon(AppIcons.copy, size: 18, color: colors.textSecondary),
      ),
      child: Row(
        children: [
          // Dark on white in both themes, so it scans.
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: BarcodeWidget(
              barcode: Barcode.qrCode(),
              data: p.barcode,
              width: 96,
              height: 96,
              drawText: false,
              errorBuilder: (_, __) => const SizedBox.square(
                  dimension: 96,
                  child: Icon(AppIcons.qr, color: Colors.black54)),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(p.barcode,
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: colors.textPrimary)),
                const SizedBox(height: 6),
                Text(tr('Scan it with a phone to find this product.'),
                    style: TextStyle(
                        fontSize: 13.5, color: colors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Units sold and what they brought in.
class _SalesCard extends StatelessWidget {
  final Product product;

  const _SalesCard({required this.product});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final sales = context.select((SalesBloc b) => b.state.allSales);
    final sold = ProductSales.of(product.id, sales);
    Widget figure(String key, String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 13.5, color: colors.textSecondary)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    key: ValueKey(key),
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: colors.textPrimary)),
              ),
            ],
          ),
        );
    return _Panel(
      title: tr('Sales'),
      child: Row(
        children: [
          figure('product-units', tr('Units sold'), formatQty(sold.units)),
          const SizedBox(width: 16),
          figure('product-revenue', tr('Revenue'), formatTzs(sold.revenue)),
        ],
      ),
    );
  }
}

/// The latest sales, deliveries and counts of this product.
class _DesktopHistory extends StatelessWidget {
  final Product product;
  final bool canSeeAll;

  const _DesktopHistory({required this.product, required this.canSeeAll});

  static const _shown = 6;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final id = product.id;
    final moves = context.select((InventoryCubit c) => c.state.moves);
    final sales = context.select((SalesBloc b) => b.state.allSales);
    final events = StockEvent.merge(
      [...moves.where((m) => m.productId == id)],
      [...sales.where((s) => s.items.any((i) => i.productId == id))],
    ).where((e) => e.productId == id).toList();
    return _Panel(
      title: tr('History'),
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      action: canSeeAll && events.length > _shown
          ? TextButton(
              onPressed: () => context.push(Uri(
                  path: '/inventory/history',
                  queryParameters: {'q': product.name}).toString()),
              child: Text(tr('View all')),
            )
          : null,
      child: events.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
              child: Text(
                  tr('Sales, deliveries and counts of this product will '
                      'show here.'),
                  style:
                      TextStyle(fontSize: 14, color: colors.textSecondary)),
            )
          : Column(
              children: [
                for (final e in events.take(_shown))
                  StockEventRow(event: e, showDate: true, showName: false),
              ],
            ),
    );
  }
}
