import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../inventory_cubit.dart';
import '../widgets/inventory_widgets.dart';

enum _Show { all, notCounted, different }

/// Count what's on the shelf; saving corrects the stock of every product
/// that was counted. Route: /inventory/count.
class StockCountPage extends StatefulWidget {
  /// Fixed clock for tests.
  final DateTime? now;

  const StockCountPage({super.key, this.now});

  @override
  State<StockCountPage> createState() => _StockCountPageState();
}

class _StockCountPageState extends State<StockCountPage> {
  final Map<String, TextEditingController> _counts = {};
  String _query = '';
  _Show _show = _Show.all;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _counts.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(String id) =>
      _counts.putIfAbsent(id, TextEditingController.new);

  int? _counted(String id) {
    final text = _counts[id]?.text.trim() ?? '';
    return text.isEmpty ? null : int.tryParse(text);
  }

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
    final counted = <String, int>{
      for (final p in products)
        if (_counted(p.id) != null) p.id: _counted(p.id)!,
    };
    final differ = products
        .where((p) => counted[p.id] != null && counted[p.id] != p.stock)
        .toList();
    final valueChange = differ.fold<double>(
        0, (s, p) => s + (counted[p.id]! - p.stock) * p.costPrice);
    final cubit = context.read<InventoryCubit>();
    final productBloc = context.read<ProductBloc>();

    if (differ.isNotEmpty) {
      final change = valueChange.abs() < 0.5
          ? ''
          : ' Stock value goes ${valueChange < 0 ? 'down' : 'up'} by '
              '${formatTzs(valueChange.abs())}.';
      final yes = await showConfirmSheet(
        context: context,
        title: 'Save the count?',
        message: '${differ.length} '
            '${differ.length == 1 ? 'product changes' : 'products change'} '
            'to what you counted.$change',
        keepLabel: 'Back',
        actionLabel: 'Save count',
      );
      if (!yes || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final changed = await cubit.count(counted, time: widget.now);
      productBloc.add(LoadProducts());
      if (!mounted) return;
      _snack(changed == 0
          ? 'Stock matches your count'
          : 'Stock corrected for $changed '
              '${changed == 1 ? 'product' : 'products'}');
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
        .where((p) => _counted(p.id) != null && _counted(p.id) != p.stock)
        .length;
    final q = _query.trim().toLowerCase();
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
        _Show.different => c != null && c != p.stock,
      };
    }).toList();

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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$countedCount of ${products.length} counted',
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
                            ? 'No differences'
                            : '$differCount different',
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
                AppButton(
                  label: 'Save count',
                  icon: Icons.check_rounded,
                  expand: false,
                  height: 56,
                  onPressed: countedCount > 0 && !_saving
                      ? () => _save(products)
                      : null,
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
            const InventoryHeader(title: 'Stock count'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
              child: Column(
                children: [
                  AppSearchField(
                    hint: 'Search name or barcode',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  PillToggle<_Show>(
                    options: const [
                      PillOption(_Show.all, 'All'),
                      PillOption(_Show.notCounted, 'To count'),
                      PillOption(_Show.different, 'Different'),
                    ],
                    value: _show,
                    onChanged: (v) => setState(() => _show = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: products.isEmpty
                  ? const Center(
                      child: EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: 'No stock to count',
                        message: 'Turn on stock counting for products, or '
                            'receive stock first.',
                      ),
                    )
                  : shown.isEmpty
                      ? Center(
                          child: EmptyState(
                            icon: Icons.search_off_rounded,
                            title: 'Nothing here',
                            message: _show == _Show.different
                                ? 'No counted product differs from stock.'
                                : 'Try another search.',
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
                                controller: _controller(p.id),
                                counted: _counted(p.id),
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
  final int? counted;
  final VoidCallback onChanged;

  const _CountRow({
    required this.product,
    required this.controller,
    required this.counted,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final c = counted;
    final diff = c == null ? null : c - product.stock;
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
                      'Expected ${product.stock}',
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                    if (diff != null)
                      StatusTag(
                        label: diff == 0
                            ? 'Matches'
                            : diff > 0
                                ? '+$diff'
                                : '$diff',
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
              label: 'Counted ${product.name}',
              child: TextField(
                key: ValueKey('count-${product.id}'),
                controller: controller,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
