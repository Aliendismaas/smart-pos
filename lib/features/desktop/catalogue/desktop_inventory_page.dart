import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/qty.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../inventory/domain/purchase_order.dart';
import '../../inventory/domain/stock_move.dart';
import '../../inventory/presentation/inventory_cubit.dart';
import '../../inventory/presentation/stock_summary.dart';
import '../../inventory/presentation/widgets/expiry_widgets.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../product/presentation/widgets/product_thumb.dart';
import '../../staff/staff.dart';
import '../widgets/table_parts.dart';
import '../widgets/total_card.dart';
import 'desktop_products_page.dart' show StockFilter, matchesStock;
import '../../sales/presentation/sales_of.dart';
import '../../sales/domain/entities/sale_transaction.dart';

/// The four views of the inventory page.
enum InventoryTab { stock, deliveries, counts, history }

/// Kinds of stock change the history can be narrowed to.
enum HistoryFilter { all, received, sold, counted, writtenOff, moved }

bool matchesHistory(StockEvent e, HistoryFilter f) => switch (f) {
      HistoryFilter.all => true,
      HistoryFilter.received => e.kind == StockMoveKind.received,
      HistoryFilter.sold => e.isSale,
      HistoryFilter.counted => e.kind == StockMoveKind.counted,
      HistoryFilter.writtenOff => e.kind?.isWriteOff ?? false,
      HistoryFilter.moved => e.kind == StockMoveKind.moved,
    };

/// Inventory on a computer: what is on the shelves, deliveries, stock
/// counts and every change, as tabs. The tasks (count, write-off, orders,
/// places, import) sit under "More"; receiving stock is the main button.
class DesktopInventoryPage extends StatefulWidget {
  final InventoryTab tab;

  /// Starts the history with this in its search box.
  final String search;

  /// Fixed clock for tests.
  final DateTime? now;

  const DesktopInventoryPage({
    super.key,
    this.tab = InventoryTab.stock,
    this.search = '',
    this.now,
  });

  @override
  State<DesktopInventoryPage> createState() => _DesktopInventoryPageState();
}

class _DesktopInventoryPageState extends State<DesktopInventoryPage> {
  late InventoryTab _tab = widget.tab;
  StockFilter _filter = StockFilter.all;
  HistoryFilter _kind = HistoryFilter.all;
  final _stockSearch = TextEditingController();
  late final _historySearch = TextEditingController(text: widget.search);
  final _searchFocus = FocusNode(debugLabel: 'inventory search');

  @override
  void dispose() {
    _stockSearch.dispose();
    _historySearch.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  DateTime get _now => widget.now ?? DateTime.now();

  void _showHistoryOf(Product p) => setState(() {
        _tab = InventoryTab.history;
        _kind = HistoryFilter.all;
        _historySearch.text = p.name;
      });

  Future<void> _writeOff([Product? product]) async {
    final messenger = ScaffoldMessenger.of(context);
    final move = await startWriteOff(context, product: product);
    if (move == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('{quantity} × {productName} written off', {
          'quantity': formatQty(-move.quantity),
          'productName': move.productName
        })),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _more(String action) {
    switch (action) {
      case 'count':
        context.push('/inventory/count');
      case 'writeoff':
        _writeOff();
      case 'expiry':
        context.push('/inventory/expiry');
      case 'orders':
        context.push('/inventory/orders');
      case 'places':
        context.push('/inventory/places');
      case 'import':
        context.push('/inventory/import');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f1): _searchFocus.requestFocus,
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: LayoutBuilder(builder: (context, box) {
          final short = box.maxHeight < 640;
          final header = _Header(
            tab: _tab,
            onTab: (t) => setState(() => _tab = t),
            onMore: _more,
            now: _now,
          );
          final body = _tab == InventoryTab.stock
              ? _StockView(
                  filter: _filter,
                  onFilter: (f) => setState(() => _filter = f),
                  search: _stockSearch,
                  searchFocus: _searchFocus,
                  onSearch: () => setState(() {}),
                  onWriteOff: _writeOff,
                  onHistory: _showHistoryOf,
                  now: _now,
                  shrinkWrap: short,
                )
              : _EventsView(
                  key: ValueKey(_tab),
                  tab: _tab,
                  kind: _kind,
                  onKind: (k) => setState(() => _kind = k),
                  search: _historySearch,
                  searchFocus: _searchFocus,
                  onSearch: () => setState(() {}),
                  now: _now,
                  shrinkWrap: short,
                );
          const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
          if (short) {
            return ListView(
              key: const ValueKey('inventory-page'),
              padding: padding,
              children: [header, const SizedBox(height: 20), body],
            );
          }
          return Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 20),
                Expanded(child: body),
              ],
            ),
          );
        }),
      ),
    );
  }
}

