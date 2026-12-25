import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/purchase_order.dart';
import '../inventory_cubit.dart';
import '../widgets/inventory_widgets.dart';
import '../widgets/stock_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';

part 'orders_desktop.dart';

/// Orders to suppliers: what is still coming, and the finished ones.
/// Route: /inventory/orders.
class OrdersPage extends StatefulWidget implements DesktopLayout {
  /// Fixed clock for tests.
  final DateTime? now;

  const OrdersPage({super.key, this.now});

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  bool _open = true;
  String _query = '';

  void _set(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopOrders(this);
    final state = context.watch<InventoryCubit>().state;
    final q = _query.trim().toLowerCase();
    final all = [
      for (final o in state.orders)
        (order: o, progress: state.progress(o)),
    ];
    bool isOpen(OrderProgress p) => p.status(now: widget.now).isOpen;
    final shown = all
        .where((e) => isOpen(e.progress) == _open)
        .where((e) =>
            q.isEmpty ||
            e.order.number.toLowerCase().contains(q) ||
            e.order.supplierName.toLowerCase().contains(q) ||
            e.order.lines.any((l) => l.productName.toLowerCase().contains(q)))
        .toList();

    return Scaffold(
      backgroundColor: PosColors.of(context).panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Orders'), actions: [
              HeaderAction(
                key: const ValueKey('new-order'),
                icon: Icons.add_rounded,
                tooltip: tr('New order'),
                filled: true,
                onPressed: () => context.push('/inventory/orders/new'),
              ),
            ]),
            if (all.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                child: Column(
                  children: [
                    PillToggle<bool>(
                      options: [
                        PillOption(true, tr('Coming')),
                        PillOption(false, tr('Finished')),
                      ],
                      value: _open,
                      onChanged: (v) => setState(() => _open = v),
                    ),
                    if (all.length > 5) ...[
                      const SizedBox(height: AppSpacing.md),
                      AppSearchField(
                        hint: tr('Search number, supplier or product'),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        child: EmptyState(
                          icon: Icons.local_shipping_outlined,
                          title: all.isEmpty
                              ? tr('No orders yet')
                              : q.isNotEmpty
                                  ? tr('Nothing matches')
                                  : _open
                                      ? tr('Nothing on its way')
                                      : tr('No finished orders'),
                          message: all.isEmpty
                              ? tr('Write down what you need, send it to the '
                                  'supplier on WhatsApp, and tick it off when '
                                  'it arrives.')
                              : null,
                          action: all.isEmpty || (_open && q.isEmpty)
                              ? AppButton(
                                  label: tr('New order'),
                                  icon: Icons.add_rounded,
                                  expand: false,
                                  onPressed: () =>
                                      context.push('/inventory/orders/new'),
                                )
                              : null,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                      itemCount: shown.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, i) =>
                          _OrderCard(shown[i].progress, now: widget.now),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final OrderProgress progress;
  final DateTime? now;

  const _OrderCard(this.progress, {this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final o = progress.order;
    final status = progress.status(now: now);
    final day = DateFormat('d MMM');
    final done = o.lines.where((l) => progress.remaining(l) <= 0).length;
    final grey = TextStyle(fontSize: 13.5, color: colors.textSecondary);
    return SectionCard(
      key: ValueKey('order-${o.id}'),
      onTap: () => context.push('/inventory/orders/${o.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                o.supplierName.isEmpty ? tr('No supplier') : o.supplierName,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              OrderStatusTag(status),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            o.lines.map((l) => l.productName).join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: grey,
          ),
          const SizedBox(height: 4),
          Text(
            [
              o.number,
              if (o.total > 0) formatTzs(o.total),
              if (status == OrderStatus.partly)
                tr('{done} of {all} arrived',
                    {'done': done, 'all': o.lines.length})
              else if (status.isOpen && o.expected != null)
                tr('due {date}', {'date': day.format(o.expected!)})
              else
                day.format(o.date),
            ].join(' · '),
            style: grey,
          ),
        ],
      ),
    );
  }
}
