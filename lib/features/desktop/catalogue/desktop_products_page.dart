import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/qty.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../catalogue/catalogue.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../product/presentation/product_catalog.dart';
import '../../product/presentation/widgets/add_to_cart.dart';
import '../../product/presentation/widgets/delete_product.dart';
import '../../product/presentation/widgets/product_thumb.dart';
import '../../shop/domain/entities/shop.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../../staff/staff.dart';
import '../widgets/table_parts.dart';
import '../widgets/total_card.dart';

/// Which products the table shows.
enum StockFilter { all, inStock, low, out, restock }

/// Low or out: what needs buying.
bool needsRestock(Product p) => p.isLowStock || p.isOutOfStock;

bool _inStock(Product p) => !p.isLowStock && !p.isOutOfStock;

bool matchesStock(Product p, StockFilter filter) => switch (filter) {
      StockFilter.all => true,
      StockFilter.inStock => _inStock(p),
      StockFilter.low => p.isLowStock,
      StockFilter.out => p.isOutOfStock,
      StockFilter.restock => needsRestock(p),
    };

/// What the stock on the shelf cost: stock × cost price, for products
/// whose stock is counted and whose cost is known.
double stockValue(Iterable<Product> products) => products
    .where((p) => p.trackStock && p.stock > 0 && p.costPrice > 0)
    .fold(0.0, (sum, p) => sum + p.stock * p.costPrice);

/// Profit as a share of the price, or null without a cost price.
double? marginOf(Product p) =>
    p.costPrice > 0 && p.price > 0 ? (p.price - p.costPrice) / p.price : null;

/// The products on a computer: totals on top, then a table.
class DesktopProductsPage extends StatefulWidget {
  final bool restockOnly;

  const DesktopProductsPage({super.key, this.restockOnly = false});

  @override
  State<DesktopProductsPage> createState() => _DesktopProductsPageState();
}

