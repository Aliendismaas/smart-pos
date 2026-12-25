import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../staff/staff.dart';
import '../../domain/purchase_order.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';
import '../widgets/expiry_widgets.dart';
import '../widgets/inventory_widgets.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';
import '../../../help/tips.dart';
import '../../../desktop/catalogue/desktop_inventory_page.dart';
import '../../../desktop/desktop_frame.dart';

/// Stock value, what needs restocking, and the stock tasks.
/// Route: /inventory.
class InventoryPage extends StatelessWidget
    implements DesktopLayout {
  const InventoryPage({super.key});

  Future<void> _writeOff(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final move = await startWriteOff(context);
    if (move == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('{quantity} × {productName} written off', {'quantity': formatQty(-move.quantity), 'productName': move.productName})),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return const DesktopInventoryPage();
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final moves = context.select((InventoryCubit c) => c.state.moves);
    final s = StockSummary.of(products);
    final recent =
        StockEvent.merge(moves.take(20).toList(), const []).take(5).toList();
    final now = DateTime.now();
    final state = context.watch<InventoryCubit>().state;
    final places = state.book;
    final bring = places.toBring(products).length;
    var coming = 0, late = 0;
    for (final o in state.orders) {
      final status = state.progress(o).status(now: now);
      if (status.isOpen) coming++;
      if (status == OrderStatus.late) late++;
    }
    final book = expiryBook(context);
    final expired = book.expired(now).length;
    final soon = book.soon(now, ExpiryWarning.days).length;

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Inventory')),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  const TipCard(Tip.inventory),
                  HeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Stock value at cost'),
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
                          tr('Sells for {amount}', {'amount': formatTzs(s.valueAtPrice)}),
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
                                  icon: AppIcons.products,
                                  value: formatQty(s.units),
                                  label: tr('units'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: HeroStatTile(
                                  icon: AppIcons.kinds,
                                  value: '${s.tracked}',
                                  label: tr('products'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: HeroStatTile(
                                  icon: AppIcons.warning,
                                  value: '${s.needRestock}',
                                  label: tr('to restock'),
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
                          Icon(AppIcons.info,
                              color: colors.warning, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              s.withoutCost == 1
                                  ? tr('1 product in stock has no cost price, '
                                      'so its value is left out.')
                                  : tr('{withoutCost} products in stock have '
                                      'no cost price, so their value is left '
                                      'out.', {'withoutCost': s.withoutCost}),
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
                  // One line each; the right side only says what needs doing.
                  const SizedBox(height: AppSpacing.lg),
                  MenuGroup(children: [
                    MenuTile(
                      icon: AppIcons.receive,
                      title: tr('Receive stock'),
                      onTap: () => context.push('/inventory/receive'),
                    ),
                    MenuTile(
                      icon: AppIcons.count,
                      title: tr('Stock count'),
                      onTap: () => context.push('/inventory/count'),
                    ),
                    MenuTile(
                      icon: AppIcons.warning,
                      title: tr('Damaged or lost'),
                      iconColor: colors.danger,
                      iconBackground: colors.dangerSoft,
                      onTap: () => _writeOff(context),
                    ),
                  ]),
                  const SizedBox(height: AppSpacing.lg),
                  MenuGroup(children: [
                    MenuTile(
                      icon: AppIcons.bell,
                      title: tr('Stock alerts'),
                      value: s.needRestock == 0 ? null : '${s.needRestock}',
                      valueColor: colors.warning,
                      iconColor: colors.warning,
                      iconBackground: colors.warningSoft,
                      onTap: () => context.push('/inventory/alerts'),
                    ),
                    MenuTile(
                      key: const ValueKey('expiry-dates'),
                      icon: AppIcons.expiry,
                      title: tr('Expiry dates'),
                      value: expired > 0
                          ? tr('{n} expired', {'n': expired})
                          : soon > 0
                              ? tr('{n} soon', {'n': soon})
                              : null,
                      valueColor: expired > 0 ? colors.danger : colors.warning,
                      iconColor: colors.coral,
                      iconBackground: colors.coralSoft,
                      onTap: () => context.push('/inventory/expiry'),
                    ),
                    MenuTile(
                      icon: AppIcons.history,
                      title: tr('Stock history'),
                      onTap: () => context.push('/inventory/history'),
                    ),
                  ]),
                  const SizedBox(height: AppSpacing.lg),
                  MenuGroup(children: [
                    MenuTile(
                      key: const ValueKey('orders'),
                      icon: AppIcons.order,
                      title: tr('Orders to suppliers'),
                      value: late > 0
                          ? trn(late, '{n} is late', '{n} are late')
                          : coming > 0
                              ? tr('{n} coming', {'n': coming})
                              : null,
                      valueColor: late > 0 ? colors.danger : null,
                      onTap: () => context.push('/inventory/orders'),
                    ),
                    MenuTile(
                      key: const ValueKey('places'),
                      icon: AppIcons.places,
                      title: tr('Stock places'),
                      value: bring == 0
                          ? null
                          : tr('{n} to bring', {'n': bring}),
                      valueColor: colors.warning,
                      onTap: () => context.push('/inventory/places'),
                    ),
                    if (StaffSession.instance.can(Permission.manageProducts))
                      MenuTile(
                        key: const ValueKey('import'),
                        icon: AppIcons.importFile,
                        title: tr('Import products'),
                        onTap: () => context.push('/inventory/import'),
                      ),
                  ]),
                  if (recent.isNotEmpty) ...[
                    SectionTitle(
                      tr('Recent changes'),
                      actionLabel: tr('See all'),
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
