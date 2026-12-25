import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../product/presentation/widgets/product_thumb.dart';
import 'window_parts.dart';

/// Finds products by name or barcode. Enter (or a scanner) adds the
/// barcode's product, or the first match.
class ProductSearchBox extends StatefulWidget {
  final ValueChanged<Product> onPicked;

  /// Keys are '{keyPrefix}-search', '-results' and '-result-{id}'.
  final String keyPrefix;

  const ProductSearchBox(
      {super.key, required this.onPicked, required this.keyPrefix});

  @override
  State<ProductSearchBox> createState() => _ProductSearchBoxState();
}

class _ProductSearchBoxState extends State<ProductSearchBox> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  static const _shown = 6;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<Product> _matches(List<Product> all) {
    final q = _text.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final found = all
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            p.barcode.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) {
        // The exact code first, then names that start with the words.
        int rank(Product p) => p.barcode.toLowerCase() == q
            ? 0
            : p.name.toLowerCase().startsWith(q)
                ? 1
                : 2;
        final r = rank(a).compareTo(rank(b));
        return r != 0
            ? r
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return found;
  }

  void _pick(Product p) {
    widget.onPicked(p);
    _text.clear();
    setState(() {});
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final all = context.select((ProductBloc b) => b.state.products);
    final matches = _matches(all);
    final typed = _text.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: ValueKey('${widget.keyPrefix}-search'),
          controller: _text,
          focusNode: _focus,
          autofocus: true,
          style: windowFieldText(colors),
          decoration: windowBox(colors,
              hint: tr('Scan a barcode or search products'),
              prefix: Icon(AppIcons.search,
                  size: 19, color: colors.textSecondary)),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            // Worked out again: a scanner can press Enter before the
            // screen has caught up with what it typed.
            final now = _matches(context.read<ProductBloc>().state.products);
            if (now.isNotEmpty) {
              _pick(now.first);
            } else {
              _focus.requestFocus();
            }
          },
        ),
        if (typed)
          Container(
            key: ValueKey('${widget.keyPrefix}-results'),
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: matches.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(tr('Nothing matches'),
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textSecondary)),
                  )
                : Column(
                    children: [
                      for (final (i, p) in matches.take(_shown).indexed) ...[
                        if (i > 0) Divider(height: 1, color: colors.divider),
                        _SearchResult(
                            keyPrefix: widget.keyPrefix,
                            product: p,
                            onTap: () => _pick(p)),
                      ],
                      if (matches.length > _shown)
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(
                              tr('{n} more, type more to narrow it down',
                                  {'n': '${matches.length - _shown}'}),
                              style: TextStyle(
                                  fontSize: 13, color: colors.textMuted)),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}

class _SearchResult extends StatelessWidget {
  final String keyPrefix;
  final Product product;
  final VoidCallback onTap;

  const _SearchResult(
      {required this.keyPrefix, required this.product, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    return InkWell(
      key: ValueKey('$keyPrefix-result-${p.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            ProductThumb(product: p, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                  if (p.barcode.isNotEmpty)
                    Text(p.barcode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5, color: colors.textMuted)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(tr('Now: {p}', {'p': stockLabel(p)}),
                style: TextStyle(fontSize: 13.5, color: colors.textSecondary)),
            const SizedBox(width: 12),
            Icon(AppIcons.add, size: 18, color: colors.accent),
          ],
        ),
      ),
    );
  }
}
