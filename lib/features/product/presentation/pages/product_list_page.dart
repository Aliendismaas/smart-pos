import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/services/csv_export_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../billing/presentation/bloc/billing_bloc.dart';
import '../../../catalogue/catalogue.dart';
import '../../../shell/presentation/app_shell.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';
import '../product_catalog.dart';
import '../../../staff/staff.dart';
import '../widgets/product_thumb.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

/// Category filter value for products without a category.
const _uncategorised = '\u0000none';

/// The Products tab: search, filter by category or restock need, list or
/// grid, and a quick "add to cart" on every product.
class ProductListPage extends StatefulWidget {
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
            icon: Icons.apps_rounded, tag: '${all.length}'),
        for (final c in names)
          PickerOption(c, c, icon: Icons.grid_view_rounded, tag: '${count(c)}'),
        if (uncategorised > 0 && names.isNotEmpty)
          PickerOption(_uncategorised, tr('No category'),
              icon: Icons.block_rounded, tag: '$uncategorised'),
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

  /// Opens the product to change it; people who can't change products
  /// (cashiers) add it to the cart instead.
  void _edit(Product product) {
    if (!_canEdit) {
      _addToCart(product);
      return;
    }
    context.push('/products/edit/${product.id}', extra: product);
  }

  void _addToCart(Product product) {
    context.read<BillingBloc>().add(AddProductToCartEvent(product));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('Added {name} to the cart', {'name': product.name})),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        // A bar with a button would otherwise stay until it is tapped.
        persist: false,
        action: SnackBarAction(
          label: tr('View cart'),
          onPressed: () => context.push('/checkout'),
        ),
      ));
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
            MenuTile(
              icon: Icons.edit_outlined,
              title: tr('Edit'),
              onTap: () => pick('edit'),
            ),
            MenuTile(
              icon: Icons.add_shopping_cart_rounded,
              title: tr('Add to cart'),
              onTap: () => pick('cart'),
            ),
            MenuTile(
              icon: Icons.print_outlined,
              title: tr('Print label'),
              onTap: () => pick('label'),
            ),
            MenuTile(
              icon: Icons.share_outlined,
              title: tr('Send to a customer'),
              onTap: () => pick('share'),
            ),
            MenuTile(
              icon: Icons.delete_outline_rounded,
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
        _edit(product);
      case 'cart':
        _addToCart(product);
      case 'label':
        context.push('/products/labels', extra: [product.id]);
      case 'share':
        final shop = context.read<ShopBloc>().state;
        await CatalogueShare.product(
            product, shop is ShopLoaded ? shop.shop : const Shop());
      case 'delete':
        _confirmDelete(product);
    }
  }

  Future<void> _confirmDelete(Product product) async {
    final ok = await showAppSheet<bool>(
      context: context,
      title: tr('Delete product?'),
      subtitle: tr('"{name}" goes to the recycle bin for 30 days. Past '
          'receipts keep their records.', {'name': product.name}),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: AppButton(
                label: tr('Keep'),
                style: AppButtonStyle.secondary,
                onPressed: () => Navigator.of(sheetContext).pop(false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppButton(
                label: tr('Delete'),
                icon: Icons.delete_outline_rounded,
                style: AppButtonStyle.danger,
                onPressed: () => Navigator.of(sheetContext).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      context.read<ProductBloc>().add(DeleteProduct(product.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);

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
                              icon: Icon(Icons.arrow_back_ios_new_rounded,
                                  size: 22, color: colors.textPrimary),
                            ),
                            Flexible(
                              child: Text(
                                tr('Products'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 26,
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
                      icon: Icons.qr_code_2_rounded,
                      tooltip: tr('Print barcode labels'),
                      onPressed: () => context.push('/products/labels'),
                    ),
                    HeaderAction(
                      icon: Icons.ios_share_rounded,
                      tooltip: tr('Export catalog as CSV'),
                      onPressed: all.isEmpty
                          ? null
                          : () => CsvExportService().exportProducts(all),
                    ),
                    HeaderAction(
                      icon: Icons.add_rounded,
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
                    onScan: () => _scanBarcode(all),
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
                                  icon: Icons.grid_view_rounded,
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
                                    icon: Icons.warning_amber_rounded,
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
            icon: Icons.inventory_2_outlined,
            title: state.status == ProductStatus.error
                ? tr('Could not load products')
                : tr('No products yet'),
            message: state.status == ProductStatus.error
                ? (state.message ?? '')
                : tr('Add your first product, or scan one to start selling.'),
            action: AppButton(
              label: tr('Add product'),
              icon: Icons.add_rounded,
              expand: false,
              onPressed: () => context.push('/products/add'),
            ),
          ),
          if (state.status != ProductStatus.error && _canEdit)
            Center(
              child: TextButton.icon(
                key: const ValueKey('import-products'),
                onPressed: () => context.push('/inventory/import'),
                icon: const Icon(Icons.upload_file_outlined),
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
            icon: Icons.search_off_rounded,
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
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 160 + 64 * scale,
          ),
          itemCount: visible.length,
          itemBuilder: (context, i) {
            final product = visible[i];
            return _ProductTile(
              key: ValueKey(product.id),
              product: product,
              onTap: () => _edit(product),
              onLongPress: () => _moreActions(product),
              onAdd: () => _addToCart(product),
            );
          },
        );
      });
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
      itemCount: visible.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final product = visible[i];
        return _ProductRow(
          key: ValueKey(product.id),
          product: product,
          onTap: () => _edit(product),
          onLongPress: () => _moreActions(product),
          onAdd: () => _addToCart(product),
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
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 8, showChevron ? 10 : 14, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 19, color: accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: selected ? accent : colors.textPrimary,
                      ),
                    ),
                  ),
                  if (showChevron) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.keyboard_arrow_down_rounded,
                        size: 20, color: colors.textSecondary),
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

/// One round button that switches between list and grid.
class _ViewToggle extends StatelessWidget {
  final bool grid;
  final ValueChanged<bool> onChanged;

  const _ViewToggle({required this.grid, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Tooltip(
      message: grid ? tr('List view') : tr('Grid view'),
      child: Material(
        color: colors.card,
        shape: CircleBorder(side: BorderSide(color: colors.border, width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(!grid),
          child: SizedBox.square(
            dimension: 44,
            child: Icon(
              grid ? Icons.view_list_rounded : Icons.grid_view_rounded,
              size: 21,
              color: colors.accent,
            ),
          ),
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

String _priceLabel(Product p) => p.unit == Product.defaultUnit
    ? formatTzs(p.price)
    : '${formatTzs(p.price)} / ${unitLabel(p.unit)}';

class _AddButton extends StatelessWidget {
  final String name;
  final VoidCallback onTap;

  const _AddButton({required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Tooltip(
      message: tr('Add {name} to cart', {'name': name}),
      child: Material(
        color: colors.coral,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: const SizedBox.square(
            dimension: 40,
            child: Icon(Icons.add_rounded, color: Colors.white, size: 24),
          ),
        ),
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  final Product product;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onAdd;

  const _ProductRow({
    super.key,
    required this.product,
    required this.onTap,
    required this.onLongPress,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final status = _stockStatus(product, colors);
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            children: [
              ProductThumb(product: product, size: 52),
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
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _priceLabel(product),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (product.category.isNotEmpty || status != null) ...[
                      const SizedBox(height: 3),
                      Text.rich(
                        TextSpan(children: [
                          if (product.category.isNotEmpty)
                            TextSpan(text: product.category),
                          if (product.category.isNotEmpty && status != null)
                            const TextSpan(text: '  ·  '),
                          if (status != null)
                            TextSpan(
                              text: status.$1,
                              style: TextStyle(
                                color: status.$2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _AddButton(name: product.name, onTap: onAdd),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onAdd;

  const _ProductTile({
    super.key,
    required this.product,
    required this.onTap,
    required this.onLongPress,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final status = _stockStatus(product, colors);
    final alert =
        status != null && (product.isLowStock || product.isOutOfStock);
    final subtitle = [
      if (product.category.isNotEmpty) product.category,
      if (product.unit != Product.defaultUnit) tr('per {unit}', {'unit': unitLabel(product.unit)}),
      if (product.shelf.isNotEmpty) product.shelf,
    ].join(' · ');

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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProductThumb(product: product, size: 56),
                  const Spacer(),
                  if (alert)
                    Flexible(
                      flex: 3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: product.isOutOfStock
                              ? colors.dangerSoft
                              : colors.warningSoft,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          product.isOutOfStock
                              ? tr('Out')
                              : tr('{stock} left', {'stock': qtyWithUnit(product.stock, product.unit)}),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: status.$2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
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
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatTzs(product.price),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _AddButton(name: product.name, onTap: onAdd),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
