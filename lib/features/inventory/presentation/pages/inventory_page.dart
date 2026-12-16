import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';
import '../widgets/inventory_widgets.dart';

/// Stock value, what needs restocking, and the stock tasks.
/// Route: /inventory.
class InventoryPage extends StatelessWidget {
  const InventoryPage({super.key});

  Future<void> _writeOff(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final move = await startWriteOff(context);
    if (move == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${-move.quantity} × ${move.productName} written off'),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final moves = context.select((InventoryCubit c) => c.state.moves);
    final s = StockSummary.of(products);
    final recent = StockEvent.merge(moves.take(5).toList(), const []);

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const InventoryHeader(title: 'Inventory'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  HeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Stock value at cost',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: AnimatedAmount(
                            value: s.valueAtCost,
                            format: formatTzs,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                        Text(
                          'Sells for ${formatTzs(s.valueAtPrice)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(height: 16),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: HeroStatTile(
                                  icon: Icons.inventory_2_outlined,
                                  value: '${s.units}',
                                  label: 'units',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: HeroStatTile(
                                  icon: Icons.category_outlined,
                                  value: '${s.tracked}',
                                  label: 'products',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: HeroStatTile(
                                  icon: Icons.warning_amber_rounded,
                                  value: '${s.needRestock}',
                                  label: 'to restock',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (s.withoutCost > 0) ...[
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.warningSoft,
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline_rounded,
                              color: colors.warning, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              s.withoutCost == 1
                                  ? '1 product in stock has no cost price, '
                                      'so its value is left out.'
                                  : '${s.withoutCost} products in stock have '
                                      'no cost price, so their value is left '
                                      'out.',
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.35,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  MenuGroup(children: [
                    MenuTile(
                      icon: Icons.move_to_inbox_outlined,
                      title: 'Receive stock',
                      subtitle: 'Add a delivery from a supplier',
                      iconColor: colors.success,
                      iconBackground: colors.successSoft,
                      onTap: () => context.push('/inventory/receive'),
                    ),
                    MenuTile(
                      icon: Icons.fact_check_outlined,
                      title: 'Stock count',
                      subtitle: 'Count the shelves and correct stock',
                      iconColor: colors.warning,
                      iconBackground: colors.warningSoft,
                      onTap: () => context.push('/inventory/count'),
                    ),
                    MenuTile(
                      icon: Icons.report_gmailerrorred_rounded,
                      title: 'Damaged or lost',
                      subtitle: "Write off stock you can't sell",
                      iconColor: colors.danger,
                      iconBackground: colors.dangerSoft,
                      onTap: () => _writeOff(context),
                    ),
                  ]),
                  const SizedBox(height: AppSpacing.md),
                  MenuGroup(children: [
                    MenuTile(
                      icon: Icons.notifications_active_outlined,
                      title: 'Stock alerts',
                      subtitle: s.needRestock == 0
                          ? 'Everything is stocked'
                          : '${s.out.length} out · ${s.low.length} running low',
                      value: s.needRestock == 0 ? null : '${s.needRestock}',
                      onTap: () => context.push('/inventory/alerts'),
                    ),
                    MenuTile(
                      icon: Icons.history_rounded,
                      title: 'Stock history',
                      subtitle: 'Deliveries, sales, counts and write-offs',
                      onTap: () => context.push('/inventory/history'),
                    ),
                  ]),
                  if (recent.isNotEmpty) ...[
                    SectionTitle(
                      'Recent changes',
                      actionLabel: 'See all',
                      onAction: () => context.push('/inventory/history'),
                    ),
                    MenuGroup(children: [
                      for (final e in recent)
                        StockEventRow(event: e, showDate: true),
                    ]),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