// ── Header ─────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final InventoryTab tab;
  final ValueChanged<InventoryTab> onTab;
  final ValueChanged<String> onMore;
  final DateTime now;

  const _Header({
    required this.tab,
    required this.onTab,
    required this.onMore,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final state = context.watch<InventoryCubit>().state;
    final products = context.select((ProductBloc b) => b.state.products);
    final book = expiryBook(context);
    final expired = book.expired(now).length;
    final soon = book.soon(now, ExpiryWarning.days).length;
    var coming = 0, late = 0;
    for (final o in state.orders) {
      final status = state.progress(o).status(now: now);
      if (status.isOpen) coming++;
      if (status == OrderStatus.late) late++;
    }
    final bring = state.book.toBring(products).length;

    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(AppIcons.stock, size: 21, color: colors.accent),
        ),
        const SizedBox(width: 14),
        Text(tr('Inventory'),
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: colors.textPrimary)),
      ],
    );
    final tabs = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (t, label) in [
            (InventoryTab.stock, tr('Stock')),
            (InventoryTab.deliveries, tr('Deliveries')),
            (InventoryTab.counts, tr('Stock counts')),
            (InventoryTab.history, tr('Stock history')),
          ])
            _TabButton(
              key: ValueKey('tab-${t.name}'),
              label: label,
              selected: tab == t,
              onTap: () => onTab(t),
            ),
        ],
      ),
    );
    final more = PopupMenuButton<String>(
      key: const ValueKey('inventory-more'),
      tooltip: tr('More'),
      color: colors.card,
      position: PopupMenuPosition.under,
      onSelected: onMore,
      itemBuilder: (_) => [
        tableMenuItem('count', AppIcons.count, tr('Stock count'), colors),
        tableMenuItem('writeoff', AppIcons.warning, tr('Damaged or lost'),
            colors,
            danger: true),
        const PopupMenuDivider(),
        tableMenuItem('expiry', AppIcons.expiry, tr('Expiry dates'), colors,
            note: expired > 0
                ? tr('{n} expired', {'n': expired})
                : soon > 0
                    ? tr('{n} soon', {'n': soon})
                    : null),
        tableMenuItem('orders', AppIcons.order, tr('Orders to suppliers'),
            colors,
            note: late > 0
                ? trn(late, '{n} is late', '{n} are late')
                : coming > 0
                    ? tr('{n} coming', {'n': coming})
                    : null),
        tableMenuItem('places', AppIcons.places, tr('Stock places'), colors,
            note: bring == 0 ? null : tr('{n} to bring', {'n': bring})),
        if (StaffSession.instance.can(Permission.manageProducts))
          tableMenuItem(
              'import', AppIcons.importFile, tr('Import products'), colors),
      ],
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('More'),
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
            if (expired > 0 || late > 0) ...[
              const SizedBox(width: 6),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    color: colors.danger, shape: BoxShape.circle),
              ),
            ],
            const SizedBox(width: 6),
            Icon(AppIcons.down, size: 18, color: colors.textSecondary),
          ],
        ),
      ),
    );
    final receive = FilledButton.icon(
      key: const ValueKey('inventory-receive'),
      onPressed: () => context.push('/inventory/receive'),
      style: FilledButton.styleFrom(
        backgroundColor: colors.accent,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(AppIcons.receive, size: 19, color: Colors.white),
      label: Text(tr('Receive stock'),
          style: const TextStyle(
              fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
    );

    return LayoutBuilder(builder: (context, box) {
      final scrollTabs = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: tabs,
      );
      // Tabs under the title when the line is short.
      if (box.maxWidth < 1180) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: title)),
              more,
              const SizedBox(width: 10),
              receive,
            ]),
            const SizedBox(height: 16),
            Align(alignment: Alignment.centerLeft, child: scrollTabs),
          ],
        );
      }
      return Row(children: [
        title,
        const SizedBox(width: 20),
        Flexible(child: scrollTabs),
        const Spacer(),
        more,
        const SizedBox(width: 10),
        receive,
      ]);
    });
  }
}

class _TabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabButton(
      {super.key,
      required this.label,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Text(label,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: selected ? colors.accent : colors.textSecondary)),
          ),
        ),
      ),
    );
  }
}

