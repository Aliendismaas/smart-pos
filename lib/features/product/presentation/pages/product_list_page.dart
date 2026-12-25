import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/services/csv_export_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/on_web.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../catalogue/catalogue.dart';
import '../../../desktop/catalogue/desktop_products_page.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../shell/presentation/app_shell.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';
import '../product_catalog.dart';
import '../../../staff/staff.dart';
import '../widgets/add_to_cart.dart';
import '../widgets/delete_product.dart';
import '../widgets/product_thumb.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

/// Category filter value for products without a category.
const _uncategorised = '\u0000none';

/// The Products tab: search, filter by category or restock need, as a list
/// or a grid. Tap a product to see all about it, hold it for more (edit,
/// add to cart, print a label…).
class ProductListPage extends StatefulWidget
    implements DesktopLayout {
  /// Opens with only the products that need restocking (from the Home
  /// stock alert).
  final bool restockOnly;

  const ProductListPage({super.key, this.restockOnly = false});

  @override
  State<ProductListPage> createState() => _ProductListPageState();
}

class _ProductListPageState extends State<ProductListPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// null = all categories.
  String? _category;
  late bool _restockOnly = widget.restockOnly;
  bool _grid = ProductCatalogPrefs.gridView;

  @override
  void didUpdateWidget(ProductListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The tab stays alive, so a new link to it arrives here.
    if (widget.restockOnly && !oldWidget.restockOnly) {
      setState(() => _restockOnly = true);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _setQuery(String text) {
    _searchController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _query = text.trim().toLowerCase());
  }

  Future<void> _scanBarcode(List<Product> products) async {
    final barcode = await context.push<String>('/scanner');
    if (!mounted || barcode == null || barcode.isEmpty) return;
    final match = products.where((p) => p.barcode == barcode).firstOrNull;
    _setQuery(match?.name ?? barcode);
  }

  static bool _needsRestock(Product p) => p.isLowStock || p.isOutOfStock;

  List<Product> _visible(List<Product> all) {
    return all.where((p) {
      if (_restockOnly && !_needsRestock(p)) return false;
      final category = _category;
      if (category == _uncategorised && p.category.isNotEmpty) return false;
      if (category != null &&
          category != _uncategorised &&
          p.category.toLowerCase() != category.toLowerCase()) {
        return false;
      }
      return _query.isEmpty ||
          p.name.toLowerCase().contains(_query) ||
          p.barcode.toLowerCase().contains(_query) ||
          p.category.toLowerCase().contains(_query);
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> _pickCategory(List<Product> all) async {
    final names = ProductCatalogPrefs.categories(all);
    int count(String c) =>
        all.where((p) => p.category.toLowerCase() == c.toLowerCase()).length;
    final uncategorised = all.where((p) => p.category.isEmpty).length;

    // The picker can't return null for "all", so it uses ''.
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('Category'),
      selected: _category ?? '',
      searchHint: tr('Search categories'),
      options: [
        PickerOption('', tr('All categories'),
            icon: AppIcons.manage, tag: '${all.length}'),
        for (final c in names)
          PickerOption(c, c, icon: AppIcons.products, tag: '${count(c)}'),
        if (uncategorised > 0 && names.isNotEmpty)
          PickerOption(_uncategorised, tr('No category'),
              icon: AppIcons.none, tag: '$uncategorised'),
      ],
    );
    if (picked != null && mounted) {
      setState(() => _category = picked.isEmpty ? null : picked);
    }
  }

  void _setGrid(bool grid) {
    setState(() => _grid = grid);
    ProductCatalogPrefs.setGridView(grid);
  }

  bool get _canEdit =>
      StaffSession.instance.can(Permission.manageProducts);

  /// Opens the product's page; people who can't change products (cashiers)
  /// add it to the cart instead.
  void _open(Product product) {
    if (!_canEdit) {
      addToCart(context, product);
      return;
    }
    context.push('/products/view/${product.id}', extra: product);
  }

  Future<void> _moreActions(Product product) async {
    final action = await showAppSheet<String>(
      context: context,
      title: product.name,
      builder: (sheetContext) {
        final colors = PosColors.of(sheetContext);
        void pick(String a) => Navigator.of(sheetContext).pop(a);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: MenuGroup(children: [
            if (_canEdit)
            MenuTile(
              icon: AppIcons.edit,
              title: tr('Edit'),
              onTap: () => pick('edit'),
            ),
            MenuTile(
              icon: AppIcons.cart,
              title: tr('Add to cart'),
              onTap: () => pick('cart'),
            ),
            if (_canEdit)
            MenuTile(
              icon: AppIcons.printer,
              title: tr('Print label'),
              onTap: () => pick('label'),
            ),
            MenuTile(
              icon: AppIcons.send,
              title: tr('Send to a customer'),
              onTap: () => pick('share'),
            ),
            if (_canEdit)
            MenuTile(
              icon: AppIcons.delete,
              title: tr('Delete'),
              iconColor: colors.danger,
              iconBackground: colors.dangerSoft,
              showChevron: false,
              onTap: () => pick('delete'),
            ),
          ]),
        );
      },
    );
    if (!mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // A computer gets a table with totals on top.
    if (DesktopScope.of(context)) {
      return DesktopProductsPage(restockOnly: widget.restockOnly);
    }

    return Scaffold(
      backgroundColor: colors.panel,
      body: BlocConsumer<ProductBloc, ProductState>(
        listener: (context, state) {
          if (state.message == null) return;
          // A form on top reports its own result; don't queue a second
          // message behind it.
          if (ModalRoute.of(context)?.isCurrent == false) return;
          if (state.status == ProductStatus.success ||
              state.status == ProductStatus.error) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.message!),
                backgroundColor: state.status == ProductStatus.success
                    ? AppTheme.successColor
                    : AppTheme.errorColor,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
        builder: (context, state) {
          final all = state.products;
          final restockCount = all.where(_needsRestock).length;
          final visible = _visible(all);
          final canPop = Navigator.of(context).canPop();

          return SafeArea(
            bottom: false,
            child: Column(
              children: [
                TabHeader(
                  title: tr('Products'),
                  leading: canPop
                      ? Row(
                          children: [
                            IconButton(
                              tooltip: tr('Back'),
                              onPressed: () => context.pop(),
                              icon: Icon(AppIcons.back,
                                  size: 26, color: colors.textPrimary),
                            ),
                            Flexible(
                              child: Text(
                                tr('Products'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppSize.pageTitle,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        )
                      : null,
                  actions: [
                    if (_canEdit) ...[
                    HeaderAction(
                      icon: AppIcons.labels,
                      tonal: true,
                      tooltip: tr('Print barcode labels'),
                      onPressed: () => context.push('/products/labels'),
                    ),
                    HeaderAction(
                      icon: AppIcons.share,
                      tonal: true,
                      tooltip: tr('Export catalog as CSV'),
                      onPressed: all.isEmpty
                          ? null
                          : () => CsvExportService().exportProducts(all),
                    ),
                    HeaderAction(
                      icon: AppIcons.add,
                      tooltip: tr('Add product'),
                      filled: true,
                      onPressed: () => context.push('/products/add'),
                    ),
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: AppSearchField(
                    controller: _searchController,
                    hint: tr('Search products or scan code'),
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                    onScan: onWindows ? null : () => _scanBarcode(all),
                  ),
                ),
                if (all.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Row(
                      children: [
                        // Both pills shrink (with ellipsis) on narrow
                        // screens; the toggle keeps its size.
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: _FilterPill(
                                  icon: AppIcons.manage,
                                  label: switch (_category) {
                                    null => tr('All categories'),
                                    _uncategorised => tr('No category'),
                                    final c => c,
                                  },
                                  selected: _category != null,
                                  showChevron: true,
                                  onTap: () => _pickCategory(all),
                                ),
                              ),
                              if (restockCount > 0 || _restockOnly) ...[
                                const SizedBox(width: 8),
                                Tooltip(
                                  message: tr('Needs restock'),
                                  child: _FilterPill(
                                    icon: AppIcons.warning,
                                    label: '$restockCount',
                                    selected: _restockOnly,
                                    tint: colors.warning,
                                    tintSoft: colors.warningSoft,
                                    onTap: () => setState(
                                        () => _restockOnly = !_restockOnly),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _ViewToggle(grid: _grid, onChanged: _setGrid),
                      ],
                    ),
                  ),
                Expanded(
                  child: _buildBody(context, state, all, visible),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody(BuildContext context, ProductState state, List<Product> all,
      List<Product> visible) {
    if (state.status == ProductStatus.loading && all.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final bottom = 24 + AppShell.barInset(context);
    if (all.isEmpty) {
      return ListView(
        padding: EdgeInsets.only(bottom: bottom),
        children: [
          EmptyState(
            icon: AppIcons.products,
            title: state.status == ProductStatus.error
                ? tr('Could not load products')
                : tr('No products yet'),
            message: state.status == ProductStatus.error
                ? (state.message ?? '')
                : tr('Add your first product, or scan one to start selling.'),
            action: AppButton(
              label: tr('Add product'),
              icon: AppIcons.add,
              expand: false,
              onPressed: () => context.push('/products/add'),
            ),
          ),
          if (state.status != ProductStatus.error && _canEdit)
            Center(
              child: TextButton.icon(
                key: const ValueKey('import-products'),
                onPressed: () => context.push('/inventory/import'),
                icon: const Icon(AppIcons.upload),
                label: Text(tr('Import from Excel')),
              ),
            ),
        ],
      );
    }
    if (visible.isEmpty) {
      return ListView(
        padding: EdgeInsets.only(bottom: bottom),
        children: [
          EmptyState(
            icon: AppIcons.notFound,
            title: tr('Nothing matches'),
            message: _query.isNotEmpty
                ? tr('No product matches "{text}".', {'text': _searchController.text.trim()})
                : tr('No products in this filter.'),
            action: AppButton(
              label: tr('Show all products'),
              style: AppButtonStyle.tonal,
              expand: false,
              onPressed: () {
                _setQuery('');
                setState(() {
                  _category = null;
                  _restockOnly = false;
                });
              },
            ),
          ),
        ],
      );
    }

    if (_grid) {
      return LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns = constraints.maxWidth >= 600 ? 3 : 2;
        const gap = 10.0;
        final width =
            (constraints.maxWidth - 32 - gap * (columns - 1)) / columns;
        final cover = Size(width - 2 * _ProductTile.inset,
            (width - 2 * _ProductTile.inset) * 0.7);
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            // Picture, then two lines of name, one of category and the price.
            mainAxisExtent: cover.height + 42 + 82 * scale,
          ),
          itemCount: visible.length,
          itemBuilder: (context, i) {
            final product = visible[i];
            return _ProductTile(
              key: ValueKey(product.id),
              product: product,
              cover: cover,
              sells: !_canEdit,
              onTap: () => _open(product),
              onLongPress: () => _moreActions(product),
            );
          },
        );
      });
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
      itemCount: visible.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final product = visible[i];
        return _ProductRow(
          key: ValueKey(product.id),
          product: product,
          sells: !_canEdit,
          onTap: () => _open(product),
          onLongPress: () => _moreActions(product),
        );
      },
    );
  }
}

// ── Filters ────────────────────────────────────────────────────────────────

class _FilterPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool showChevron;
  final Color? tint;
  final Color? tintSoft;
  final VoidCallback onTap;

  const _FilterPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showChevron = false,
    this.tint,
    this.tintSoft,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final accent = tint ?? colors.accent;
    final bg = selected ? (tintSoft ?? colors.accentSoft) : colors.card;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: bg,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? accent.withValues(alpha: 0.35) : colors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: EdgeInsets.fromLTRB(13, 7, showChevron ? 10 : 13, 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: accent),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: selected ? accent : colors.textPrimary,
                      ),
                    ),
                  ),
                  if (showChevron) ...[
                    const SizedBox(width: 5),
                    Icon(AppIcons.down,
                        size: 18, color: colors.textSecondary),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// List or grid: two round buttons in a pill, the chosen one tinted.
class _ViewToggle extends StatelessWidget {
  final bool grid;
  final ValueChanged<bool> onChanged;

  const _ViewToggle({required this.grid, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);

    Widget side({
      required IconData icon,
      required String label,
      required bool selected,
      required bool value,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        child: Tooltip(
          message: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(value),
            child: SizedBox(
              width: 39,
              height: 38,
              child: Icon(icon,
                  size: 18, color: selected ? colors.accent : colors.textMuted),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedAlign(
                duration: Motion.of(context, Motion.medium),
                curve: Curves.easeOutCubic,
                alignment:
                    grid ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 39,
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                side(
                  icon: AppIcons.list,
                  label: tr('List view'),
                  selected: !grid,
                  value: false,
                ),
                side(
                  icon: AppIcons.manage,
                  label: tr('Grid view'),
                  selected: grid,
                  value: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Products ───────────────────────────────────────────────────────────────

/// "Low · 3 left" etc., or null when stock isn't tracked.
(String, Color)? _stockStatus(Product p, PosColors colors) {
  if (!p.trackStock) return null;
  if (p.isOutOfStock) return (tr('Out of stock'), colors.danger);
  if (p.isLowStock) return (tr('Low · {stock} left', {'stock': qtyWithUnit(p.stock, p.unit)}), colors.warning);
  return (tr('{stock} in stock', {'stock': qtyWithUnit(p.stock, p.unit)}), colors.success);
}

/// "piece", "kg": units read better in small letters next to a price.
String _unit(Product p) {
  final name = unitLabel(p.unit);
  return name.length > 1 ? name.toLowerCase() : name;
}

/// Shown to people who sell but can't change products: a tap on the product
/// puts it in the cart, and this says so.
class _AddMark extends StatelessWidget {
  final String name;

  const _AddMark({required this.name});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr('Add {name} to cart', {'name': name}),
      child: Container(
        width: 32,
        height: 32,
        decoration: const BoxDecoration(
          color: AppTheme.primaryColor,
          shape: BoxShape.circle,
        ),
        child: const Icon(AppIcons.add, color: Colors.white, size: 18),
      ),
    );
  }
}

/// The surface both kinds of product card share.
class _ProductCard extends StatelessWidget {
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final EdgeInsets padding;
  final Widget child;

  const _ProductCard({
    required this.onTap,
    required this.onLongPress,
    required this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side:
            colors.isDark ? BorderSide(color: colors.border) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// List view: picture, name with its stock underneath, price on the right.
class _ProductRow extends StatelessWidget {
  final Product product;
  final bool sells;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ProductRow({
    super.key,
    required this.product,
    required this.sells,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final status = _stockStatus(product, colors);
    final note = status?.$1 ?? product.category;
    return _ProductCard(
      onTap: onTap,
      onLongPress: onLongPress,
      padding: const EdgeInsets.fromLTRB(11, 11, 12, 11),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            ProductThumb(product: product, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            status == null ? FontWeight.w400 : FontWeight.w500,
                        color: status?.$2 ?? colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints:
                  BoxConstraints(maxWidth: constraints.maxWidth * 0.36),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatTzs(product.price),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tr('per {unit}', {'unit': _unit(product)}),
                      style: TextStyle(
                          fontSize: 12.5, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (sells)
              _AddMark(name: product.name)
            else
              Icon(AppIcons.forward, size: 18, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Grid view: a wide picture with the name and price under it.
class _ProductTile extends StatelessWidget {
  static const double inset = 9;

  final Product product;
  final Size cover;
  final bool sells;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ProductTile({
    super.key,
    required this.product,
    required this.cover,
    required this.sells,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final status = _stockStatus(product, colors);
    final alert =
        status != null && (product.isLowStock || product.isOutOfStock);
    final subtitle = [
      if (product.category.isNotEmpty) product.category,
      if (product.shelf.isNotEmpty) product.shelf,
    ].join(' · ');

    return _ProductCard(
      onTap: onTap,
      onLongPress: onLongPress,
      padding: const EdgeInsets.all(inset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              ProductCover(
                  product: product, width: cover.width, height: cover.height),
              if (alert)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    constraints: BoxConstraints(maxWidth: cover.width - 12),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: product.isOutOfStock
                          ? colors.dangerSoft
                          : colors.warningSoft,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      product.isOutOfStock
                          ? tr('Out')
                          : tr('{stock} left', {
                              'stock': qtyWithUnit(product.stock, product.unit)
                            }),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: status.$2,
                      ),
                    ),
                  ),
                ),
              if (sells)
                Positioned(
                  bottom: 6,
                  right: 6,
                  child: _AddMark(name: product.name),
                ),
            ],
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12.5, color: colors.textSecondary),
                    ),
                  ],
                  const Spacer(),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        text: formatTzs(product.price),
                        children: [
                          TextSpan(
                            text: ' / ${_unit(product)}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w400,
                              letterSpacing: 0,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
