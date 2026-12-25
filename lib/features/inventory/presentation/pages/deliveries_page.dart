import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';
import '../../domain/purchase_order.dart';
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';

/// One delivery: the products received together, at the same moment.
class Delivery {
  final DateTime time;
  final String supplierName;
  final String note;
  final String? orderId;
  final List<StockMove> moves;

  const Delivery(
      this.time, this.supplierName, this.note, this.orderId, this.moves);

  double get units => roundQty(moves.fold(0.0, (s, m) => s + m.quantity));

  double get amount =>
      moves.fold(0.0, (s, m) => s + m.quantity * m.unitCost);

  /// The received moves, newest first, put back together as deliveries.
  static List<Delivery> of(List<StockMove> moves) {
    final groups = <String, List<StockMove>>{};
    for (final m in moves) {
      if (m.kind != StockMoveKind.received) continue;
      final key = '${m.time.microsecondsSinceEpoch}|${m.supplierId}|'
          '${m.supplierName}|${m.orderId}|${m.note}';
      (groups[key] ??= []).add(m);
    }
    final list = [
      for (final g in groups.values)
        Delivery(g.first.time, g.first.supplierName ?? '', g.first.note,
            g.first.orderId, g),
    ]..sort((a, b) => b.time.compareTo(a.time));
    return list;
  }
}

/// Receiving stock on a computer: what arrived, the orders still on their
/// way (each can be received from here), and a button for a new delivery.
/// Route: /inventory/received. On a phone the stock history does this.
class DeliveriesPage extends StatefulWidget implements DesktopLayout {
  /// Fixed clock for tests.
  final DateTime? now;

  const DeliveriesPage({super.key, this.now});

  @override
  State<DeliveriesPage> createState() => _DeliveriesPageState();
}

class _DeliveriesPageState extends State<DeliveriesPage> {
  bool _month = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final state = context.watch<InventoryCubit>().state;
    final now = widget.now ?? DateTime.now();
    final all = Delivery.of(state.moves);
    bool thisMonth(Delivery d) =>
        d.time.year == now.year && d.time.month == now.month;
    final month = all.where(thisMonth).toList();
    final orders = {for (final o in state.orders) o.id: o};
    final waiting = [
      for (final o in state.orders)
        if (state.progress(o).status(now: widget.now).isOpen) state.progress(o),
    ]..sort((a, b) => (a.order.expected ?? a.order.date)
        .compareTo(b.order.expected ?? b.order.date));
    final late = waiting
        .where((e) => e.status(now: widget.now) == OrderStatus.late)
        .length;
    final q = _query.trim().toLowerCase();
    final shown = (_month ? month : all)
        .where((d) =>
            q.isEmpty ||
            d.supplierName.toLowerCase().contains(q) ||
            d.note.toLowerCase().contains(q) ||
            (orders[d.orderId]?.number.toLowerCase().contains(q) ?? false) ||
            d.moves.any((m) => m.productName.toLowerCase().contains(q)))
        .toList();

    final header = DesktopPageHeader(
      icon: AppIcons.receive,
      title: tr('Receive stock'),
      actions: [
        BarAction(
          key: const ValueKey('deliveries-orders'),
          icon: AppIcons.order,
          label: tr('Purchase orders'),
          onTap: () => context.push('/inventory/orders'),
        ),
      ],
      primary: BarAction(
        key: const ValueKey('deliveries-receive'),
        icon: AppIcons.add,
        label: tr('Receive stock'),
        onTap: () => context.push('/inventory/receive'),
      ),
    );
    final totals = TotalGrid(children: [
      TotalCard(
        key: const ValueKey('deliveries-month'),
        icon: AppIcons.receive,
        title: tr('Received this month'),
        value: formatTzs(month.fold(0.0, (s, d) => s + d.amount)),
        note: trn(month.length, '{n} delivery', '{n} deliveries'),
        color: colors.accent,
        tinted: true,
      ),
      TotalCard(
        key: const ValueKey('deliveries-waiting'),
        icon: AppIcons.order,
        title: tr('Waiting to arrive'),
        value: '${waiting.length}',
        note: tr('Worth {amount}', {
          'amount':
              formatTzs(waiting.fold(0.0, (s, e) => s + e.order.total))
        }),
        color: colors.warning,
        onTap: () => context.push('/inventory/orders'),
      ),
      TotalCard(
        key: const ValueKey('deliveries-late'),
        icon: AppIcons.clock,
        title: tr('Late'),
        value: '$late',
        color: colors.danger,
        onTap: () => context.push('/inventory/orders'),
      ),
    ]);