/// The white box a table sits in.
class _Panel extends StatelessWidget {
  final Widget child;

  const _Panel({required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

// ── Stock ──────────────────────────────────────────────────────────────────

/// Column widths, wide and narrow.
double _inStockWidth(bool wide) => wide ? 230 : 170;
double _statusWidth(bool wide) => wide ? 140 : 118;
const _soldWidth = 130.0;
double _valueWidth(bool wide) => wide ? 150 : 120;
const _moreWidth = 48.0;

class _StockView extends StatelessWidget {
  final StockFilter filter;
  final ValueChanged<StockFilter> onFilter;
  final TextEditingController search;
  final FocusNode searchFocus;
  final VoidCallback onSearch;
  final ValueChanged<Product> onWriteOff;
  final ValueChanged<Product> onHistory;
  final DateTime now;
  final bool shrinkWrap;

  const _StockView({
    required this.filter,
    required this.onFilter,
    required this.search,
    required this.searchFocus,
    required this.onSearch,
    required this.onWriteOff,
    required this.onHistory,
    required this.now,
    required this.shrinkWrap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final sales = context.watchSales().since(DateTime(now.year, now.month, now.day - 31));
    final s = StockSummary.of(products);
    final sold = unitsSold(sales, now: now);
    final book = expiryBook(context);
    final expired = book.expired(now).length;
    final soon = book.soon(now, ExpiryWarning.days).length;

    final tracked = products.where((p) => p.trackStock).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final q = search.text.trim().toLowerCase();
    final shown = tracked
        .where((p) => matchesStock(p, filter))
        .where((p) =>
            q.isEmpty ||
            p.name.toLowerCase().contains(q) ||
            p.barcode.toLowerCase().contains(q))
        .toList();
    final counts = {
      for (final f in [
        StockFilter.all,
        StockFilter.restock,
        StockFilter.low,
        StockFilter.out
      ])
        f: tracked.where((p) => matchesStock(p, f)).length,
    };
    final shownValue = shown
        .where((p) => p.stock > 0 && p.costPrice > 0)
        .fold(0.0, (sum, p) => sum + p.stock * p.costPrice);
    final shownPrice = shown
        .where((p) => p.stock > 0)
        .fold(0.0, (sum, p) => sum + p.stock * p.price);

    final totals = TotalGrid(children: [
      TotalCard(
        key: const ValueKey('inv-value'),
        icon: AppIcons.wallet,
        title: tr('Value'),
        value: formatTzs(s.valueAtCost),
        note: tr('At cost price'),
        color: colors.accent,
        tinted: true,
      ),
      TotalCard(
        key: const ValueKey('inv-units'),
        icon: AppIcons.products,
        title: tr('Units'),
        value: formatQty(s.units),
        note: trn(s.tracked, '{n} product counted', '{n} products counted'),
        color: colors.accent,
      ),
      TotalCard(
        key: const ValueKey('inv-restock'),
        icon: AppIcons.warning,
        title: tr('Restock'),
        value: '${s.needRestock}',
        note: s.out.isEmpty
            ? null
            : tr('{n} out of stock', {'n': s.out.length}),
        color: s.out.isNotEmpty ? colors.danger : colors.warning,
        tinted: s.needRestock > 0,
        onTap: () => onFilter(StockFilter.restock),
      ),
      TotalCard(
        key: const ValueKey('inv-expiry'),
        icon: AppIcons.expiry,
        title: tr('Expiry'),
        value: expired > 0 ? '$expired' : '$soon',
        note: expired > 0
            ? tr('{n} expired', {'n': expired})
            : soon > 0
                ? tr('{n} soon', {'n': soon})
                : tr('Nothing due soon'),
        color: expired > 0
            ? colors.danger
            : soon > 0
                ? colors.warning
                : colors.success,
        tinted: expired > 0 || soon > 0,
        onTap: () => context.push('/inventory/expiry'),
      ),
    ]);

    final table = _Panel(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        final rows = shown.isEmpty
            ? _Empty(
                title: tracked.isEmpty
                    ? tr('No stock counted yet')
                    : tr('Nothing matches'),
                message: tracked.isEmpty
                    ? tr('Turn on "Track stock" on a product to see it here.')
                    : tr('No products in this filter.'),
              )
            : ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: shrinkWrap,
                physics:
                    shrinkWrap ? const NeverScrollableScrollPhysics() : null,
                itemCount: shown.length,
                itemBuilder: (context, i) => _StockRow(
                  key: ValueKey('inv-row-${shown[i].id}'),
                  product: shown[i],
                  sold: sold[shown[i].id] ?? 0,
                  wide: wide,
                  onWriteOff: () => onWriteOff(shown[i]),
                  onHistory: () => onHistory(shown[i]),
                ),
              );
        return Column(
          mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        for (final (f, label) in [
                          (StockFilter.all, tr('All')),
                          (StockFilter.restock, tr('Needs restock')),
                          (StockFilter.low, tr('Low stock')),
                          (StockFilter.out, tr('Out of stock')),
                        ]) ...[
                          CountChip(
                            key: ValueKey('inv-filter-${f.name}'),
                            label: label,
                            count: counts[f] ?? 0,
                            selected: filter == f,
                            onTap: () => onFilter(f),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ]),
                    ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: box.maxWidth >= 1100 ? 320 : 240,
                    child: TableSearchBox(
                      key: const ValueKey('inv-search'),
                      controller: search,
                      focusNode: searchFocus,
                      onChanged: onSearch,
                    ),
                  ),
                ],
              ),
            ),
            TableHead(columns: [
              (tr('Product'), null, false),
              (tr('In stock'), _inStockWidth(wide), false),
              (tr('Status'), _statusWidth(wide), false),
              if (wide) (tr('Sold · 30 days'), _soldWidth, true),
              (tr('Value at cost'), _valueWidth(wide), true),
              ('', _moreWidth, false),
            ]),
            Divider(height: 1, color: colors.divider),
            if (shrinkWrap) rows else Expanded(child: rows),
            Container(
              key: const ValueKey('inv-total'),
              color: colors.accentSoft,
              padding: const EdgeInsets.fromLTRB(20, 14, 20 + _moreWidth, 14),
              child: Row(
                children: [
                  Text(tr('Total'),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                        tr('Sells for {amount}',
                            {'amount': formatTzs(shownPrice)}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14, color: colors.textSecondary)),
                  ),
                  Text(formatTzs(shownValue),
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary)),
                ],
              ),
            ),
          ],
        );
      }),
    );

    final noCost = s.withoutCost == 0
        ? null
        : Container(
            key: const ValueKey('inv-no-cost'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: colors.warningSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(AppIcons.info, size: 19, color: colors.warning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.withoutCost == 1
                        ? tr('1 product in stock has no cost price, '
                            'so its value is left out.')
                        : tr('{withoutCost} products in stock have '
                            'no cost price, so their value is left '
                            'out.', {'withoutCost': s.withoutCost}),
                    style: TextStyle(fontSize: 14, color: colors.textPrimary),
                  ),
                ),
              ],
            ),
          );

    return Column(
      mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        totals,
        if (noCost != null) ...[const SizedBox(height: 14), noCost],
        const SizedBox(height: 20),
        if (shrinkWrap) table else Expanded(child: table),
      ],
    );
  }
}

