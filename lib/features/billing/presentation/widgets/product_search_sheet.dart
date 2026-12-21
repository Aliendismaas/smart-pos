import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../product/presentation/widgets/product_thumb.dart';
import '../bloc/billing_bloc.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';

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
      padding: const EdgeInsets.fromLTRB(20, 6, 16, 8),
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
          const SizedBox(width: 8),
          HeaderAction(
            icon: AppIcons.close,
            tooltip: tr('Close'),
            onPressed: () => Navigator.pop(context, ProductSearchResult.done),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(PosColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: AppSearchField(
        controller: _searchController,
        hint: tr('Search name or barcode'),
        autofocus: true,
        onChanged: (v) => setState(() => _query = v),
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
              child: Icon(AppIcons.notFound,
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
            AppButton(
              label: tr('Add new product'),
              icon: AppIcons.add,
              style: AppButtonStyle.tonal,
              expand: false,
              height: 46,
              onPressed: () =>
                  Navigator.pop(context, ProductSearchResult.addNewProduct),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(PosColors colors) {
    void close() => Navigator.pop(context, ProductSearchResult.done);
    return BlocBuilder<BillingBloc, BillingState>(
      buildWhen: (p, c) => p.cartItems != c.cartItems,
      builder: (context, state) {
        // 1.5 kg of sugar is one item; 3 sodas are three.
        final count = state.cartItems.fold<int>(
            0, (sum, i) => sum + (i.allowsDecimals ? 1 : i.quantity.round()));
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: count == 0
                ? AppButton(
                    label: tr('Close'),
                    style: AppButtonStyle.secondary,
                    onPressed: close,
                  )
                : _DoneBar(
                    // The last ones added, newest in front.
                    latest: [
                      for (final i in state.cartItems.reversed.take(3))
                        i.product,
                    ],
                    count: count,
                    total: state.totalAmount,
                    onTap: close,
                  ),
          ),
        );
      },
    );
  }
}

/// Wide button with what is in the cart: pictures, count and total.
class _DoneBar extends StatelessWidget {
  final List<Product> latest;
  final int count;
  final double total;
  final VoidCallback onTap;

  const _DoneBar({
    required this.latest,
    required this.count,
    required this.total,
    required this.onTap,
  });

  static const double _face = 30;
  static const double _step = 19;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.primaryColor,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            children: [
              const SizedBox(width: 6),
              ExcludeSemantics(
                child: SizedBox(
                  width: _face + _step * (latest.length - 1),
                  height: _face,
                  child: Stack(
                    children: [
                      for (var i = latest.length - 1; i >= 0; i--)
                        Positioned(
                          left: i * _step,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                                color: Colors.white, shape: BoxShape.circle),
                            child: ClipOval(
                              child: ProductThumb(
                                  product: latest[i], size: _face - 4),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Done'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      trn(count, '{n} item', '{n} items'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                constraints: BoxConstraints(
                    minHeight: 40,
                    maxWidth: MediaQuery.sizeOf(context).width * 0.46),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatTzs(total),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryColor,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(AppIcons.check,
                        size: 18, color: AppTheme.primaryColor),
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
    final price = formatTzs(product.price);

    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: colors.isDark ? BorderSide(color: colors.border) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onAdd,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              ProductThumb(product: product, size: 46),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15.5,
                        height: 1.25,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      product.unit == Product.defaultUnit
                          ? price
                          : '$price / ${unitLabel(product.unit)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (product.trackStock) _stock(),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: Motion.of(context, Motion.fast),
                child: inCart
                    ? _PillStepper(
                        key: const ValueKey('stepper'),
                        quantity: quantity,
                        colors: colors,
                        onPlus: () => onQuantityChanged(roundQty(quantity + 1)),
                        onMinus: () => onQuantityChanged(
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

  Widget _stock() {
    final stock = qtyWithUnit(product.stock, product.unit);
    final (String text, Color color) = product.isOutOfStock
        ? (tr('Out of stock'), colors.danger)
        : product.isLowStock
            ? (tr('Low · {stock} left', {'stock': stock}), colors.warning)
            : (tr('{stock} in stock', {'stock': stock}), colors.textSecondary);
    return Padding(
      padding: const EdgeInsets.only(top: 1),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12.5, color: color),
      ),
    );
  }
}

/// Quantity in the cart, in a soft coral pill so added rows stand out.
class _PillStepper extends StatelessWidget {
  final double quantity;
  final PosColors colors;
  final VoidCallback onPlus;
  final VoidCallback onMinus;

  const _PillStepper({
    super.key,
    required this.quantity,
    required this.colors,
    required this.onPlus,
    required this.onMinus,
  });

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String tooltip, VoidCallback onTap) => Tooltip(
          message: tooltip,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 34,
              height: 36,
              child: Icon(icon, size: 17, color: colors.coral),
            ),
          ),
        );
    return Material(
      color: colors.coralSoft,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // At 1 the minus takes the product out of the cart.
          step(AppIcons.minus,
              quantity > 1 ? tr('One less') : tr('Remove item'), onMinus),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 18),
            child: RollingCount(
              value: quantity,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: colors.coral,
              ),
            ),
          ),
          step(AppIcons.add, tr('One more'), onPlus),
        ],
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
        color: colors.accentSoft,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 36,
            child: Icon(AppIcons.add, color: colors.accent, size: 19),
          ),
        ),
      ),
    );
  }
}