class _DesktopProductsPageState extends State<DesktopProductsPage> {
  static const _uncategorised = '\u0000none';

  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'products search');
  late StockFilter _filter =
      widget.restockOnly ? StockFilter.restock : StockFilter.all;
  String? _category;

  bool get _canEdit => StaffSession.instance.can(Permission.manageProducts);

  @override
  void didUpdateWidget(DesktopProductsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.restockOnly && !oldWidget.restockOnly) {
      setState(() => _filter = StockFilter.restock);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<Product> _visible(List<Product> all) {
    final q = _search.text.trim().toLowerCase();
    final category = _category;
    return all.where((p) {
      if (!matchesStock(p, _filter)) return false;
      if (category == _uncategorised && p.category.isNotEmpty) return false;
      if (category != null &&
          category != _uncategorised &&
          p.category.toLowerCase() != category.toLowerCase()) {
        return false;
      }
      return q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          p.barcode.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// The product's page; people who can't change products (cashiers) put
  /// it on the bill instead.
  void _open(Product product) {
    if (!_canEdit) {
      addToCart(context, product);
      return;
    }
    context.push('/products/view/${product.id}', extra: product);
  }

  Future<void> _act(String action, Product product) async {
    switch (action) {
      case 'edit':
        context.push('/products/edit/${product.id}', extra: product);
      case 'cart':
        addToCart(context, product);
      case 'label':
        context.push('/products/labels', extra: [product.id]);
      case 'share':
        final shop = context.read<ShopBloc>().state;
        await CatalogueShare.product(
            product, shop is ShopLoaded ? shop.shop : const Shop());
      case 'delete':
        await deleteProduct(context, product);
    }
  }

  void _setFilter(StockFilter filter) => setState(() => _filter = filter);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f1): _searchFocus.requestFocus,
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: BlocBuilder<ProductBloc, ProductState>(
          builder: (context, state) {
            final all = state.products;
            final visible = _visible(all);
            final low = all.where((p) => p.isLowStock).length;
            final out = all.where((p) => p.isOutOfStock).length;
            final counts = {
              StockFilter.all: all.length,
              StockFilter.inStock: all.where(_inStock).length,
              StockFilter.low: low,
              StockFilter.out: out,
              StockFilter.restock: low + out,
            };
            return LayoutBuilder(builder: (context, box) {
              // A short window scrolls the whole page; a tall one keeps the
              // totals in place and scrolls the table.
              final short = box.maxHeight < 640;
              final table = _Table(
                products: visible,
                anyAtAll: all.isNotEmpty,
                canEdit: _canEdit,
                filter: _filter,
                counts: counts,
                onFilter: _setFilter,
                categories: ProductCatalogPrefs.categories(all),
                uncategorised: all.any((p) => p.category.isEmpty)
                    ? _uncategorised
                    : null,
                category: _category,
                onCategory: (c) => setState(() => _category = c),
                search: _search,
                searchFocus: _searchFocus,
                onSearch: () => setState(() {}),
                onOpen: _open,
                onAction: _act,
                onShowAll: () => setState(() {
                  _filter = StockFilter.all;
                  _category = null;
                  _search.clear();
                }),
                shrinkWrap: short,
              );
              final top = [
                _Header(canEdit: _canEdit, products: all),
                const SizedBox(height: 20),
                _Totals(
                  products: all.length,
                  value: stockValue(all),
                  low: low,
                  out: out,
                  filter: _filter,
                  onFilter: _setFilter,
                ),
                const SizedBox(height: 20),
              ];
              const pad = EdgeInsets.fromLTRB(28, 24, 28, 24);
              if (short) {
                return ListView(
                    padding: pad, children: [...top, table]);
              }
              return Padding(
                padding: pad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...top, Expanded(child: table)],
                ),
              );
            });
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final bool canEdit;
  final List<Product> products;

  const _Header(
      {required this.canEdit, required this.products});

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _row(context, box.maxWidth < 900));

  Widget _row(BuildContext context, bool compact) {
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
          child: Icon(AppIcons.products, size: 21, color: colors.accent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(tr('Products'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: colors.textPrimary)),
        ),
        // Joined buttons, as one bar.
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
                if (canEdit) ...[
                  _BarButton(
                    key: const ValueKey('products-labels'),
                    icon: AppIcons.labels,
                    label: tr('Print labels'),
                    compact: compact,
                    onTap: () => context.push('/products/labels'),
                  ),
                  VerticalDivider(width: 1, color: colors.border),
                ],
                _BarButton(
                  key: const ValueKey('products-export'),
                  icon: AppIcons.share,
                  label: tr('Export'),
                  compact: compact,
                  onTap: products.isEmpty
                      ? null
                      : () => CsvExportService().exportProducts(products),
                ),
                if (canEdit) ...[
                  VerticalDivider(width: 1, color: colors.border),
                  _BarButton(
                    key: const ValueKey('products-import'),
                    icon: AppIcons.importFile,
                    label: tr('Import'),
                    compact: compact,
                    onTap: () => context.push('/inventory/import'),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (canEdit) ...[
          const SizedBox(width: 12),
          FilledButton.icon(
            key: const ValueKey('products-add'),
            onPressed: () => context.push('/products/add'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              minimumSize: const Size(0, 50),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(AppIcons.add, size: 19, color: Colors.white),
            label: Text(tr('Add product'),
                style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ),
        ],
      ],
    );
  }
}

class _BarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Only the icon, with the label as a tooltip (narrow windows).
  final bool compact;

  const _BarButton(
      {super.key,
      required this.icon,
      required this.label,
      this.onTap,
      this.compact = false});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final on = onTap != null;
    final button = InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16, vertical: 13),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon,
                  size: 16, color: on ? colors.accent : colors.textMuted),
            ),
            if (!compact) ...[
              const SizedBox(width: 10),
              Text(label,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: on ? colors.textPrimary : colors.textMuted)),
            ],
          ],
        ),
      ),
    );
    return compact ? Tooltip(message: label, child: button) : button;
  }
}

