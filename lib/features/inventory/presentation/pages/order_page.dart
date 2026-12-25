import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/utils/whatsapp.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/detail_parts.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../domain/purchase_order.dart';
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';
import '../widgets/inventory_widgets.dart';
import '../widgets/stock_ui.dart';

part 'order_page_desktop.dart';

/// One order: send it, receive it, or finish it.
/// Route: /inventory/orders/:id.
class OrderPage extends StatelessWidget implements DesktopLayout {
  final String orderId;

  /// Fixed clock for tests.
  final DateTime? now;

  const OrderPage({super.key, required this.orderId, this.now});

  String _message(BuildContext context, PurchaseOrder order) {
    final state = context.read<ShopBloc>().state;
    final shop = state is ShopLoaded ? state.shop : const Shop();
    return order.message(
        shopName: shop.name.isEmpty ? tr('Our shop') : shop.name,
        shopPhone: shop.phoneNumber);
  }

  Supplier? _supplier(BuildContext context, PurchaseOrder order) => context
      .read<InventoryCubit>()
      .state
      .suppliers
      .where((s) => s.id == order.supplierId)
      .firstOrNull;

  Future<void> _whatsApp(BuildContext context, PurchaseOrder order) async {
    final phone = WhatsApp.number(_supplier(context, order)?.phone ?? '');
    final sent =
        await WhatsApp.send(phone: phone, text: _message(context, order));
    if (!sent && context.mounted) {
      showStockMessage(context, tr('Could not open WhatsApp'), error: true);
    }
  }

