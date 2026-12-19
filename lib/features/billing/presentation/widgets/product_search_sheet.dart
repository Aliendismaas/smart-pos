import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/ui/motion.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../bloc/billing_bloc.dart';
import 'quantity_stepper.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

final NumberFormat _money = NumberFormat('#,##0.##');

/// What the cashier chose when the sheet closed.
enum ProductSearchResult { done, addNewProduct }

/// Backup to scanning: find a product by name (or part of its code), tap to
/// add it, and adjust the quantity with − / +. The sheet stays open so
/// several items can be added in one go.
Future<ProductSearchResult?> showProductSearchSheet(BuildContext context) {
  return showModalBottomSheet<ProductSearchResult>(
    sheetAnimationStyle: Motion.sheet,
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => MultiBlocProvider(
      providers: [
        BlocProvider.value(value: context.read<ProductBloc>()),
        BlocProvider.value(value: context.read<BillingBloc>()),
      ],
      child: const _ProductSearchSheet(),
    ),
  );
}

class _ProductSearchSheet extends StatefulWidget {
  const _ProductSearchSheet();

  @override
  State<_ProductSearchSheet> createState() => _ProductSearchSheetState();
}

class _ProductSearchSheetState extends State<_ProductSearchSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Product> _filter(List<Product> products) {
    final q = _query.trim().toLowerCase();
    final result = q.isEmpty
        ? [...products]
        : products
            .where((p) =>
                p.name.toLowerCase().contains(q) || p.barcode.contains(q))
            .toList();
    // Names that start with the query first, then alphabetical. The order
    // doesn't depend on the cart, so rows don't jump while tapping.
    result.sort((a, b) {
      if (q.isNotEmpty) {
        final aStarts = a.name.toLowerCase().startsWith(q);
        final bStarts = b.name.toLowerCase().startsWith(q);
        if (aStarts != bStarts) return aStarts ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return result;
  }

  void _add(Product product) {
    HapticFeedback.selectionClick();
    context.read<BillingBloc>().add(AddProductToCartEvent(product));
  }

  void _setQuantity(Product product, double quantity) {
    HapticFeedback.selectionClick();
    final bloc = context.read<BillingBloc>();
    if (quantity <= 0) {
      bloc.add(RemoveProductFromCartEvent(product.id));
    } else {
      bloc.add(UpdateQuantityEvent(product.id, quantity));
    }
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final media = MediaQuery.of(context);

    return Padding(
      // Keep the search field and list above the keyboard.
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Container(
        height: media.size.height * 0.88,
        decoration: BoxDecoration(
          color: colors.panel,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              decoration: BoxDecoration(
                color: colors.textSecondary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            _buildHeader(colors),
            _buildSearchField(colors),
            Expanded(
              child: BlocBuilder<ProductBloc, ProductState>(
                builder: (context, productState) {
                  final results = _filter(productState.products);
                  if (results.isEmpty) return _buildNoResults(colors);

                  return BlocBuilder<BillingBloc, BillingState>(
                    buildWhen: (p, c) => p.cartItems != c.cartItems,
                    builder: (context, billingState) {
                      final inCart = {
                        for (final item in billingState.cartItems)
                          if (!item.asPack) item.product.id: item.quantity,
                      };
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: results.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final product = results[i];
                          return _ProductRow(
                            key: ValueKey(product.id),
                            product: product,
                            quantity: inCart[product.id] ?? 0,
                            colors: colors,
                            onAdd: () => _add(product),
                            onQuantityChanged: (q) => _setQuantity(product, q),
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
            _buildFooter(colors),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(PosColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Add items'),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('Tap a product to add it · − / + to adjust'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.pop(context, ProductSearchResult.done),
            icon: const Icon(Icons.close_rounded),
            color: colors.textSecondary,
            tooltip: tr('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(PosColors colors) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.border),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: TextField(
        controller: _searchController,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onChanged: (v) => setState(() => _query = v),
        style: TextStyle(color: colors.textPrimary, fontSize: 15),
        decoration: InputDecoration(
          hintText: tr('Search name or barcode'),
          hintStyle: TextStyle(color: colors.textSecondary),
          prefixIcon: Icon(Icons.search_rounded, color: colors.textSecondary),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  onPressed: _clearSearch,
                  icon: const Icon(Icons.cancel_rounded, size: 20),
                  color: colors.textSecondary,
                  tooltip: tr('Clear search'),
                ),
          filled: true,
          fillColor: colors.card,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: colors.accent, width: 1.5),
          ),
        ),
      ),
    );
  }

  Widget _buildNoResults(PosColors colors) {
    final q = _query.trim();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.search_off_rounded,
                  size: 30, color: colors.accent),
            ),
            const SizedBox(height: 14),
            Text(
              q.isEmpty ? tr('No products yet') : tr('No product matches "{q}"', {'q': q}),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Add it to your products, then it will show up here.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () =>
                  Navigator.pop(context, ProductSearchResult.addNewProduct),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.accent,
                side: BorderSide(color: colors.accent.withValues(alpha: 0.4)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(tr('Add new product')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(PosColors colors) {
    return BlocBuilder<BillingBloc, BillingState>(
      buildWhen: (p, c) => p.cartItems != c.cartItems,
      builder: (context, state) {
        // 1.5 kg of sugar is one item; 3 sodas are three.
        final count = state.cartItems.fold<int>(
            0, (sum, i) => sum + (i.allowsDecimals ? 1 : i.quantity.round()));
        return Container(
          decoration: BoxDecoration(
            color: colors.panel,
            border: Border(top: BorderSide(color: colors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          count == 0
                              ? tr('CART IS EMPTY')
                              : trn(count, 'IN CART · {n} ITEM', 'IN CART · {n} ITEMS'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'TZS ${_money.format(state.totalAmount)}',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: () =>
                          Navigator.pop(context, ProductSearchResult.done),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryColor,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(count == 0 ? tr('Close') : tr('Done'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 15)),
                          if (count > 0) ...[
                            const SizedBox(width: 8),
                            const Icon(Icons.check_rounded, size: 20),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProductRow extends StatelessWidget {
  final Product product;
  final double quantity;
  final PosColors colors;
  final VoidCallback onAdd;
  final ValueChanged<double> onQuantityChanged;

  const _ProductRow({
    super.key,
    required this.product,
    required this.quantity,
    required this.colors,
    required this.onAdd,
    required this.onQuantityChanged,
  });

  @override
  Widget build(BuildContext context) {
    final inCart = quantity > 0;
    final name = product.name.trim();
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();

    return Material(
      color: inCart ? colors.accent.withValues(alpha: 0.08) : colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: inCart ? colors.accent.withValues(alpha: 0.45) : colors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onAdd,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: inCart
                      ? colors.accent
                      : colors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: inCart
                    ? const Icon(Icons.check_rounded,
                        color: Colors.white, size: 22)
                    : Text(
                        initial,
                        style: TextStyle(
                          color: colors.accent,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
              ),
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
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          product.unit == Product.defaultUnit
                              ? 'TZS ${_money.format(product.price)}'
                              : 'TZS ${_money.format(product.price)} / ${unitLabel(product.unit)}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.textSecondary,
                          ),
                        ),
                        if (product.trackStock) _buildStockChip(),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                child: inCart
                    ? QuantityStepper(
                        key: const ValueKey('stepper'),
                        quantity: quantity,
                        colors: colors,
                        onIncrement: () =>
                            onQuantityChanged(roundQty(quantity + 1)),
                        onDecrement: () => onQuantityChanged(
                            quantity > 1 ? roundQty(quantity - 1) : 0),
                      )
                    : _AddButton(
                        key: const ValueKey('add'),
                        colors: colors,
                        tooltip: tr('Add {name}', {'name': product.name}),
                        onPressed: onAdd,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStockChip() {
    final Color color;
    final String text;
    if (product.isOutOfStock) {
      color = AppTheme.errorColor;
      text = tr('Out of stock');
    } else if (product.isLowStock) {
      color = const Color(0xFFD97706);
      text = tr('Low · {stock} left', {'stock': qtyWithUnit(product.stock, product.unit)});
    } else {
      color = AppTheme.successColor;
      text = tr('{stock} in stock', {'stock': qtyWithUnit(product.stock, product.unit)});
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  final PosColors colors;
  final String tooltip;
  final VoidCallback onPressed;

  const _AddButton({
    super.key,
    required this.colors,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(Icons.add_rounded, color: colors.accent, size: 22),
          ),
        ),
      ),
    );
  }
}
