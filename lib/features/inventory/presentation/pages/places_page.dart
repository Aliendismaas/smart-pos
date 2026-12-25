import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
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
import '../widgets/inventory_widgets.dart';
import '../widgets/stock_ui.dart';
import 'move_stock_page.dart';

part 'places_desktop.dart';

/// Asks for a place's name until it is one no other place has.
Future<String?> _askName(BuildContext context, {StockPlace? place}) async {
  final name = await showTextPromptSheet(
    context: context,
    title: place == null ? tr('New place') : tr('Rename'),
    subtitle: place == null
        ? tr('Somewhere you keep stock besides the shop.')
        : null,
    hint: tr('e.g. Store room'),
    initial: place?.name ?? '',
    actionLabel: place == null ? tr('Add place') : tr('Save'),
  );
  if (name == null || !context.mounted) return null;
  final key = name.toLowerCase();
  final taken = key == 'shop' ||
      key == tr('Shop').toLowerCase() ||
      context
          .read<InventoryCubit>()
          .state
          .places
          .any((p) => p.id != place?.id && p.name.toLowerCase() == key);
  if (!taken) return name;
  showStockMessage(
      context, tr('There is already a place called {name}', {'name': name}),
      error: true);
  return null;
}

/// The shop and every other place stock is kept, with what is in each.
/// Route: /inventory/places.
class PlacesPage extends StatelessWidget implements DesktopLayout {
  const PlacesPage({super.key});

