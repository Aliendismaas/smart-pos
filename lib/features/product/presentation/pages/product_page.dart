import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../catalogue/catalogue.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/total_card.dart';
import '../../../inventory/presentation/inventory_cubit.dart';
import '../../../inventory/presentation/stock_summary.dart';
import '../../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../../sales/presentation/bloc/sales_bloc.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../staff/staff.dart';
import '../../domain/entities/food_label.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';
import '../product_sales.dart';
import '../widgets/add_to_cart.dart';
import '../widgets/delete_product.dart';
import '../widgets/print_product_label.dart';
import '../widgets/product_thumb.dart';

part 'product_page_desktop.dart';

/// All about one product: price, stock, what it earned, its details and
/// history. Route: /products/view/:id.
class ProductPage extends StatelessWidget
    implements DesktopLayout {
  final String id;

  /// Shown until the products are loaded.
  final Product? product;

  const ProductPage({super.key, required this.id, this.product});

  Product? _find(ProductState state) =>
      state.products.where((p) => p.id == id).firstOrNull;

  Future<void> _share(BuildContext context, Product p) {
    final shop = context.read<ShopBloc>().state;
    return CatalogueShare.product(
        p, shop is ShopLoaded ? shop.shop : const Shop());
  }

  Future<void> _copy(BuildContext context, Product p) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: p.barcode));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('Copied {code}', {'code': p.barcode})),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return BlocConsumer<ProductBloc, ProductState>(
      listenWhen: (before, after) =>
          _find(before) != null && _find(after) == null,
      // Deleted here, in the form above, or on another phone.
      listener: (context, _) {
        if (ModalRoute.of(context)?.isCurrent ?? false) context.goBack('/products');
      },
      builder: (context, state) {
        final p = _find(state) ??
            (state.status == ProductStatus.loaded ? null : product);
        // A computer has room for it all side by side.
        if (p != null && DesktopScope.of(context)) {
          return _DesktopProduct(page: this, product: p);
        }
        return Scaffold(
          backgroundColor: colors.panel,
          bottomNavigationBar: p == null
              ? null
              : _CartBar(product: p, onTap: () => addToCart(context, p)),
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                InventoryHeader(
                  backTo: '/products',
                  title: p?.name ?? '',
                  actions: [
                    if (p != null) ...[
                      HeaderAction(
                        icon: AppIcons.edit,
                        tooltip: tr('Edit product'),
                        onPressed: () =>
                            context.push('/products/edit/$id', extra: p),
                      ),
                      HeaderAction(
                        icon: AppIcons.delete,
                        tooltip: tr('Delete product'),
                        color: colors.danger,
                        onPressed: () => deleteProduct(context, p),
                      ),
                    ],
                  ],
                ),
                Expanded(
                  child: p == null
                      ? Center(
                          child: EmptyState(
                            icon: AppIcons.notFound,
                            title: tr('Product not found'),
                          ),
                        )
                      : _body(context, p),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// "250 g · Keeps 5 days", or what the page is for while it is empty.
  static String _foodSummary(FoodLabel? label) {
    final text = [
      label?.netQuantity ?? '',
      if (label?.shelfLifeDays case final int days)
        trn(days, 'Keeps {n} day', 'Keeps {n} days'),
    ].where((s) => s.isNotEmpty).join(' · ');
    return text.isEmpty ? tr('For packed food labels') : text;
  }

  Widget _body(BuildContext context, Product p) {
    final staff = StaffSession.instance;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        _ProductHero(product: p),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (icon, label, onTap) in [
              (
                AppIcons.price,
                tr('Print label'),
                () {
                  context.push('/products/labels', extra: [p.id]);
                }
              ),
              (AppIcons.share, tr('Share'), () => _share(context, p)),
              (AppIcons.copy, tr('Copy code'), () => _copy(context, p)),
              (
                AppIcons.qr,
                tr('Print QR'),
                () => ProductLabelPrinter.qr(context, p)
              ),
            ])
              Expanded(
                child: QuickAction(icon: icon, label: label, onTap: onTap),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _Figures(product: p, showSales: staff.can(Permission.viewReports)),
        SectionTitle(tr('Details')),
        _Details(product: p),
        const SizedBox(height: 12),
        MenuGroup(children: [
          MenuTile(
            key: const ValueKey('food-label'),
            icon: AppIcons.food,
            title: tr('Food label details'),
            subtitle: _foodSummary(p.foodLabel),
            onTap: () => context.push('/products/view/$id/food'),
          ),
          if (p.foodLabel != null)
            MenuTile(
              icon: AppIcons.printer,
              title: tr('Print food label'),
              onTap: () => ProductLabelPrinter.food(context, p),
            ),
        ]),
        _History(product: p, canSeeAll: staff.can(Permission.manageStock)),
      ],
    );
  }
}

/// Photo, name, code, and the three numbers asked for most.
class _ProductHero extends StatelessWidget {
  final Product product;

  const _ProductHero({required this.product});

  @override
  Widget build(BuildContext context) {
    final p = product;
    final soft = Colors.white.withValues(alpha: 0.78);

    Widget number(String label, String value, {bool attention = false}) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: soft)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: attention ? const Color(0xFFFFD48A) : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        );

    return HeroCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            children: [
              // White behind, so one without a photo stands out on the card.
              ClipRRect(
                borderRadius: BorderRadius.circular(64 * 0.3),
                child: ColoredBox(
                  color: Colors.white,
                  child: ProductThumb(product: p, size: 64),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (p.category.isNotEmpty) p.category,
                        p.barcode,
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.3, color: soft),
                    ),
                  ],
                ),
              ),
              if (p.barcode.isNotEmpty) ...[
                const SizedBox(width: 10),
                // Dark on white, so a phone can scan it from the screen.
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: BarcodeWidget(
                    barcode: Barcode.qrCode(),
                    data: p.barcode,
                    width: 50,
                    height: 50,
                    drawText: false,
                    errorBuilder: (_, __) => const SizedBox.square(
                        dimension: 50,
                        child: Icon(AppIcons.qr, color: Colors.black54)),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Divider(
              height: 1,
              thickness: 1,
              color: Colors.white.withValues(alpha: 0.2)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              number(tr('Price'), formatTzs(p.price)),
              const SizedBox(width: 12),
              number(
                tr('Stock'),
                p.trackStock ? qtyWithUnit(p.stock, p.unit) : '—',
                attention: p.isLowStock || p.isOutOfStock,
              ),
              const SizedBox(width: 12),
              number(
                  tr('Cost'), p.costPrice > 0 ? formatTzs(p.costPrice) : '—'),
            ],
          ),
        ],
      ),
    );
  }
}

