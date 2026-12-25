import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/go_back.dart';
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
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

part 'stock_count_desktop.dart';

enum _Show { all, notCounted, different }

/// Count what's on the shelf; saving corrects the stock of every product
/// that was counted. Route: /inventory/count.
class StockCountPage extends StatefulWidget implements DesktopLayout {
  /// Where to count; null is the shop.
  final StockPlace? place;

  /// Fixed clock for tests.
  final DateTime? now;

  const StockCountPage({super.key, this.place, this.now});

  @override
  State<StockCountPage> createState() => _StockCountPageState();
}

class _StockCountPageState extends State<StockCountPage> {
  final Map<String, TextEditingController> _counts = {};
  String _query = '';
  _Show _show = _Show.all;
  bool _saving = false;
  late StockPlace? _place = widget.place;
  final _search = TextEditingController();

  void _set(VoidCallback change) => setState(change);

  PlacesBook get _book => context.read<InventoryCubit>().state.book;

  double _expected(Product p) => _book.quantity(p, _place?.id);

  /// How far off the count is; null when not counted.
  double? _change(Product p) {
    final c = _counted(p.id);
    if (c == null) return null;
    return _place == null
        ? _book.countChange(p, null, c)
        : roundQty(c - _expected(p));
  }

  Future<void> _setPlace(StockPlace? place) async {
    if (place?.id == _place?.id) return;
    if (_counts.values.any((c) => c.text.isNotEmpty)) {
      final yes = await showConfirmSheet(
        context: context,
        title: tr('Count {place} instead?',
            {'place': StockPlace.label(place?.name)}),
        message: tr('What you counted here is cleared. Save it first to '
            'keep it.'),
        keepLabel: tr('Back'),
        actionLabel: tr('Clear and switch'),
      );
      if (!yes || !mounted) return;
    }
    setState(() {
      for (final c in _counts.values) {
        c.clear();
      }
      _place = place;
    });
  }