  Future<void> _add(BuildContext context) async {
    final cubit = context.read<InventoryCubit>();
    final name = await _askName(context);
    if (name != null) await cubit.addPlace(name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final book = context.watch<InventoryCubit>().state.book;
    if (DesktopScope.of(context)) {
      return _DesktopPlaces(page: this, book: book, products: products);
    }

    Widget tile(StockPlace? place) {
      final stock = book.stockIn(place?.id, products);
      final value =
          stock.fold(0.0, (sum, s) => sum + s.quantity * s.product.costPrice);
      return MenuTile(
        key: ValueKey('place-${place?.id ?? 'shop'}'),
        icon: place == null
            ? Icons.storefront_outlined
            : Icons.warehouse_outlined,
        title: StockPlace.label(place?.name),
        subtitle: stock.isEmpty
            ? tr('Empty')
            : [
                trn(stock.length, '{n} product', '{n} products'),
                if (value > 0) formatTzs(value),
              ].join(' · '),
        onTap: () => context.push('/inventory/places/${place?.id ?? 'shop'}'),
      );
    }

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Stock places'), actions: [
              if (!book.isEmpty)
                HeaderAction(
                  key: const ValueKey('add-place'),
                  icon: Icons.add_rounded,
                  tooltip: tr('Add place'),
                  filled: true,
                  onPressed: () => _add(context),
                ),
            ]),
            Expanded(
              child: book.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        child: EmptyState(
                          icon: Icons.warehouse_outlined,
                          title: tr('All your stock is in the shop'),
                          message: tr('Do you also keep stock in a store room '
                              'or a godown? Add it here to see how much is '
                              'where, and what to bring to the shop.'),
                          action: AppButton(
                            label: tr('Add place'),
                            icon: Icons.add_rounded,
                            expand: false,
                            onPressed: () => _add(context),
                          ),
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                      children: [
                        MenuGroup(children: [
                          tile(null),
                          for (final p in book.places) tile(p),
                        ]),
                        const SizedBox(height: AppSpacing.lg),
                        AppButton(
                          key: const ValueKey('move-stock'),
                          label: tr('Move stock'),
                          icon: Icons.swap_horiz_rounded,
                          onPressed: () => context.push('/inventory/move'),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                          child: Text(
                            tr('Sales always come out of the shop, so record '
                                'what you bring over from a store.'),
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: colors.textSecondary),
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

/// What is in one place. Route: /inventory/places/:id ('shop' for the
/// shop).
class PlacePage extends StatefulWidget implements DesktopLayout {
  final String placeId;

  const PlacePage({super.key, required this.placeId});

  @override
  State<PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends State<PlacePage> {
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _searchChanged() => setState(() => _query = _search.text);

  Future<void> _more(StockPlace place, bool empty) async {
    final action = await showAppSheet<String>(
      context: context,
      title: place.name,
      builder: (sheet) {
        final colors = PosColors.of(sheet);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: MenuGroup(children: [
            MenuTile(
              icon: Icons.edit_outlined,
              title: tr('Rename'),
              onTap: () => Navigator.of(sheet).pop('rename'),
            ),
            MenuTile(
              icon: Icons.delete_outline_rounded,
              title: tr('Remove this place'),
              subtitle: empty ? null : tr('Move its stock out first'),
              iconColor: empty ? colors.danger : colors.textMuted,
              iconBackground: empty ? colors.dangerSoft : colors.stepperBg,
              showChevron: false,
              onTap: empty ? () => Navigator.of(sheet).pop('remove') : null,
            ),
          ]),
        );
      },
    );
    if (!mounted) return;
    if (action == 'rename') {
      await _rename(place);
    } else if (action == 'remove') {
      await _remove(place);
    }
  }

  Future<void> _rename(StockPlace place) async {
    final cubit = context.read<InventoryCubit>();
    final name = await _askName(context, place: place);
    if (name != null) await cubit.renamePlace(place, name);
  }

  Future<void> _remove(StockPlace place) async {
    final cubit = context.read<InventoryCubit>();
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Remove {name}?', {'name': place.name}),
      message: tr('Its past stock changes stay in the history.'),
      keepLabel: tr('Keep it'),
      actionLabel: tr('Remove'),
    );
    if (!yes || !mounted) return;
    context.canPop() ? context.pop() : context.go('/inventory/places');
    await cubit.deletePlace(place);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context.select((ProductBloc b) => b.state.products);
    final book = context.watch<InventoryCubit>().state.book;
    final place =
        book.places.where((p) => p.id == widget.placeId).firstOrNull;
    if (place == null && widget.placeId != 'shop') {
      return Scaffold(
        backgroundColor: colors.panel,
        body: SafeArea(
          child: Column(children: [
            InventoryHeader(title: tr('Stock places')),
            Expanded(
              child: Center(
                child: EmptyState(
                  icon: Icons.warehouse_outlined,
                  title: tr('Place not found'),
                  message: tr('It may have been removed on another phone.'),
                ),
              ),
            ),
          ]),
        ),
      );
    }

    final stock = book.stockIn(place?.id, products);
    final q = _query.trim().toLowerCase();
    final shown = stock
        .where((s) =>
            q.isEmpty ||
            s.product.name.toLowerCase().contains(q) ||
            s.product.barcode.contains(q))
        .toList();
    final value =
        stock.fold(0.0, (sum, s) => sum + s.quantity * s.product.costPrice);
    if (DesktopScope.of(context)) {
      return _DesktopPlace(
          state: this,
          place: place,
          book: book,
          stock: stock,
          shown: shown,
          value: value);
    }

    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: stock.isEmpty
          ? null
          : StockBottomBar(
              title: formatTzs(value),
              subtitle: trn(stock.length, '{n} product', '{n} products'),
              label: tr('Move'),
              icon: Icons.swap_horiz_rounded,
              onPressed: () => context.push('/inventory/move',
                  extra: MoveStart(from: place)),
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: StockPlace.label(place?.name), actions: [
              HeaderAction(
                icon: Icons.fact_check_outlined,
                tooltip: tr('Stock count'),
                onPressed: () =>
                    context.push('/inventory/count', extra: place),
              ),
              if (place != null)
                HeaderAction(
                  key: const ValueKey('place-more'),
                  icon: Icons.more_horiz_rounded,
                  tooltip: tr('More'),
                  onPressed: () => _more(place, stock.isEmpty),
                ),
            ]),
            if (stock.length > 6)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                child: AppSearchField(
                  hint: tr('Search name or barcode'),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            Expanded(
              child: stock.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        child: EmptyState(
                          icon: Icons.inventory_2_outlined,
                          title: tr('Nothing here yet'),
                          message: place == null
                              ? null
                              : tr('Move stock here from the shop, or choose '
                                  'this place when a delivery arrives.'),
                          action: place == null
                              ? null
                              : AppButton(
                                  label: tr('Move stock here'),
                                  icon: Icons.swap_horiz_rounded,
                                  expand: false,
                                  onPressed: () => context.push(
                                      '/inventory/move',
                                      extra: MoveStart(to: place)),
                                ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                      itemCount: shown.length,
                      itemBuilder: (context, i) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: _StockRow(
                          product: shown[i].product,
                          quantity: shown[i].quantity,
                          book: book,
                          placeId: place?.id,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StockRow extends StatelessWidget {
  final Product product;
  final double quantity;
  final PlacesBook book;
  final String? placeId;

  const _StockRow({
    required this.product,
    required this.quantity,
    required this.book,
    required this.placeId,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // Where else there is some.
    final others = [
      for (final p in <StockPlace?>[null, ...book.places])
        if (p?.id != placeId && book.quantity(product, p?.id) > 0)
          '${StockPlace.label(p?.name)}: '
              '${formatQty(book.quantity(product, p?.id))}',
    ];
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                if (others.isNotEmpty)
                  Text(
                    others.join(' · '),
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            qtyWithUnit(quantity, product.unit),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