/// Profit on one, what the stock is worth, and what was sold.
class _Figures extends StatelessWidget {
  final Product product;
  final bool showSales;

  const _Figures({required this.product, required this.showSales});

  @override
  Widget build(BuildContext context) {
    final p = product;
    final profit = p.unitProfit;
    final sales = context.select((SalesBloc b) => b.state.allSales);
    final sold = showSales ? ProductSales.of(p.id, sales) : null;

    Widget pair(Widget a, Widget b) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: a),
              const SizedBox(width: 10),
              Expanded(child: b),
            ],
          ),
        );

    return Column(
      children: [
        pair(
          _Figure(
            icon: AppIcons.trend,
            value: profit == null ? '—' : formatTzs(profit),
            label: tr('Margin / unit'),
            bad: profit != null && profit < 0,
          ),
          _Figure(
            icon: AppIcons.stock,
            value: p.trackStock && p.costPrice > 0
                ? formatTzs(p.stock * p.costPrice)
                : '—',
            label: tr('Stock value'),
          ),
        ),
        if (sold != null) ...[
          const SizedBox(height: 10),
          pair(
            _Figure(
              icon: AppIcons.bag,
              value: formatQty(sold.units),
              label: tr('Units sold'),
            ),
            _Figure(
              icon: AppIcons.wallet,
              value: formatTzs(sold.revenue),
              label: tr('Revenue'),
            ),
          ),
        ],
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final bool bad;

  const _Figure({
    required this.icon,
    required this.value,
    required this.label,
    this.bad = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      child: MergeSemantics(
        child: Row(
          children: [
            IconChip(
              icon: icon,
              size: 36,
              color: Colors.white,
              background: colors.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: bad ? colors.danger : colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Details extends StatelessWidget {
  final Product product;

  const _Details({required this.product});

  @override
  Widget build(BuildContext context) {
    final p = product;
    return MenuGroup(children: [
      for (final (icon, label, value) in [
        (
          AppIcons.price,
          tr('Category'),
          p.category.isEmpty ? tr('No category') : p.category
        ),
        (AppIcons.weight, tr('Sold by'), unitLabel(p.unit)),
        (AppIcons.barcode, tr('Product code'), p.barcode),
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
        (
          AppIcons.bell,
          tr('Low-stock alert'),
          p.trackStock
              ? tr('At {qty}', {'qty': qtyWithUnit(p.alertLevel, p.unit)})
              : tr('Off')
        ),
        (
          AppIcons.tracked,
          tr('Tracks stock'),
          p.trackStock ? tr('Yes') : tr('No')
        ),
        if (p.addedAt case final DateTime added)
          (
            AppIcons.calendar,
            tr('Added on'),
            DateFormat('d MMM y').format(added)
          ),
        if (p.description.trim().isNotEmpty)
          (AppIcons.info, tr('Description'), p.description.trim()),
      ])
        _DetailRow(icon: icon, label: label, value: value),
    ]);
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow(
      {required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final long = value.length > 40;
    final name = Text(
      label,
      style: TextStyle(fontSize: 15, color: colors.textSecondary),
    );
    final shown = Text(
      value,
      textAlign: long ? TextAlign.start : TextAlign.end,
      style: TextStyle(
        fontSize: 15,
        height: long ? 1.4 : null,
        fontWeight: long ? FontWeight.w400 : FontWeight.w600,
        color: colors.textPrimary,
      ),
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          crossAxisAlignment:
              long ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            IconChip(icon: icon),
            const SizedBox(width: 12),
            // A long text goes under its name.
            if (long)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, const SizedBox(height: 2), shown],
                ),
              )
            else ...[
              // The longer text gets more of the line; bold needs more room.
              Expanded(flex: 30 + label.length * 10, child: name),
              const SizedBox(width: 8),
              Expanded(flex: 30 + value.length * 12, child: shown),
            ],
          ],
        ),
      ),
    );
  }
}

/// The latest sales, deliveries and counts of this product.
class _History extends StatelessWidget {
  final Product product;
  final bool canSeeAll;

  const _History({required this.product, required this.canSeeAll});

  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final id = product.id;
    final moves = context.select((InventoryCubit c) => c.state.moves);
    final sales = context.select((SalesBloc b) => b.state.allSales);
    final events = StockEvent.merge(
      [...moves.where((m) => m.productId == id)],
      [...sales.where((s) => s.items.any((i) => i.productId == id))],
    ).where((e) => e.productId == id).toList();

    return Column(
      children: [
        SectionTitle(
          tr('History'),
          actionLabel:
              canSeeAll && events.length > _shown ? tr('View all') : null,
          onAction: () => context.push(Uri(
              path: '/inventory/history',
              queryParameters: {'q': product.name}).toString()),
        ),
        if (events.isEmpty)
          SectionCard(
            child: EmptyState(
              icon: AppIcons.history,
              title: tr('Nothing yet'),
              message: tr('Sales, deliveries and counts of this product will '
                  'show here.'),
            ),
          )
        else
          MenuGroup(children: [
            for (final e in events.take(_shown))
              StockEventRow(event: e, showDate: true, showName: false),
          ]),
      ],
    );
  }
}

class _CartBar extends StatelessWidget {
  final Product product;
  final VoidCallback onTap;

  const _CartBar({required this.product, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: AppButton(
            label: '${tr('Add to cart')} · ${formatTzs(product.price)}',
            icon: AppIcons.add,
            style: AppButtonStyle.coral,
            onPressed: onTap,
          ),
        ),
      ),
    );
  }
}
