import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../sales/presentation/bloc/sales_bloc.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';
import '../widgets/inventory_widgets.dart';

/// Products that are out of stock or running low, with how fast they sell.
/// Route: /inventory/alerts.
class StockAlertsPage extends StatelessWidget {
  /// Fixed clock for tests.
  final DateTime? now;

  const StockAlertsPage({super.key, this.now});

  Future<void> _editLevel(BuildContext context, Product p) async {
    final cubit = context.read<InventoryCubit>();
    final products = context.read<ProductBloc>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await showAppSheet<int>(
      context: context,
      title: 'Alert for ${p.name}',
      subtitle: 'Warn me when stock is at or below this many.',
      builder: (_) => _LevelBody(product: p),
    );
    if (result == null) return;
    await cubit.setReorderLevel(p, result < 0 ? null : result);
    products.add(LoadProducts());
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(result < 0
            ? 'Alert level reset for ${p.name}'
            : 'Alert at $result for ${p.name}'),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final sales = context.select((SalesBloc b) => b.state.allSales);
    final s = StockSummary.of(products);
    final sold = unitsSold(sales, now: now ?? DateTime.now());
    final all = [...s.out, ...s.low];

    Widget row(Product p) => _AlertRow(
          product: p,
          soldLately: sold[p.id] ?? 0,
          onTap: () => _editLevel(context, p),
          onRestock: () => context.push('/inventory/receive', extra: [p]),
        );

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const InventoryHeader(title: 'Stock alerts'),
            Expanded(
              child: all.isEmpty
                  ? const Center(
                      child: EmptyState(
                        icon: Icons.check_circle_outline_rounded,
                        title: 'Everything is stocked',
                        message: 'Products that run low will show here.',
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                      children: [
                        AppButton(
                          label: all.length == 1
                              ? 'Restock it'
                              : 'Restock all ${all.length}',
                          icon: Icons.move_to_inbox_outlined,
                          onPressed: () =>
                              context.push('/inventory/receive', extra: all),
                        ),
                        if (s.out.isNotEmpty) ...[
                          SectionTitle('Out of stock (${s.out.length})'),
                          MenuGroup(children: [for (final p in s.out) row(p)]),
                        ],
                        if (s.low.isNotEmpty) ...[
                          SectionTitle('Running low (${s.low.length})'),
                          MenuGroup(children: [for (final p in s.low) row(p)]),
                        ],
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                          child: Text(
                            'Tap a product to change when it alerts.',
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
  final int soldLately;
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
                    '${stockLabel(p)} · alert at ${p.alertLevel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: out ? colors.danger : colors.textSecondary,
                    ),
                  ),
                  Text(
                    soldLately == 0
                        ? 'No sales in 30 days'
                        : 'Sold $soldLately in 30 days',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Restock ${p.name}',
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
  late final _level =
      TextEditingController(text: '${widget.product.alertLevel}');

  int get _value => int.tryParse(_level.text.trim()) ?? 0;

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
              onMinus: _value > 0
                  ? () => setState(() => _level.text = '${_value - 1}')
                  : null,
              onPlus: () => setState(() => _level.text = '${_value + 1}'),
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Now ${stockLabel(widget.product)}.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (widget.product.reorderLevel != null) ...[
                Expanded(
                  child: AppButton(
                    label: 'Use ${Product.lowStockThreshold}',
                    style: AppButtonStyle.secondary,
                    onPressed: () => Navigator.of(context).pop(-1),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: AppButton(
                  label: 'Save',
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
