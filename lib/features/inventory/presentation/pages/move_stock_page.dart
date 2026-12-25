import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/product_search_box.dart';
import '../../../desktop/widgets/window_parts.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../product/presentation/widgets/product_thumb.dart';
import '../../../shop/presentation/widgets/shop_fields.dart';
import '../../domain/stock_places.dart';
import '../inventory_cubit.dart';
import '../widgets/inventory_widgets.dart';
import '../widgets/stock_ui.dart';

part 'move_stock_desktop.dart';

/// What the move page opens with. A null place is the shop.
class MoveStart {
  final StockPlace? from;
  final StockPlace? to;

  /// How many of each; more than there is becomes all there is.
  final Map<Product, double> units;

  const MoveStart({this.from, this.to, this.units = const {}});
}

/// Moves stock from one place to another. Route: /inventory/move (extra:
/// [MoveStart]).
class MoveStockPage extends StatefulWidget implements DesktopLayout {
  final MoveStart start;

  /// Fixed clock for tests.
  final DateTime? now;

  const MoveStockPage({super.key, this.start = const MoveStart(), this.now});

  @override
  State<MoveStockPage> createState() => _MoveStockPageState();
}

class _Line {
  final Product product;
  final TextEditingController qty;

  _Line(this.product, double quantity)
      : qty = TextEditingController(text: plainQty(quantity));

  double get quantity => parseQty(qty.text) ?? 0;
}

class _MoveStockPageState extends State<MoveStockPage> {
  final List<_Line> _lines = [];
  final _note = TextEditingController();
  StockPlace? _from;
  StockPlace? _to;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final book = context.read<InventoryCubit>().state.book;
    final start = widget.start;
    _from = start.from;
    _to = start.to;
    if (_from?.id == _to?.id) {
      // From the shop to the first place, unless told otherwise.
      if (_from == null) _to = book.places.firstOrNull;
    }
    for (final MapEntry(key: p, value: wanted) in start.units.entries) {
      final there = book.quantity(p, _from?.id);
      if (there > 0) {
        _lines.add(_Line(p, wanted > there ? there : wanted));
      }
    }
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.qty.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  /// Choosing the place on the other side swaps them.
  void _setFrom(StockPlace? p) => setState(() {
        if (p?.id == _to?.id) _to = _from;
        _from = p;
      });

  void _setTo(StockPlace? p) => setState(() {
        if (p?.id == _from?.id) _from = _to;
        _to = p;
      });

  Future<void> _addItem(PlacesBook book) async {
    final p = await pickProduct(
      context,
      title: tr('What are you moving?'),
      onlyTracked: true,
      exclude: {for (final l in _lines) l.product.id},
      quantityOf: (p) => book.quantity(p, _from?.id),
    );
    if (p != null && mounted) {
      final there = book.quantity(p, _from?.id);
      setState(() => _lines.add(_Line(p, there < 1 ? there : 1)));
    }
  }

  /// A product picked on a computer (search box or scanner).
  void _addProduct(Product p, PlacesBook book) {
    if (_lines.any((l) => l.product.id == p.id)) return;
    final there = book.quantity(p, _from?.id);
    if (!p.trackStock || there <= 0) {
      showStockMessage(
          context,
          tr('No {name} in {place}',
              {'name': p.name, 'place': StockPlace.label(_from?.name)}),
          error: true);
      return;
    }
    setState(() => _lines.add(_Line(p, there < 1 ? there : 1)));
  }

  void _set(VoidCallback change) => setState(change);

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final n = await context.read<InventoryCubit>().moveStock(
          {for (final l in _lines) l.product: l.quantity},
          from: _from,
          to: _to,
          note: _note.text,
          time: widget.now,
        );
    if (!mounted) return;
    showStockMessage(
        context,
        trn(n, '{n} product moved to {place}', '{n} products moved to {place}',
            {'place': StockPlace.label(_to?.name)}));
    context.canPop() ? context.pop(true) : context.go('/inventory/places');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final book = context.watch<InventoryCubit>().state.book;
    final fresh = {for (final p in products) p.id: p};
    double there(Product p) => book.quantity(fresh[p.id] ?? p, _from?.id);

    final units = roundQty(_lines.fold(0.0, (sum, l) => sum + l.quantity));
    final ready = _lines.isNotEmpty &&
        _from?.id != _to?.id &&
        _lines.every(
            (l) => l.quantity > 0 && l.quantity <= there(l.product));
    final known = {for (final l in _lines) l.product.id};
    final rest = _from == null
        ? const <({Product product, double quantity})>[]
        : book
            .stockIn(_from!.id, products)
            .where((s) => !known.contains(s.product.id))
            .toList();
    if (DesktopScope.of(context)) {
      return _DesktopMove(
          page: this,
          book: book,
          there: there,
          units: units,
          ready: ready,
          rest: rest);
    }

    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: book.isEmpty
          ? null
          : StockBottomBar(
              title: trnQty(units, '{n} unit', '{n} units'),
              subtitle: tr('to {place}', {'place': StockPlace.label(_to?.name)}),
              label: tr('Move'),
              icon: Icons.swap_horiz_rounded,
              onPressed: ready && !_saving ? _save : null,
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Move stock')),
            Expanded(
              child: book.isEmpty
                  ? Center(
                      child: EmptyState(
                        icon: Icons.warehouse_outlined,
                        title: tr('All your stock is in the shop'),
                        action: AppButton(
                          label: tr('Stock places'),
                          expand: false,
                          onPressed: () => context
                              .pushReplacement('/inventory/places'),
                        ),
                      ),
                    )
                  : ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                      children: [
                        SectionTitle(tr('From'),
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8)),
                        PlaceChips(
                            name: 'from',
                            value: _from?.id,
                            onChanged: _setFrom),
                        SectionTitle(tr('To'),
                            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8)),
                        PlaceChips(
                            name: 'to', value: _to?.id, onChanged: _setTo),
                        SectionTitle(tr('Items')),
                        for (final l in _lines) ...[
                          StockLineCard(
                            key: ObjectKey(l),
                            name: l.product.name,
                            subtitle: tr('{n} in {place}', {
                              'n': qtyWithUnit(
                                  there(l.product), l.product.unit),
                              'place': StockPlace.label(_from?.name),
                            }),
                            quantity: l.qty,
                            decimal: l.product.allowsDecimals,
                            onChanged: () => setState(() {}),
                            onRemove: () => setState(() {
                              _lines.remove(l);
                              l.qty.dispose();
                            }),
                            children: [
                              if (l.quantity > there(l.product))
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    tr('More than there is'),
                                    style: TextStyle(
                                        fontSize: 13, color: colors.danger),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        AppButton(
                          label: _lines.isEmpty
                              ? tr('Add item')
                              : tr('Add another item'),
                          icon: Icons.add_rounded,
                          style: AppButtonStyle.tonal,
                          onPressed: () => _addItem(book),
                        ),
                        if (rest.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.md),
                          AppButton(
                            key: const ValueKey('move-all'),
                            label: tr('Add everything in {place}',
                                {'place': _from!.name}),
                            icon: Icons.playlist_add_rounded,
                            style: AppButtonStyle.secondary,
                            onPressed: () => setState(() {
                              for (final s in rest) {
                                _lines.add(_Line(s.product, s.quantity));
                              }
                            }),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                        TextField(
                          controller: _note,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: shopField(
                              context, tr('Note'), tr('Optional')),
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