class _StockRow extends StatelessWidget {
  final Product product;
  final double sold;
  final bool wide;
  final VoidCallback onWriteOff;
  final VoidCallback onHistory;

  const _StockRow({
    super.key,
    required this.product,
    required this.sold,
    required this.wide,
    required this.onWriteOff,
    required this.onHistory,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    final (status, color) = p.isOutOfStock
        ? (tr('Out of stock'), colors.danger)
        : p.isLowStock
            ? (tr('Low stock'), colors.warning)
            : (tr('In stock'), colors.success);
    final value = p.stock > 0 && p.costPrice > 0
        ? formatTzs(p.stock * p.costPrice)
        : '—';
    // The bar is full at three times the alert level; the mark is the level.
    final alert = p.alertLevel;
    final scale = alert > 0 ? alert * 3 : (p.stock > 0 ? p.stock : 1);
    final fill = (p.stock / scale).clamp(0.0, 1.0);
    final mark = alert > 0 ? alert / scale : null;

    return InkWell(
      onTap: () => context.push('/products/view/${p.id}', extra: p),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ProductThumb(product: p, size: 44),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary)),
                        if (p.barcode.isNotEmpty)
                          Text(p.barcode,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13, color: colors.textMuted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
            SizedBox(
              width: _inStockWidth(wide),
              child: Padding(
                padding: EdgeInsets.only(right: wide ? 24 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(qtyWithUnit(p.stock, p.unit),
                            key: ValueKey('inv-qty-${p.id}'),
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: p.isOutOfStock || p.isLowStock
                                    ? color
                                    : colors.textPrimary)),
                        const Spacer(),
                        if (alert > 0)
                          Flexible(
                            child: Text(
                                tr('Alert at {qty}', {'qty': formatQty(alert)}),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12.5, color: colors.textMuted)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 6,
                      child: LayoutBuilder(
                        builder: (context, box) => Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            FractionallySizedBox(
                              widthFactor: fill,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                            if (mark != null)
                              Positioned(
                                left: box.maxWidth * mark - 1,
                                top: -3,
                                bottom: -3,
                                child: Container(
                                    width: 2, color: colors.textSecondary),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: _statusWidth(wide),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: color)),
                ),
              ),
            ),
            if (wide)
              SizedBox(
                width: _soldWidth,
                child: Text(sold > 0 ? formatQty(sold) : '—',
                    textAlign: TextAlign.right,
                    style:
                        TextStyle(fontSize: 15, color: colors.textPrimary)),
              ),
            SizedBox(
              width: _valueWidth(wide),
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary)),
            ),
            SizedBox(
              width: _moreWidth,
              child: PopupMenuButton<String>(
                key: ValueKey('inv-more-${p.id}'),
                tooltip: tr('More'),
                color: colors.card,
                position: PopupMenuPosition.under,
                icon: Icon(Icons.more_horiz_rounded,
                    color: colors.textSecondary),
                onSelected: (a) {
                  switch (a) {
                    case 'receive':
                      context.push('/inventory/receive', extra: [p]);
                    case 'writeoff':
                      onWriteOff();
                    case 'history':
                      onHistory();
                    case 'open':
                      context.push('/products/view/${p.id}', extra: p);
                  }
                },
                itemBuilder: (_) => [
                  tableMenuItem(
                      'receive', AppIcons.receive, tr('Receive stock'), colors),
                  tableMenuItem(
                      'history', AppIcons.history, tr('Stock history'), colors),
                  tableMenuItem(
                      'open', AppIcons.products, tr('Open product'), colors),
                  const PopupMenuDivider(),
                  tableMenuItem('writeoff', AppIcons.warning,
                      tr('Damaged or lost'), colors,
                      danger: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Deliveries, counts, history ────────────────────────────────────────────

const _whenWidth = 150.0;
const _changeWidth = 110.0;

class _EventsView extends StatelessWidget {
  final InventoryTab tab;
  final HistoryFilter kind;
  final ValueChanged<HistoryFilter> onKind;
  final TextEditingController search;
  final FocusNode searchFocus;
  final VoidCallback onSearch;
  final DateTime now;
  final bool shrinkWrap;

  const _EventsView({
    super.key,
    required this.tab,
    required this.kind,
    required this.onKind,
    required this.search,
    required this.searchFocus,
    required this.onSearch,
    required this.now,
    required this.shrinkWrap,
  });

  static const _limit = 300;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final moves = context.select((InventoryCubit c) => c.state.moves);
    final sold = context.watchSales();
    final fixed = switch (tab) {
      InventoryTab.deliveries => HistoryFilter.received,
      InventoryTab.counts => HistoryFilter.counted,
      _ => kind,
    };
    final q = search.text.trim().toLowerCase();
    // The newest sales are enough for the newest lines; a search looks
    // through them all.
    final sales = tab != InventoryTab.history
        ? const <SaleTransaction>[]
        : q.isEmpty
            ? sold.latest(_limit)
            : sold.withProductNamed(q);
    final all = StockEvent.merge(moves, sales);
    final shown = all
        .where((e) => matchesHistory(e, fixed))
        .where((e) => q.isEmpty || e.productName.toLowerCase().contains(q))
        .toList();
    final visible = shown.take(_limit).toList();

    final (emptyTitle, emptyMessage, action) = switch (tab) {
      InventoryTab.deliveries => (
          tr('No deliveries yet'),
          tr('Stock you receive from suppliers will show here.'),
          (tr('Receive stock'), '/inventory/receive', 'events-receive'),
        ),
      InventoryTab.counts => (
          tr('No stock counts yet'),
          tr('Count what is on the shelves to correct the numbers.'),
          (tr('Start a stock count'), '/inventory/count', 'events-count'),
        ),
      _ => (
          tr('No stock changes'),
          tr('Deliveries, sales, counts and write-offs will show here.'),
          null,
        ),
    };

    final rows = visible.isEmpty
        ? _Empty(
            title: q.isEmpty ? emptyTitle : tr('Nothing matches'),
            message: q.isEmpty ? emptyMessage : null,
          )
        : ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
            itemCount: visible.length + (shown.length > _limit ? 1 : 0),
            itemBuilder: (context, i) => i == visible.length
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                        tr('Showing the latest {limit}. Search to find older ones.',
                            {'limit': _limit}),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary)),
                  )
                : _EventRow(event: visible[i], now: now),
          );

    return _Panel(
      child: Column(
        mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  Expanded(
                    child: tab != InventoryTab.history
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: action == null
                                ? const SizedBox()
                                : OutlinedButton.icon(
                                    key: ValueKey(action.$3),
                                    onPressed: () => context.push(action.$2),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: colors.textPrimary,
                                      side: BorderSide(color: colors.border),
                                      minimumSize: const Size(0, 44),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12)),
                                    ),
                                    icon: Icon(
                                        tab == InventoryTab.counts
                                            ? AppIcons.count
                                            : AppIcons.receive,
                                        size: 18,
                                        color: colors.accent),
                                    label: Text(action.$1,
                                        style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w600)),
                                  ),
                          )
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: [
                              for (final (f, label) in [
                                (HistoryFilter.all, tr('All')),
                                (HistoryFilter.received, tr('Received')),
                                (HistoryFilter.sold, tr('Sold')),
                                (HistoryFilter.counted, tr('Counted')),
                                (HistoryFilter.writtenOff, tr('Written off')),
                                if (moves.any(
                                    (m) => m.kind == StockMoveKind.moved))
                                  (HistoryFilter.moved, tr('Moved')),
                              ]) ...[
                                CountChip(
                                  key: ValueKey('history-${f.name}'),
                                  label: label,
                                  count: all
                                      .where((e) => matchesHistory(e, f))
                                      .length,
                                  selected: kind == f,
                                  onTap: () => onKind(f),
                                ),
                                const SizedBox(width: 8),
                              ],
                            ]),
                          ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: box.maxWidth >= 1100 ? 320 : 240,
                    child: TableSearchBox(
                      key: const ValueKey('history-search'),
                      controller: search,
                      focusNode: searchFocus,
                      onChanged: onSearch,
                      hint: tr('Search product'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          TableHead(columns: [
            (tr('When'), _whenWidth, false),
            (tr('Product'), null, false),
            (tr('What happened'), null, false),
            (tr('Change'), _changeWidth, true),
          ]),
          Divider(height: 1, color: colors.divider),
          if (shrinkWrap) rows else Expanded(child: rows),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  final StockEvent event;
  final DateTime now;

  const _EventRow({required this.event, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final e = event;
    final (icon, color, background) = stockKindStyle(context, e.kind);
    final what = e.kind?.label ??
        ((e.sale?.isReturn ?? false) ? tr('Returned') : tr('Sold'));
    final qty = e.quantity > 0
        ? '+${formatQty(e.quantity)}'
        : formatQty(e.moved > 0 ? e.moved : e.quantity);
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(e.time.year, e.time.month, e.time.day);
    final when = day == today
        ? '${tr('Today')}, ${DateFormat('HH:mm').format(e.time)}'
        : DateFormat(e.time.year == now.year ? 'd MMM, HH:mm' : 'd MMM y')
            .format(e.time);
    final sale = e.sale;
    return InkWell(
      onTap: sale == null
          ? null
          : () => context.push('/sales/receipt/${sale.id}', extra: sale),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: _whenWidth,
              child: Text(when,
                  style:
                      TextStyle(fontSize: 14, color: colors.textSecondary)),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(e.productName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                        color: background,
                        borderRadius: BorderRadius.circular(8)),
                    child: Icon(icon, size: 16, color: color),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        [what, if (e.detail.isNotEmpty) e.detail].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14, color: colors.textPrimary)),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: _changeWidth,
              child: Text(qty,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: e.quantity > 0
                          ? colors.success
                          : e.quantity < 0
                              ? colors.textPrimary
                              : colors.textSecondary)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String title;
  final String? message;

  const _Empty({required this.title, this.message});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration:
                  BoxDecoration(color: colors.accentSoft, shape: BoxShape.circle),
              child: Icon(AppIcons.stock, size: 26, color: colors.accent),
            ),
            const SizedBox(height: 14),
            Text(title,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
            if (message != null) ...[
              const SizedBox(height: 4),
              Text(message!,
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 14.5, color: colors.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }
}
