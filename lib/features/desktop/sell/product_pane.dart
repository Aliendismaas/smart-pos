import 'package:flutter/material.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/qty.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/widgets/product_thumb.dart';
import '../desktop_sidebar.dart';

/// The products [query] finds in [category] (null: all), names that start
/// with it first. The order doesn't follow the cart, so cards stay put.
List<Product> findProducts(List<Product> products, String query,
    {String? category}) {
  final q = query.trim().toLowerCase();
  final found = [
    for (final p in products)
      if ((category == null || p.category.trim() == category) &&
          (q.isEmpty ||
              p.name.toLowerCase().contains(q) ||
              p.barcode.toLowerCase().contains(q)))
        p,
  ];
  found.sort((a, b) {
    if (q.isNotEmpty) {
      final aStarts = a.name.toLowerCase().startsWith(q);
      final bStarts = b.name.toLowerCase().startsWith(q);
      if (aStarts != bStarts) return aStarts ? -1 : 1;
    }
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return found;
}

/// Looks like a scanned or typed barcode rather than a name.
bool looksLikeCode(String text) {
  final t = text.trim();
  return t.length >= 4 && !t.contains(' ') && RegExp(r'\d').hasMatch(t);
}

/// The left side of the selling screen: search (and the USB scanner),
/// categories and the products to click.
class ProductPane extends StatelessWidget {
  final List<Product> products;
  final TextEditingController search;
  final FocusNode searchFocus;
  final String? category;
  final ValueChanged<String?> onCategory;
  final bool grid;
  final ValueChanged<bool> onGrid;

  /// How many of each product (by id) the bill has.
  final Map<String, double> inBill;
  final ValueChanged<Product> onAdd;
  final ValueChanged<String> onSubmit;

  /// A code that matches no product, with a way to add it.
  final String? unknownCode;
  final VoidCallback onAddUnknown;
  final VoidCallback onDismissUnknown;
  final VoidCallback onNewProduct;

  const ProductPane({
    super.key,
    required this.products,
    required this.search,
    required this.searchFocus,
    required this.category,
    required this.onCategory,
    required this.grid,
    required this.onGrid,
    required this.inBill,
    required this.onAdd,
    required this.onSubmit,
    required this.unknownCode,
    required this.onAddUnknown,
    required this.onDismissUnknown,
    required this.onNewProduct,
  });

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final p in products) {
      final c = p.category.trim();
      if (c.isNotEmpty) counts[c] = (counts[c] ?? 0) + 1;
    }
    final categories = counts.keys.toList()..sort();
    final picked = categories.contains(category) ? category : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SearchField(
              controller: search, focus: searchFocus, onSubmit: onSubmit),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _Chip(
                        key: const ValueKey('category-all'),
                        icon: AppIcons.grid,
                        label: tr('All'),
                        count: products.length,
                        selected: picked == null,
                        onTap: () => onCategory(null),
                      ),
                      for (final c in categories) ...[
                        const SizedBox(width: 8),
                        _Chip(
                          key: ValueKey('category-$c'),
                          label: trData(c),
                          count: counts[c]!,
                          selected: picked == c,
                          onTap: () => onCategory(c),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _ViewSwitch(grid: grid, onGrid: onGrid),
            ],
          ),
          const SizedBox(height: 16),
          if (unknownCode != null) ...[
            _UnknownCode(
              code: unknownCode!,
              onAdd: onAddUnknown,
              onDismiss: onDismissUnknown,
            ),
            const SizedBox(height: 14),
          ],
          Expanded(
            child: ListenableBuilder(
              listenable: search,
              builder: (context, _) {
                final found =
                    findProducts(products, search.text, category: picked);
                if (products.isEmpty) {
                  return _Empty(
                    icon: AppIcons.products,
                    title: tr('No products yet'),
                    action: TextButton.icon(
                      onPressed: onNewProduct,
                      icon: const Icon(AppIcons.add, size: 18),
                      label: Text(tr('Add product')),
                    ),
                  );
                }
                if (found.isEmpty) {
                  return _Empty(
                      icon: AppIcons.search, title: tr('Nothing found'));
                }
                if (!grid) {
                  return ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: found.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => _ProductRow(
                      product: found[i],
                      inBill: inBill[found[i].id] ?? 0,
                      onAdd: () => onAdd(found[i]),
                    ),
                  );
                }
                return GridView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  gridDelegate:
                      const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisExtent: 236,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: found.length,
                  itemBuilder: (context, i) => _ProductCard(
                    product: found[i],
                    inBill: inBill[found[i].id] ?? 0,
                    onAdd: () => onAdd(found[i]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onSubmit;

  const _SearchField(
      {required this.controller, required this.focus, required this.onSubmit});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return TextField(
      key: const ValueKey('sell-search'),
      controller: controller,
      focusNode: focus,
      autofocus: true,
      onSubmitted: onSubmit,
      // Keeps the focus after Enter, ready for the next scan.
      onEditingComplete: () {},
      style: TextStyle(fontSize: 15, color: colors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: colors.card,
        hintText: tr('Search by name, or scan a barcode'),
        hintStyle: TextStyle(fontSize: 15, color: colors.textMuted),
        contentPadding: const EdgeInsets.symmetric(vertical: 17),
        prefixIcon: Icon(AppIcons.search, size: 20, color: colors.textMuted),
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.scanCode, size: 20, color: colors.textMuted),
              const SizedBox(width: 10),
              KeyHint('F1',
                  color: colors.textSecondary, background: colors.stepperBg),
            ],
          ),
        ),
        enabledBorder: border(colors.border),
        focusedBorder: border(colors.accent, 1.5),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData? icon;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _Chip({
    super.key,
    this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final ink = selected ? Colors.white : colors.textSecondary;
    return Material(
      color: selected ? colors.accent : colors.card,
      shape: StadiumBorder(
          side: BorderSide(
              color: selected ? colors.accent : colors.border)),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: ink),
                const SizedBox(width: 8),
              ],
              Text(label,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : colors.textPrimary)),
              const SizedBox(width: 8),
              Text('$count',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: ink.withValues(alpha: selected ? 0.85 : 1))),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewSwitch extends StatelessWidget {
  final bool grid;
  final ValueChanged<bool> onGrid;

  const _ViewSwitch({required this.grid, required this.onGrid});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget option(bool isGrid, IconData icon, String tip) => Tooltip(
          message: tip,
          child: Material(
            key: ValueKey(isGrid ? 'view-grid' : 'view-list'),
            color: grid == isGrid ? colors.card : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: () => onGrid(isGrid),
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 38,
                height: 32,
                child: Icon(icon,
                    size: 18,
                    color: grid == isGrid ? colors.accent : colors.textMuted),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.stepperBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(true, AppIcons.grid, tr('Grid')),
          option(false, AppIcons.list, tr('List')),
        ],
      ),
    );
  }
}

/// "Out of stock" or "3 left" over a product's picture.
Widget? _stockBadge(PosColors colors, Product p) {
  if (!p.trackStock) return null;
  if (p.isOutOfStock) {
    return _Badge(tr('Out of stock'), colors.danger, colors.dangerSoft);
  }
  if (p.isLowStock) {
    return _Badge(tr('{qty} left', {'qty': qtyWithUnit(p.stock, p.unit)}),
        colors.warning, colors.warningSoft);
  }
  return null;
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  final Color background;

  const _Badge(this.text, this.color, this.background);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 11.5, fontWeight: FontWeight.w600, color: color)),
      );
}

