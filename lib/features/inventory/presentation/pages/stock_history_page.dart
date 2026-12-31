import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';
import '../stock_summary.dart';
import '../widgets/inventory_widgets.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../desktop/catalogue/desktop_inventory_page.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../sales/presentation/sales_of.dart';

enum _Filter { all, received, sold, counted, writtenOff, moved }

/// Every change to stock, newest first. Route: /inventory/history.
class StockHistoryPage extends StatefulWidget
    implements DesktopLayout {
  /// Fixed clock for tests.
  final DateTime? now;

  /// Starts with this in the search box.
  final String search;

  const StockHistoryPage({super.key, this.now, this.search = ''});

  @override
  State<StockHistoryPage> createState() => _StockHistoryPageState();
}

class _StockHistoryPageState extends State<StockHistoryPage> {
  static const _limit = 300;
  late String _query = widget.search;
  late final _search = TextEditingController(text: widget.search);
  _Filter _filter = _Filter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(StockEvent e) {
    final ok = switch (_filter) {
      _Filter.all => true,
      _Filter.received => e.kind?.name == 'received',
      _Filter.sold => e.isSale,
      _Filter.counted => e.kind?.name == 'counted',
      _Filter.writtenOff => e.kind?.isWriteOff ?? false,
      _Filter.moved => e.kind == StockMoveKind.moved,
    };
    if (!ok) return false;
    final q = _query.trim().toLowerCase();
    return q.isEmpty || e.productName.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) {
      return DesktopInventoryPage(
          tab: InventoryTab.history, search: widget.search, now: widget.now);
    }
    final colors = PosColors.of(context);
    final moves = context.select((InventoryCubit c) => c.state.moves);
    final sold = context.watchSales();
    final q = _query.trim().toLowerCase();
    // The newest sales are enough for the newest lines; a search looks
    // through them all.
    final sales = q.isEmpty ? sold.latest(_limit) : sold.withProductNamed(q);
    final shown = StockEvent.merge(moves, sales).where(_matches).toList();
    final visible = shown.take(_limit).toList();
    final now = widget.now ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final days = <(DateTime, List<StockEvent>)>[];
    for (final e in visible) {
      final d = DateTime(e.time.year, e.time.month, e.time.day);
      if (days.isEmpty || days.last.$1 != d) days.add((d, []));
      days.last.$2.add(e);
    }

    String dayLabel(DateTime d) => d == today
        ? tr('Today')
        : d == today.subtract(const Duration(days: 1))
            ? tr('Yesterday')
            : DateFormat(d.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM y')
                .format(d);

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Stock history')),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  AppSearchField(
                    controller: _search,
                    hint: tr('Search product'),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (f, label) in [
                        (_Filter.all, tr('All')),
                        (_Filter.received, tr('Received')),
                        (_Filter.sold, tr('Sold')),
                        (_Filter.counted, tr('Counted')),
                        (_Filter.writtenOff, tr('Written off')),
                        if (moves.any((m) => m.kind == StockMoveKind.moved))
                          (_Filter.moved, tr('Moved')),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: _filter == f,
                          selectedColor: AppTheme.primaryColor,
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: _filter == f
                                ? Colors.white
                                : colors.textPrimary,
                          ),
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (visible.isEmpty)
                    SectionCard(
                      child: EmptyState(
                        icon: Icons.history_rounded,
                        title: tr('No stock changes'),
                        message: tr('Deliveries, sales, counts and write-offs '
                            'will show here.'),
                      ),
                    )
                  else
                    for (final (day, events) in days) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                        child: Text(
                          dayLabel(day),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      MenuGroup(children: [
                        for (final e in events) StockEventRow(event: e),
                      ]),
                      const SizedBox(height: AppSpacing.md),
                    ],
                  if (shown.length > _limit)
                    Text(
                      tr('Showing the latest {limit}. Search to find older ones.', {'limit': _limit}),
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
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