class _Totals extends StatelessWidget {
  final int products;
  final double value;
  final int low;
  final int out;
  final StockFilter filter;
  final ValueChanged<StockFilter> onFilter;

  const _Totals({
    required this.products,
    required this.value,
    required this.low,
    required this.out,
    required this.filter,
    required this.onFilter,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final cards = [
      TotalCard(
        key: const ValueKey('total-products'),
        icon: AppIcons.products,
        title: tr('Products'),
        value: '$products',
        color: colors.accent,
        tinted: true,
        onTap: () => onFilter(StockFilter.all),
      ),
      TotalCard(
        key: const ValueKey('total-value'),
        icon: AppIcons.wallet,
        title: tr('Stock value'),
        value: formatTzs(value),
        note: tr('At cost price'),
        color: colors.accent,
      ),
      TotalCard(
        key: const ValueKey('total-low'),
        icon: AppIcons.warning,
        title: tr('Low stock'),
        value: '$low',
        color: colors.warning,
        tinted: low > 0,
        onTap: () => onFilter(StockFilter.low),
      ),
      TotalCard(
        key: const ValueKey('total-out'),
        icon: AppIcons.stock,
        title: tr('Out of stock'),
        value: '$out',
        color: colors.danger,
        tinted: out > 0,
        onTap: () => onFilter(StockFilter.out),
      ),
    ];
    return TotalGrid(children: cards);
  }
}

class _Table extends StatelessWidget {
  final List<Product> products;
  final bool anyAtAll;
  final bool canEdit;
  final StockFilter filter;
  final Map<StockFilter, int> counts;
  final ValueChanged<StockFilter> onFilter;
  final List<String> categories;
  final String? uncategorised;
  final String? category;
  final ValueChanged<String?> onCategory;
  final TextEditingController search;
  final FocusNode searchFocus;
  final VoidCallback onSearch;
  final ValueChanged<Product> onOpen;
  final Future<void> Function(String, Product) onAction;
  final VoidCallback onShowAll;
  final bool shrinkWrap;

  const _Table({
    required this.products,
    required this.anyAtAll,
    required this.canEdit,
    required this.filter,
    required this.counts,
    required this.onFilter,
    required this.categories,
    required this.uncategorised,
    required this.category,
    required this.onCategory,
    required this.search,
    required this.searchFocus,
    required this.onSearch,
    required this.onOpen,
    required this.onAction,
    required this.onShowAll,
    required this.shrinkWrap,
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
      child: LayoutBuilder(builder: (context, box) {
        // Cost and margin go first when the table is narrow.
        final wide = box.maxWidth >= 820;
        final chips = [
          StockFilter.all,
          StockFilter.inStock,
          StockFilter.low,
          StockFilter.out,
          if (filter == StockFilter.restock) StockFilter.restock,
        ];
        final rows = products.isEmpty
            ? _Empty(anyAtAll: anyAtAll, canEdit: canEdit, onShowAll: onShowAll)
            : ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: shrinkWrap,
                physics:
                    shrinkWrap ? const NeverScrollableScrollPhysics() : null,
                itemCount: products.length,
                itemBuilder: (context, i) => _Row(
                  key: ValueKey('product-row-${products[i].id}'),
                  product: products[i],
                  wide: wide,
                  canEdit: canEdit,
                  onOpen: () => onOpen(products[i]),
                  onAction: (a) => onAction(a, products[i]),
                ),
              );
        return Column(
          mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final f in chips) ...[
                            CountChip(
                              key: ValueKey('filter-${f.name}'),
                              label: switch (f) {
                                StockFilter.all => tr('All'),
                                StockFilter.inStock => tr('In stock'),
                                StockFilter.low => tr('Low stock'),
                                StockFilter.out => tr('Out of stock'),
                                StockFilter.restock => tr('Needs restock'),
                              },
                              count: counts[f] ?? 0,
                              selected: filter == f,
                              onTap: () => onFilter(f),
                            ),
                            const SizedBox(width: 8),
                          ],
                          if (categories.isNotEmpty)
                            _CategoryButton(
                              categories: categories,
                              uncategorised: uncategorised,
                              selected: category,
                              onPick: onCategory,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: box.maxWidth >= 1100 ? 320 : 240,
                    child: TableSearchBox(
                      key: const ValueKey('products-search'),
                      controller: search,
                      focusNode: searchFocus,
                      onChanged: onSearch,
                    ),
                  ),
                ],
              ),
            ),
            _HeadRow(wide: wide),
            Divider(height: 1, color: colors.divider),
            if (shrinkWrap) rows else Expanded(child: rows),
          ],
        );
      }),
    );
  }
}