  @override
  void dispose() {
    for (final c in _counts.values) {
      c.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  TextEditingController _controller(String id) =>
      _counts.putIfAbsent(id, TextEditingController.new);

  double? _counted(String id) => parseQty(_counts[id]?.text ?? '');

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _save(List<Product> products) async {
    final counted = <String, double>{
      for (final p in products)
        if (_counted(p.id) != null) p.id: _counted(p.id)!,
    };
    final differ = products
        .where((p) => _change(p) != null && _change(p) != 0)
        .toList();
    final valueChange = differ.fold<double>(
        0,
        (s, p) =>
            s +
            _book.countChange(p, _place?.id, _counted(p.id)!) * p.costPrice);
    final cubit = context.read<InventoryCubit>();
    final productBloc = context.read<ProductBloc>();

    if (differ.isNotEmpty) {
      final change = valueChange.abs() < 0.5
          ? ''
          : ' ${valueChange < 0 ? tr('Stock value goes down by {amount}.', {
                  'amount': formatTzs(valueChange.abs())
                }) : tr('Stock value goes up by {amount}.', {
                  'amount': formatTzs(valueChange.abs())
                })}';
      final yes = await showConfirmSheet(
        context: context,
        title: tr('Save the count?'),
        message: trn(differ.length, '{n} product changes to what you counted.',
                '{n} products change to what you counted.') +
            change,
        keepLabel: tr('Back'),
        actionLabel: tr('Save count'),
      );
      if (!yes || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final changed = await cubit.count(counted, place: _place, time: widget.now);
      productBloc.add(LoadProducts());
      if (!mounted) return;
      _snack(changed == 0
          ? tr('Stock matches your count')
          : trn(changed, 'Stock corrected for {n} product',
              'Stock corrected for {n} products'));
      context.canPop() ? context.pop(true) : context.go('/inventory');
    } on InventoryException catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _snack(e.message, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final products = context
        .select((ProductBloc b) => b.state.products)
        .where((p) => p.trackStock)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final countedCount = products.where((p) => _counted(p.id) != null).length;
    final differCount = products
        .where((p) => _change(p) != null && _change(p) != 0)
        .length;
    final q = _query.trim().toLowerCase();
    final hasPlaces =
        context.select((InventoryCubit c) => c.state.places.isNotEmpty);
    final shown = products.where((p) {
      if (q.isNotEmpty &&
          !p.name.toLowerCase().contains(q) &&
          !p.barcode.contains(q)) {
        return false;
      }
      final c = _counted(p.id);
      return switch (_show) {
        _Show.all => true,
        _Show.notCounted => c == null,
        _Show.different => c != null && _change(p) != 0,
      };
    }).toList();
    if (DesktopScope.of(context)) {
      return _DesktopCount(
        page: this,
        products: products,
        shown: shown,
        counted: countedCount,
        different: differCount,
        hasPlaces: hasPlaces,
      );
    }

    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.panel,
          border: Border(top: BorderSide(color: colors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('{count} of {count2} counted', {'count': countedCount, 'count2': products.length}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        differCount == 0
                            ? tr('No differences')
                            : tr('{count} different', {'count': differCount}),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13,
                          color: differCount == 0
                              ? colors.textSecondary
                              : colors.warning,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  flex: 5,
                  child: AppButton(
                  label: tr('Save count'),
                  icon: Icons.check_rounded,
                  expand: false,
                  height: 56,
                  onPressed: countedCount > 0 && !_saving
                      ? () => _save(products)
                      : null,
                ),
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
            InventoryHeader(title: tr('Stock count')),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
              child: Column(
                children: [
                  AppSearchField(
                    hint: tr('Search name or barcode'),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  if (hasPlaces) ...[
                    const SizedBox(height: AppSpacing.md),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PlaceChips(
                          value: _place?.id, onChanged: _setPlace),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  PillToggle<_Show>(
                    options: [
                      PillOption(_Show.all, tr('All')),
                      PillOption(_Show.notCounted, tr('To count')),
                      PillOption(_Show.different, tr('Different')),
                    ],
                    value: _show,
                    onChanged: (v) => setState(() => _show = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: products.isEmpty
                  ? Center(
                      child: EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: tr('No stock to count'),
                        message: tr('Turn on stock counting for products, or '
                            'receive stock first.'),
                      ),
                    )
                  : shown.isEmpty
                      ? Center(
                          child: EmptyState(
                            icon: Icons.search_off_rounded,
                            title: tr('Nothing here'),
                            message: _show == _Show.different
                                ? tr('No counted product differs from stock.')
                                : tr('Try another search.'),
                          ),
                        )
                      : ListView.builder(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(
                              AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                          itemCount: shown.length,
                          itemBuilder: (context, i) {
                            final p = shown[i];
                            return Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.sm),
                              child: _CountRow(
                                product: p,
                                expected: _expected(p),
                                diff: _change(p),
                                controller: _controller(p.id),
                                onChanged: () => setState(() {}),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  final Product product;
  final TextEditingController controller;
  final double expected;
  final double? diff;
  final VoidCallback onChanged;

  const _CountRow({
    required this.product,
    required this.controller,
    required this.expected,
    required this.diff,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final diff = this.diff;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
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
                const SizedBox(height: 2),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      tr('Expected {stock}', {'stock': qtyWithUnit(expected, product.unit)}),
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                    if (diff != null)
                      StatusTag(
                        label: diff == 0
                            ? tr('Matches')
                            : diff > 0
                                ? '+${formatQty(diff)}'
                                : formatQty(diff),
                        color: diff == 0 ? colors.success : colors.warning,
                        background:
                            diff == 0 ? colors.successSoft : colors.warningSoft,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 84,
            child: Semantics(
              label: tr('Counted {name}', {'name': product.name}),
              child: TextField(
                key: ValueKey('count-${product.id}'),
                controller: controller,
                textAlign: TextAlign.center,
                keyboardType: product.allowsDecimals
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  product.allowsDecimals
                      ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                      : FilteringTextInputFormatter.digitsOnly,
                ],
                onChanged: (_) => onChanged(),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: '—',
                  isDense: true,
                  filled: true,
                  fillColor: colors.stepperBg,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