    final table = TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 760;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: Row(
                children: [
                  CountChip(
                    key: const ValueKey('deliveries-all'),
                    label: tr('All'),
                    count: all.length,
                    selected: !_month,
                    onTap: () => setState(() => _month = false),
                  ),
                  const SizedBox(width: 8),
                  CountChip(
                    key: const ValueKey('deliveries-this-month'),
                    label: tr('This month'),
                    count: month.length,
                    selected: _month,
                    onTap: () => setState(() => _month = true),
                  ),
                  const Spacer(),
                  Flexible(
                    child: SizedBox(
                      width: wide ? 300 : 220,
                      child: AppSearchField(
                        key: const ValueKey('deliveries-search'),
                        hint: tr('Supplier, product or note'),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              columns: [
                (tr('Date'), _dateWidth, false),
                (tr('Supplier'), null, false),
                if (wide) (tr('Order'), _orderWidth, false),
                (tr('Units'), _unitsWidth, true),
                (tr('Amount'), _amountWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: shown.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: EmptyState(
                          icon: AppIcons.receive,
                          title: all.isEmpty
                              ? tr('No deliveries yet')
                              : q.isNotEmpty
                                  ? tr('Nothing matches')
                                  : tr('Nothing received this month'),
                          message: all.isEmpty
                              ? tr('When stock arrives, receive it here. It is '
                                  'added to your stock and its cost is kept.')
                              : null,
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('deliveries-list'),
                      padding: EdgeInsets.zero,
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _DeliveryRow(
                        key: ValueKey('delivery-$i'),
                        delivery: shown[i],
                        order: orders[shown[i].orderId],
                        wide: wide,
                      ),
                    ),
            ),
          ],
        );
      }),
    );

    final side = waiting.isEmpty
        ? null
        : _Waiting(waiting: waiting, now: widget.now);
    return Scaffold(
      backgroundColor: colors.panel,
      body: LayoutBuilder(builder: (context, box) {
        const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
        final beside = box.maxWidth >= 1100 && side != null;
        if (box.maxHeight >= 560 && (beside || side == null)) {
          return Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 20),
                totals,
                const SizedBox(height: 20),
                Expanded(
                  child: beside
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: table),
                            const SizedBox(width: 20),
                            SizedBox(
                              width: 340,
                              child: Align(
                                  alignment: Alignment.topCenter,
                                  child: side),
                            ),
                          ],
                        )
                      : table,
                ),
              ],
            ),
          );
        }
        return SingleChildScrollView(
          key: const ValueKey('deliveries-page'),
          primary: false,
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 20),
              totals,
              if (side != null) ...[
                const SizedBox(height: 20),
                side,
              ],
              const SizedBox(height: 20),
              SizedBox(height: 460, child: table),
            ],
          ),
        );
      }),
    );
  }
}

const _dateWidth = 130.0;
const _orderWidth = 110.0;
const _unitsWidth = 80.0;
const _amountWidth = 130.0;

class _DeliveryRow extends StatelessWidget {
  final Delivery delivery;
  final PurchaseOrder? order;
  final bool wide;

  const _DeliveryRow(
      {super.key,
      required this.delivery,
      required this.order,
      required this.wide});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final d = delivery;
    final o = order;
    final names = d.moves.map((m) => m.productName).toSet().toList();
    final detail = [
      names.join(', '),
      if (d.note.trim().isNotEmpty) d.note.trim(),
    ].join(' · ');
    final cell = TextStyle(fontSize: 14, color: colors.textSecondary);
    return InkWell(
      onTap: o == null ? null : () => context.push('/inventory/orders/${o.id}'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              SizedBox(
                width: _dateWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(DateFormat('d MMM yyyy').format(d.time),
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    Text(DateFormat('HH:mm').format(d.time),
                        style: TextStyle(
                            fontSize: 12.5, color: colors.textMuted)),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        d.supplierName.isEmpty
                            ? tr('No supplier')
                            : d.supplierName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    Text(detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary)),
                  ],
                ),
              ),
              if (wide)
                SizedBox(
                  width: _orderWidth,
                  child: Text(o?.number ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: o == null
                          ? cell
                          : cell.copyWith(
                              color: colors.accent,
                              fontWeight: FontWeight.w600)),
                ),
              SizedBox(
                width: _unitsWidth,
                child: Text(formatQty(d.units),
                    textAlign: TextAlign.end, style: cell),
              ),
              SizedBox(
                width: _amountWidth,
                child: Text(d.amount > 0 ? formatTzs(d.amount) : '—',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Orders still on their way; each can be received from here.
class _Waiting extends StatelessWidget {
  final List<OrderProgress> waiting;
  final DateTime? now;

  const _Waiting({required this.waiting, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final day = DateFormat('d MMM');
    return TableCard(
      key: const ValueKey('deliveries-waiting-list'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Text(tr('Waiting to arrive'),
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          Divider(height: 1, color: colors.divider),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final e in waiting)
                  Container(
                    key: ValueKey('waiting-${e.order.id}'),
                    decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(color: colors.divider)),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 12, 14, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  e.order.supplierName.isEmpty
                                      ? e.order.number
                                      : e.order.supplierName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary)),
                              const SizedBox(height: 2),
                              Text(
                                  [
                                    e.order.number,
                                    if (e.order.expected != null)
                                      day.format(e.order.expected!),
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: e.status(now: now) ==
                                              OrderStatus.late
                                          ? colors.danger
                                          : colors.textSecondary)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.tonal(
                          key: ValueKey('receive-order-${e.order.id}'),
                          onPressed: () => context.push('/inventory/receive',
                              extra: e.order),
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.accentSoft,
                            foregroundColor: colors.accent,
                            minimumSize: const Size(0, 36),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text(tr('Receive'),
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
