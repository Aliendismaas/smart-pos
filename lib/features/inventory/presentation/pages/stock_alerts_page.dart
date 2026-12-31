import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/detail_parts.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../domain/stock_places.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';
import '../widgets/inventory_widgets.dart';
import 'move_stock_page.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';
import '../../../sales/presentation/sales_of.dart';

part 'stock_alerts_desktop.dart';

/// Products that are out of stock or running low, with how fast they sell.
/// Route: /inventory/alerts.
class StockAlertsPage extends StatelessWidget implements DesktopLayout {
  /// Fixed clock for tests.
  final DateTime? now;

  const StockAlertsPage({super.key, this.now});

  Future<void> _editLevel(BuildContext context, Product p) async {
    final cubit = context.read<InventoryCubit>();
    final products = context.read<ProductBloc>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await showAppSheet<double>(
      context: context,
      title: tr('Alert for {name}', {'name': p.name}),
      subtitle: tr('Warn me when stock is at or below this many.'),
      builder: (_) => _LevelBody(product: p),
    );
    if (result == null) return;
    await cubit.setReorderLevel(p, result < 0 ? null : result);
    products.add(LoadProducts());
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(result < 0
            ? tr('Alert level reset for {name}', {'name': p.name})
            : tr('Alert at {result} for {name}', {'result': formatQty(result), 'name': p.name})),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final at = now ?? DateTime.now();
    final sales = context
        .watchSales()
        .since(DateTime(at.year, at.month, at.day - 31));
    final s = StockSummary.of(products);
    final sold = unitsSold(sales, now: at);
    final all = [...s.out, ...s.low];
    final bring = context
        .select((InventoryCubit c) => c.state.book)
        .toBring(products);

    /// Enough to get the shop back above the alert level, from each place.
    void moveFrom(StockPlace place) => context.push('/inventory/move',
        extra: MoveStart(from: place, units: {
          for (final b in bring)
            if (b.from.id == place.id)
              b.product: (b.product.alertLevel * 2).clamp(1, double.infinity),
        }));

    Widget row(Product p) => _AlertRow(
          product: p,
          soldLately: sold[p.id] ?? 0,
          onTap: () => _editLevel(context, p),
          onRestock: () => context.push('/inventory/receive', extra: [p]),
        );

    if (DesktopScope.of(context)) {
      return _DesktopAlerts(
        page: this,
        out: s.out,
        low: s.low,
        sold: sold,
        bring: bring,
        moveFrom: moveFrom,
      );
    }

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Stock alerts')),
            Expanded(
              child: all.isEmpty && bring.isEmpty
                  ? Center(
                      child: EmptyState(
                        icon: Icons.check_circle_outline_rounded,
                        title: tr('Everything is stocked'),
                        message: tr('Products that run low will show here.'),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                      children: [
                        if (bring.isNotEmpty) ...[
                          SectionTitle(tr('Bring to the shop ({count})', {'count': bring.length}),
                              padding: const EdgeInsets.fromLTRB(4, 4, 4, 12)),
                          MenuGroup(children: [
                            for (final b in bring)
                              MenuTile(
                                key: ValueKey('bring-${b.product.id}'),
                                icon: Icons.swap_horiz_rounded,
                                title: b.product.name,
                                subtitle: tr('{n} in {place}', {
                                  'n': qtyWithUnit(b.there, b.product.unit),
                                  'place': b.from.name,
                                }),
                                onTap: () => moveFrom(b.from),
                              ),
                          ]),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        if (all.isNotEmpty) ...[
                        AppButton(
                          key: const ValueKey('order-low'),
                          label: tr('Order from a supplier'),
                          icon: Icons.local_shipping_outlined,
                          onPressed: () => context
                              .push('/inventory/orders/new', extra: all),
                        ),
                        const SizedBox(height: 10),
                        AppButton(
                          style: AppButtonStyle.secondary,
                          label: all.length == 1
                              ? tr('Restock it')
                              : tr('Restock all {count}', {'count': all.length}),
                          icon: Icons.move_to_inbox_outlined,
                          onPressed: () =>
                              context.push('/inventory/receive', extra: all),
                        ),
                        ],
                        if (s.out.isNotEmpty) ...[
                          SectionTitle(tr('Out of stock ({count})', {'count': s.out.length})),
                          MenuGroup(children: [for (final p in s.out) row(p)]),
                        ],
                        if (s.low.isNotEmpty) ...[
                          SectionTitle(tr('Running low ({count})', {'count': s.low.length})),
                          MenuGroup(children: [for (final p in s.low) row(p)]),
                        ],
                        if (all.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                          child: Text(
                            tr('Tap a product to change when it alerts.'),
                            style: TextStyle(
                                fontSize: 13, color: colors.textSecondary),
                          ),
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

class _AlertRow extends StatelessWidget {
  final Product product;
  final double soldLately;
  final VoidCallback onTap;
  final VoidCallback onRestock;

  const _AlertRow({
    required this.product,
    required this.soldLately,
    required this.onTap,
    required this.onRestock,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    final out = p.isOutOfStock;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        child: Row(
          children: [
            IconChip(
              icon: out
                  ? Icons.remove_shopping_cart_outlined
                  : Icons.trending_down_rounded,
              color: out ? colors.danger : colors.warning,
              background: out ? colors.dangerSoft : colors.warningSoft,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    tr('{p} · alert at {alertLevel}', {'p': stockLabel(p), 'alertLevel': formatQty(p.alertLevel)}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: out ? colors.danger : colors.textSecondary,
                    ),
                  ),
                  Text(
                    soldLately == 0
                        ? tr('No sales in 30 days')
                        : tr('Sold {soldLately} in 30 days', {'soldLately': qtyWithUnit(soldLately, product.unit)}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: tr('Restock {name}', {'name': p.name}),
              onPressed: onRestock,
              style: IconButton.styleFrom(backgroundColor: colors.accentSoft),
              icon: Icon(Icons.add_rounded, color: colors.accent),
            ),
          ],
        ),
      ),
    );
  }
}

/// Returns the new level, or -1 for "use the default".
class _LevelBody extends StatefulWidget {
  final Product product;

  const _LevelBody({required this.product});

  @override
  State<_LevelBody> createState() => _LevelBodyState();
}

class _LevelBodyState extends State<_LevelBody> {
  late final _level = TextEditingController(
      text: plainQty(widget.product.alertLevel));

  double get _value => parseQty(_level.text) ?? 0;

  void _set(double v) =>
      setState(() => _level.text = plainQty(v < 0 ? 0 : v));

  @override
  void dispose() {
    _level.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: QuantityStepper(
              controller: _level,
              decimal: widget.product.allowsDecimals,
              onMinus: _value > 0 ? () => _set(_value - 1) : null,
              onPlus: () => _set(_value + 1),
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr('Now {product}.', {'product': stockLabel(widget.product)}),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (widget.product.reorderLevel != null) ...[
                Expanded(
                  child: AppButton(
                    label: tr('Use {lowStockThreshold}', {'lowStockThreshold': Product.lowStockThreshold}),
                    style: AppButtonStyle.secondary,
                    onPressed: () => Navigator.of(context).pop(-1),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: AppButton(
                  label: tr('Save'),
                  icon: Icons.check_rounded,
                  onPressed: () => Navigator.of(context).pop(_value),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