  Future<void> _more(
      BuildContext context, PurchaseOrder order, OrderProgress progress) async {
    final open = progress.status(now: now).isOpen;
    final action = await showAppSheet<String>(
      context: context,
      title: order.number,
      builder: (sheet) {
        final colors = PosColors.of(sheet);
        Widget tile(String value, IconData icon, String title,
                {String? subtitle, bool danger = false}) =>
            MenuTile(
              icon: icon,
              title: title,
              subtitle: subtitle,
              iconColor: danger ? colors.danger : null,
              iconBackground: danger ? colors.dangerSoft : null,
              showChevron: false,
              onTap: () => Navigator.of(sheet).pop(value),
            );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: MenuGroup(children: [
            tile('share', Icons.ios_share_rounded, tr('Share')),
            if (open && !progress.anyReceived)
              tile('edit', Icons.edit_outlined, tr('Edit')),
            if (open && progress.anyReceived)
              tile('close', Icons.task_alt_rounded, tr('Finish this order'),
                  subtitle: tr("The rest isn't coming")),
            if (open && !progress.anyReceived)
              tile('cancel', Icons.cancel_outlined, tr('Cancel order'),
                  danger: true),
            if (order.state != 'open' && !progress.allReceived)
              tile('reopen', Icons.replay_rounded, tr('Open again')),
            tile('delete', Icons.delete_outline_rounded, tr('Delete'),
                danger: true),
          ]),
        );
      },
    );
    if (action == null || !context.mounted) return;
    await _do(context, order, progress, action);
  }

  /// Does what was picked in the More sheet (or a computer's button).
  Future<void> _do(BuildContext context, PurchaseOrder order,
      OrderProgress progress, String action) async {
    final cubit = context.read<InventoryCubit>();
    switch (action) {
      case 'share':
        await Share.share(_message(context, order), subject: order.number);
      case 'edit':
        context.push('/inventory/orders/${order.id}/edit');
      case 'close':
        await cubit.closeOrder(order);
      case 'reopen':
        await cubit.reopenOrder(order);
      case 'cancel':
        final yes = await showConfirmSheet(
          context: context,
          title: tr('Cancel {number}?', {'number': order.number}),
          message: tr('Tell the supplier too: they are not told by the app.'),
          keepLabel: tr('Keep it'),
          actionLabel: tr('Cancel order'),
        );
        if (yes) await cubit.cancelOrder(order);
      case 'delete':
        final yes = await showConfirmSheet(
          context: context,
          title: tr('Delete {name}?', {'name': order.number}),
          message: progress.anyReceived
              ? tr('It goes to the recycle bin. Stock that already arrived '
                  'stays.')
              : tr('It goes to the recycle bin.'),
          keepLabel: tr('Keep it'),
          actionLabel: tr('Delete'),
        );
        if (!yes || !context.mounted) return;
        // First, so the page isn't rebuilt without its order.
        context.canPop() ? context.pop() : context.go('/inventory/orders');
        await cubit.deleteOrder(order);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final state = context.watch<InventoryCubit>().state;
    final order = state.orders.where((o) => o.id == orderId).firstOrNull;
    if (order == null) {
      return Scaffold(
        backgroundColor: colors.panel,
        body: SafeArea(
          child: Column(children: [
            InventoryHeader(title: tr('Order')),
            Expanded(
              child: Center(
                child: EmptyState(
                  icon: Icons.local_shipping_outlined,
                  title: tr('Order not found'),
                  message: tr('It may have been deleted on another phone.'),
                ),
              ),
            ),
          ]),
        ),
      );
    }

    final progress = state.progress(order);
    final status = progress.status(now: now);
    final supplier =
        state.suppliers.where((s) => s.id == order.supplierId).firstOrNull;
    if (DesktopScope.of(context)) {
      return _DesktopOrder(
          page: this,
          order: order,
          progress: progress,
          status: status,
          supplier: supplier);
    }
    final day = DateFormat('d MMM yyyy');
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: !status.isOpen
          ? null
          : Container(
              decoration: BoxDecoration(
                color: colors.panel,
                border: Border(top: BorderSide(color: colors.divider)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppButton(
                        key: const ValueKey('send-order'),
                        label: tr('Send on WhatsApp'),
                        icon: Icons.chat_rounded,
                        style: AppButtonStyle.tonal,
                        height: 50,
                        onPressed: () => _whatsApp(context, order),
                      ),
                      const SizedBox(height: 10),
                      AppButton(
                        key: const ValueKey('receive-order'),
                        label: progress.anyReceived
                            ? tr('Receive the rest')
                            : tr('It has arrived'),
                        icon: Icons.move_to_inbox_outlined,
                        height: 56,
                        onPressed: () =>
                            context.push('/inventory/receive', extra: order),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: order.number, actions: [
              HeaderAction(
                key: const ValueKey('order-more'),
                icon: Icons.more_horiz_rounded,
                tooltip: tr('More'),
                onPressed: () => _more(context, order, progress),
              ),
            ]),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OrderStatusTag(status),
                        const SizedBox(height: 10),
                        _Fact(tr('Ordered'), day.format(order.date)),
                        if (order.expected != null)
                          _Fact(tr('Deliver by'), day.format(order.expected!)),
                        if (order.total > 0)
                          _Fact(tr('Expected cost'), formatTzs(order.total)),
                        if (progress.receivedCost > 0)
                          _Fact(tr('Cost of what arrived'),
                              formatTzs(progress.receivedCost)),
                        if (order.byName.isNotEmpty)
                          _Fact(tr('Made by'), order.byName),
                        if (order.note.isNotEmpty)
                          _Fact(tr('Note'), order.note),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  MenuGroup(children: [
                    MenuTile(
                      icon: Icons.local_shipping_outlined,
                      title: order.supplierName.isEmpty
                          ? tr('No supplier')
                          : supplier?.name ?? order.supplierName,
                      subtitle: supplier == null
                          ? null
                          : supplier.phone.isEmpty
                              ? tr('Add a number to send orders faster')
                              : supplier.phone,
                      showChevron: supplier != null,
                      onTap: supplier == null
                          ? null
                          : () => editSupplier(context, supplier: supplier),
                    ),
                  ]),
                  SectionTitle(tr('Items')),
                  MenuGroup(children: [
                    for (final l in order.lines)
                      _LineRow(
                        line: l,
                        received: progress.receivedOf(l),
                        remaining: progress.remaining(l),
                      ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;

  const _Fact(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Text(label,
                style: TextStyle(fontSize: 14, color: colors.textSecondary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  final OrderLine line;
  final double received;
  final double remaining;

  const _LineRow({
    required this.line,
    required this.received,
    required this.remaining,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final l = line;
    final done = remaining <= 0;
    final (icon, color, background) = done
        ? (Icons.check_rounded, colors.success, colors.successSoft)
        : received > 0
            ? (
                Icons.hourglass_bottom_rounded,
                colors.warning,
                colors.warningSoft
              )
            : (Icons.inventory_2_outlined, colors.accent, colors.accentSoft);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          IconChip(icon: icon, color: color, background: background),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  received > 0
                      ? tr('{received} of {ordered} arrived', {
                          'received': formatQty(received),
                          'ordered': qtyWithUnit(l.quantity, l.unit),
                        })
                      : qtyWithUnit(l.quantity, l.unit),
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          if (l.total > 0) ...[
            const SizedBox(width: 10),
            Text(
              formatTzs(l.total),
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