/// How many are in the bill, on the corner of a product.
class _InBill extends StatelessWidget {
  final double quantity;

  const _InBill(this.quantity);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: colors.accent,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.card, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(formatQty(quantity),
          style: const TextStyle(
              fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
    );
  }
}

/// What's under a product's name: its stock, or how it's sold.
String _detail(Product p) {
  if (p.trackStock && !p.isOutOfStock) {
    return tr('{qty} in stock', {'qty': qtyWithUnit(p.stock, p.unit)});
  }
  if (p.hasPack) {
    return tr('{pack} of {n}',
        {'pack': unitLabel(p.packName), 'n': formatQty(p.packSize)});
  }
  return p.unit == Product.defaultUnit
      ? p.barcode
      : pricePerUnitText(formatTzs(p.price), p.unit);
}

class _AddButton extends StatelessWidget {
  final VoidCallback onTap;

  const _AddButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.accentSoft,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: 34,
          child: Icon(AppIcons.add, size: 18, color: colors.accent),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Product product;
  final double inBill;
  final VoidCallback onAdd;

  const _ProductCard(
      {required this.product, required this.inBill, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final badge = _stockBadge(colors, product);
    return Opacity(
      opacity: product.isOutOfStock ? 0.6 : 1,
      child: Material(
        key: ValueKey('sell-product-${product.id}'),
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
              color: inBill > 0
                  ? colors.accent.withValues(alpha: 0.6)
                  : colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onAdd,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, box) => Stack(
                    children: [
                      ProductCover(
                          product: product, width: box.maxWidth, height: 116),
                      if (badge != null)
                        Positioned(
                            left: 8,
                            top: 8,
                            right: inBill > 0 ? 44 : 8,
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: badge)),
                      if (inBill > 0)
                        Positioned(right: 6, top: 6, child: _InBill(inBill)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    _detail(product),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            formatTzs(product.price),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _AddButton(onTap: onAdd),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  final Product product;
  final double inBill;
  final VoidCallback onAdd;

  const _ProductRow(
      {required this.product, required this.inBill, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final badge = _stockBadge(colors, product);
    return Opacity(
      opacity: product.isOutOfStock ? 0.6 : 1,
      child: Material(
        key: ValueKey('sell-product-${product.id}'),
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: inBill > 0
                  ? colors.accent.withValues(alpha: 0.6)
                  : colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onAdd,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            child: Row(
              children: [
                ProductThumb(product: product, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _detail(product),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 12.5, color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 10),
                  Flexible(child: badge),
                ],
                const SizedBox(width: 12),
                Text(
                  formatTzs(product.price),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                if (inBill > 0) ...[
                  _InBill(inBill),
                  const SizedBox(width: 8),
                ],
                _AddButton(onTap: onAdd),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UnknownCode extends StatelessWidget {
  final String code;
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  const _UnknownCode(
      {required this.code, required this.onAdd, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      key: const ValueKey('sell-unknown-code'),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.warningSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(AppIcons.barcode, size: 22, color: colors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr('No product has the code {code}', {'code': code}),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const ValueKey('sell-add-unknown'),
            onPressed: onAdd,
            icon: const Icon(AppIcons.add, size: 16),
            label: Text(tr('Add product')),
          ),
          IconButton(
            onPressed: onDismiss,
            tooltip: tr('Close'),
            icon: Icon(AppIcons.close, size: 18, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? action;

  const _Empty({required this.icon, required this.title, this.action});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration:
                BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
            child: Icon(icon, size: 26, color: colors.accent),
          ),
          const SizedBox(height: 14),
          Text(title,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary)),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}