class _CategoryButton extends StatelessWidget {
  final List<String> categories;
  final String? uncategorised;
  final String? selected;
  final ValueChanged<String?> onPick;

  const _CategoryButton({
    required this.categories,
    required this.uncategorised,
    required this.selected,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final on = selected != null;
    final label = switch (selected) {
      null => tr('All categories'),
      final s when s == uncategorised => tr('No category'),
      final s => s,
    };
    // '' stands for "all" in the menu, which can't return null.
    return PopupMenuButton<String>(
      key: const ValueKey('filter-category'),
      tooltip: tr('Category'),
      position: PopupMenuPosition.under,
      color: colors.card,
      onSelected: (v) => onPick(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        PopupMenuItem(value: '', child: Text(tr('All categories'))),
        for (final c in categories)
          PopupMenuItem(value: c, child: Text(c)),
        if (uncategorised != null)
          PopupMenuItem(value: uncategorised!, child: Text(tr('No category'))),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        decoration: BoxDecoration(
          color: on ? colors.accentSoft : colors.stepperBg,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: on ? colors.accent : colors.textPrimary)),
            const SizedBox(width: 4),
            Icon(AppIcons.down,
                size: 17, color: on ? colors.accent : colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// Column widths, shared by the heading and the rows.
const _categoryWidth = 150.0;
const _stockWidth = 150.0;
const _costWidth = 120.0;
const _marginWidth = 80.0;
const _priceWidth = 150.0;
const _moreWidth = 48.0;

class _HeadRow extends StatelessWidget {
  final bool wide;

  const _HeadRow({required this.wide});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget cell(String text, double? width, {bool end = false}) {
      final t = Text(text.toUpperCase(),
          textAlign: end ? TextAlign.right : TextAlign.left,
          style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
              color: colors.textMuted));
      return width == null ? Expanded(child: t) : SizedBox(width: width, child: t);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
      child: Row(
        children: [
          cell(tr('Product'), null),
          cell(tr('Category'), _categoryWidth),
          cell(tr('Stock'), _stockWidth),
          if (wide) ...[
            cell(tr('Cost'), _costWidth, end: true),
            cell(tr('Margin'), _marginWidth, end: true),
          ],
          cell(tr('Price'), _priceWidth, end: true),
          const SizedBox(width: _moreWidth),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final Product product;
  final bool wide;
  final bool canEdit;
  final VoidCallback onOpen;
  final ValueChanged<String> onAction;

  const _Row({
    super.key,
    required this.product,
    required this.wide,
    required this.canEdit,
    required this.onOpen,
    required this.onAction,
  });

  /// "Box of 12", the barcode, or the unit: whatever helps tell it apart.
  String? _detail() {
    final p = product;
    if (p.packName.isNotEmpty && p.packSize > 1) {
      return tr('{pack} of {n}', {
        'pack': unitLabel(p.packName),
        'n': formatQty(p.packSize),
      });
    }
    if (p.barcode.isNotEmpty) return p.barcode;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    final detail = _detail();
    final margin = marginOf(p);
    final unit = unitLabel(p.unit);
    final plainUnit = p.unit.isEmpty || p.unit == 'Piece' || p.unit == 'pc';
    final muted = TextStyle(fontSize: 15, color: colors.textMuted);
    return InkWell(
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  ProductThumb(product: p, size: 46),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary)),
                        if (detail != null)
                          Text(detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  color: colors.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: _categoryWidth,
              child: Text(p.category.isEmpty ? '—' : p.category,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: p.category.isEmpty
                      ? muted
                      : TextStyle(fontSize: 15, color: colors.textSecondary)),
            ),
            SizedBox(
              width: _stockWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: StockTag(product: p),
              ),
            ),
            if (wide) ...[
              SizedBox(
                width: _costWidth,
                child: Text(p.costPrice > 0 ? formatTzs(p.costPrice) : '—',
                    textAlign: TextAlign.right,
                    style: p.costPrice > 0
                        ? TextStyle(fontSize: 15, color: colors.textPrimary)
                        : muted),
              ),
              SizedBox(
                width: _marginWidth,
                child: Text(
                    margin == null ? '—' : '${(margin * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: margin == null
                        ? muted
                        : TextStyle(
                            fontSize: 15,
                            color: margin < 0
                                ? colors.danger
                                : colors.textPrimary)),
              ),
            ],
            SizedBox(
              width: _priceWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(formatTzs(p.price),
                        style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                  ),
                  if (!plainUnit)
                    Text(tr('per {unit}', {'unit': unit.toLowerCase()}),
                        style: TextStyle(
                            fontSize: 12.5, color: colors.textMuted)),
                ],
              ),
            ),
            SizedBox(
              width: _moreWidth,
              child: PopupMenuButton<String>(
                key: ValueKey('product-more-${p.id}'),
                tooltip: tr('More'),
                color: colors.card,
                position: PopupMenuPosition.under,
                onSelected: onAction,
                icon: Icon(Icons.more_horiz_rounded,
                    color: colors.textSecondary),
                itemBuilder: (_) => [
                  if (canEdit) _item('edit', AppIcons.edit, tr('Edit'), colors),
                  _item('cart', AppIcons.cart, tr('Add to cart'), colors),
                  if (canEdit)
                    _item('label', AppIcons.printer, tr('Print label'), colors),
                  _item('share', AppIcons.send, tr('Send to a customer'),
                      colors),
                  if (canEdit) ...[
                    const PopupMenuDivider(),
                    _item('delete', AppIcons.delete, tr('Delete'), colors,
                        danger: true),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static PopupMenuItem<String> _item(
      String value, IconData icon, String label, PosColors colors,
      {bool danger = false}) {
    final color = danger ? colors.danger : colors.textPrimary;
    return PopupMenuItem(
      key: ValueKey('action-$value'),
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: danger ? colors.danger : colors.textSecondary),
          const SizedBox(width: 12),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14.5, color: color)),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final bool anyAtAll;
  final bool canEdit;
  final VoidCallback onShowAll;

  const _Empty(
      {required this.anyAtAll, required this.canEdit, required this.onShowAll});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                  color: colors.accentSoft, shape: BoxShape.circle),
              child: Icon(anyAtAll ? AppIcons.search : AppIcons.products,
                  size: 28, color: colors.accent),
            ),
            const SizedBox(height: 16),
            Text(anyAtAll ? tr('Nothing matches') : tr('No products yet'),
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
            const SizedBox(height: 4),
            Text(
                anyAtAll
                    ? tr('No products in this filter.')
                    : tr('Add your first product, or scan one to start selling.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, color: colors.textSecondary)),
            const SizedBox(height: 16),
            if (anyAtAll)
              FilledButton.tonal(
                key: const ValueKey('products-show-all'),
                onPressed: onShowAll,
                child: Text(tr('Show all products')),
              )
            else if (canEdit)
              FilledButton.icon(
                onPressed: () => context.push('/products/add'),
                icon: const Icon(AppIcons.add, size: 18),
                label: Text(tr('Add product')),
              ),
          ],
        ),
      ),
    );
  }
}
