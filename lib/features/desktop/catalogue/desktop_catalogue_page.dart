import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../catalogue/catalogue.dart';
import '../../catalogue/catalogue_pdf.dart';
import '../../product/domain/entities/product.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../product/presentation/widgets/product_thumb.dart';
import '../../shop/domain/entities/shop.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../widgets/table_parts.dart';
import '../widgets/window_parts.dart';

/// The catalogue on a computer: what to show on the left, the products to
/// send as a table on the right. The PDF opens in the computer's PDF
/// viewer (to save, print or attach); the price list is copied, ready to
/// paste into WhatsApp. Same choices as on a phone, remembered the same way.
class DesktopCataloguePage extends StatefulWidget {
  const DesktopCataloguePage({super.key});

  @override
  State<DesktopCataloguePage> createState() => _DesktopCataloguePageState();
}

class _DesktopCataloguePageState extends State<DesktopCataloguePage> {
  late CatalogueOptions _options = CatalogueOptions.load();
  late final _note = TextEditingController(text: _options.note);
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'catalogue search');

  /// Categories to send; empty means all of them.
  final _categories = <String>{};

  /// Products left out by hand.
  final _left = <String>{};
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _set(CatalogueOptions options) {
    setState(() => _options = options);
    options.save();
  }

  Shop get _shop {
    final state = context.read<ShopBloc>().state;
    return state is ShopLoaded ? state.shop : const Shop();
  }

  void _message(String text, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _openPdf(List<Product> products) async {
    if (_busy || products.isEmpty) return;
    setState(() => _busy = true);
    try {
      final shop = _shop;
      final bytes = await CataloguePdf.build(products, shop, _options);
      await CatalogueShare.file(bytes, shop);
    } catch (_) {
      if (mounted) _message(tr('Could not make the catalogue'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyText(List<Product> products) async {
    if (products.isEmpty) return;
    await CatalogueShare.copyText(products, _shop, _options);
    if (mounted) {
      _message(tr('Price list copied. Paste it into WhatsApp or a message.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // Loads the shop if nothing has yet: its name goes at the top.
    context.watch<ShopBloc>();
    final all = context.select((ProductBloc b) => b.state.products);
    final counts = <String, int>{};
    for (final p in all) {
      final c = p.category.trim();
      if (c.isNotEmpty) counts[c] = (counts[c] ?? 0) + 1;
    }
    final categories = counts.keys.toList()
      ..sort((a, b) =>
          trData(a).toLowerCase().compareTo(trData(b).toLowerCase()));
    final offered = all
        .where((p) =>
            (!_options.hideOut || !p.isOutOfStock) &&
            (_categories.isEmpty || _categories.contains(p.category.trim())))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final chosen = offered.where((p) => !_left.contains(p.id)).toList();
    final q = _search.text.trim().toLowerCase();
    final shown = q.isEmpty
        ? offered
        : offered
            .where((p) =>
                p.name.toLowerCase().contains(q) ||
                p.barcode.toLowerCase().contains(q))
            .toList();

    final header = _Header(
      busy: _busy,
      canSend: chosen.isNotEmpty,
      onPdf: () => _openPdf(chosen),
      onText: () => _copyText(chosen),
    );
    final options = _Options(
      options: _options,
      note: _note,
      onChanged: _set,
      categories: categories,
      counts: counts,
      total: all.length,
      chosenCategories: _categories,
      onCategory: (c) => setState(() {
        if (c == null) {
          _categories.clear();
        } else if (!_categories.remove(c)) {
          _categories.add(c);
        }
      }),
    );
    void flip(Product p) =>
        setState(() => _left.contains(p.id) ? _left.remove(p.id) : _left.add(p.id));
    void tickAll(bool on) => setState(() {
          for (final p in offered) {
            on ? _left.remove(p.id) : _left.add(p.id);
          }
        });

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f1): _searchFocus.requestFocus,
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: LayoutBuilder(builder: (context, box) {
          const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
          if (all.isEmpty) {
            return Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const Expanded(child: _NoProducts()),
                ],
              ),
            );
          }
          const sideBySide = 1000.0;
          final split = box.maxWidth >= sideBySide && box.maxHeight >= 560;
          final optionsWidth = box.maxWidth >= 1300 ? 380.0 : 330.0;
          final tableWidth = box.maxWidth -
              padding.horizontal -
              (split ? optionsWidth + 20 : 0);
          final wide = tableWidth >= 600;
          final top = _TableTop(
            offered: offered,
            chosen: chosen.length,
            search: _search,
            searchFocus: _searchFocus,
            onSearch: () => setState(() {}),
            onTickAll: tickAll,
            wide: wide,
          );
          Widget row(Product p) => _Row(
                key: ValueKey('catalogue-${p.id}'),
                product: p,
                on: !_left.contains(p.id),
                prices: _options.prices,
                wide: wide,
                onTap: () => flip(p),
              );
          final empty = _NothingShown(anyOffered: offered.isNotEmpty);
          final card = BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          );
          // Side by side when there is room, else one under the other.
          if (split) {
            return Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: optionsWidth,
                          child: SingleChildScrollView(child: options),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Container(
                            decoration: card,
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                top,
                                Expanded(
                                  child: shown.isEmpty
                                      ? Align(
                                          alignment: Alignment.topCenter,
                                          child: empty)
                                      : ListView.builder(
                                          key: const ValueKey('catalogue-list'),
                                          padding: EdgeInsets.zero,
                                          itemCount: shown.length,
                                          itemBuilder: (context, i) =>
                                              row(shown[i]),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          // One scroll for all; the rows are still built only when seen.
          return CustomScrollView(
            key: const ValueKey('catalogue-page'),
            slivers: [
              SliverPadding(
                padding: padding,
                sliver: SliverMainAxisGroup(slivers: [
                  SliverToBoxAdapter(child: header),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                  SliverToBoxAdapter(child: options),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                  DecoratedSliver(
                    decoration: card,
                    sliver: SliverMainAxisGroup(slivers: [
                      SliverToBoxAdapter(child: top),
                      if (shown.isEmpty)
                        SliverToBoxAdapter(child: empty)
                      else
                        SliverList.builder(
                          itemCount: shown.length,
                          itemBuilder: (context, i) => row(shown[i]),
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 8)),
                    ]),
                  ),
                ]),
              ),
            ],
          );
        }),
      ),
    );
  }
}

// ── Header ─────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final bool busy;
  final bool canSend;
  final VoidCallback onPdf;
  final VoidCallback onText;

  const _Header({
    required this.busy,
    required this.canSend,
    required this.onPdf,
    required this.onText,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    const label = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    final title = Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(AppIcons.catalogue, size: 21, color: colors.accent),
        ),
        const SizedBox(width: 14),
        Flexible(
          child: Text(tr('Catalogue'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: colors.textPrimary)),
        ),
      ],
    );
    final text = OutlinedButton.icon(
      key: const ValueKey('catalogue-text'),
      onPressed: canSend ? onText : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.textPrimary,
        backgroundColor: colors.card,
        side: BorderSide(color: colors.border),
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(AppIcons.copy, size: 18),
      label: Text(tr('Copy as text'), style: label),
    );
    final pdf = Tooltip(
      message: tr('Opens in your PDF viewer, to save, print or send'),
      child: FilledButton.icon(
        key: const ValueKey('catalogue-pdf'),
        onPressed: canSend && !busy ? onPdf : null,
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white))
            : const Icon(AppIcons.share, size: 18, color: Colors.white),
        label: Text(busy ? tr('Making it…') : tr('Open PDF'),
            style: label.copyWith(
                color: canSend && !busy ? Colors.white : null)),
      ),
    );
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < 820) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            title,
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: text),
              const SizedBox(width: 10),
              Expanded(child: pdf),
            ]),
          ],
        );
      }
      return Row(children: [
        Expanded(child: title),
        const SizedBox(width: 16),
        text,
        const SizedBox(width: 10),
        pdf,
      ]);
    });
  }
}

// ── What to show ───────────────────────────────────────────────────────────

class _Options extends StatelessWidget {
  final CatalogueOptions options;
  final TextEditingController note;
  final ValueChanged<CatalogueOptions> onChanged;
  final List<String> categories;
  final Map<String, int> counts;
  final int total;
  final Set<String> chosenCategories;
  final ValueChanged<String?> onCategory;

  const _Options({
    required this.options,
    required this.note,
    required this.onChanged,
    required this.categories,
    required this.counts,
    required this.total,
    required this.chosenCategories,
    required this.onCategory,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(text,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary)),
        );
    return Container(
      key: const ValueKey('catalogue-options'),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('What to show'),
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary)),
          const SizedBox(height: 18),
          label(tr('Prices')),
          _Segments(
            value: options.prices,
            onChanged: (v) => onChanged(options.copyWith(prices: v)),
          ),
          const SizedBox(height: 12),
          ToggleRow(
            key: const ValueKey('catalogue-photos'),
            title: tr('Show photos'),
            subtitle: tr('Off makes a short price list'),
            value: options.photos,
            onChanged: (v) => onChanged(options.copyWith(photos: v)),
          ),
          ToggleRow(
            key: const ValueKey('catalogue-hide-out'),
            title: tr('Leave out what has run out'),
            value: options.hideOut,
            onChanged: (v) => onChanged(options.copyWith(hideOut: v)),
          ),
          const SizedBox(height: 14),
          Labelled(
            label: tr('Message at the top (optional)'),
            child: TextField(
              key: const ValueKey('catalogue-note'),
              controller: note,
              maxLength: 120,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (v) => onChanged(options.copyWith(note: v)),
              style: windowFieldText(colors),
              decoration: windowBox(colors, hint: tr('e.g. Free delivery in town'))
                  .copyWith(counterText: ''),
            ),
          ),
          if (categories.length > 1) ...[
            const SizedBox(height: 20),
            label(tr('Categories')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CountChip(
                  key: const ValueKey('catalogue-cat-all'),
                  label: tr('All'),
                  count: total,
                  selected: chosenCategories.isEmpty,
                  onTap: () => onCategory(null),
                ),
                for (final c in categories)
                  CountChip(
                    key: ValueKey('catalogue-cat-$c'),
                    label: trData(c),
                    count: counts[c] ?? 0,
                    selected: chosenCategories.contains(c),
                    onTap: () => onCategory(c),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Retail | Wholesale | No prices.
class _Segments extends StatelessWidget {
  final CataloguePrices value;
  final ValueChanged<CataloguePrices> onChanged;

  const _Segments({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          for (final (p, text) in [
            (CataloguePrices.retail, tr('Retail')),
            (CataloguePrices.wholesale, tr('Wholesale')),
            (CataloguePrices.none, tr('No prices')),
          ])
            Expanded(
              child: Semantics(
                selected: p == value,
                button: true,
                child: Material(
                  color: p == value ? colors.card : Colors.transparent,
                  elevation: p == value ? 1 : 0,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    key: ValueKey('catalogue-prices-${p.name}'),
                    onTap: () => onChanged(p),
                    borderRadius: BorderRadius.circular(9),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 9),
                      child: Text(text,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p == value
                                  ? colors.accent
                                  : colors.textSecondary)),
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

// ── Products to send ───────────────────────────────────────────────────────

const _checkWidth = 44.0;

/// Above the rows: how many go, tick all, search, and the column names.
class _TableTop extends StatelessWidget {
  final List<Product> offered;
  final int chosen;
  final TextEditingController search;
  final FocusNode searchFocus;
  final VoidCallback onSearch;
  final ValueChanged<bool> onTickAll;
  final bool wide;

  const _TableTop({
    required this.offered,
    required this.chosen,
    required this.search,
    required this.searchFocus,
    required this.onSearch,
    required this.onTickAll,
    required this.wide,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final allOn = offered.isNotEmpty && chosen == offered.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        trn(chosen, '{n} product to send',
                            '{n} products to send'),
                        key: const ValueKey('catalogue-count'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (offered.isNotEmpty)
                      TextButton(
                        key: const ValueKey('catalogue-tick-all'),
                        onPressed: () => onTickAll(!allOn),
                        child: Text(
                            allOn ? tr('Untick all') : tr('Tick all'),
                            style: const TextStyle(
                                fontSize: 14.5, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: wide ? 260 : 200,
                child: TableSearchBox(
                  key: const ValueKey('catalogue-search'),
                  controller: search,
                  focusNode: searchFocus,
                  onChanged: onSearch,
                ),
              ),
            ],
          ),
        ),
        TableHead(
          padding: const EdgeInsets.fromLTRB(16, 4, 20, 12),
          columns: [
            ('', _checkWidth + 52, false),
            (tr('Product'), null, false),
            if (wide) (tr('Category'), 160, false),
            (tr('Price'), 150, true),
          ],
        ),
        Divider(height: 1, color: colors.divider),
      ],
    );
  }
}

class _NothingShown extends StatelessWidget {
  final bool anyOffered;

  const _NothingShown({required this.anyOffered});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        anyOffered ? tr('Nothing matches') : tr('No products match these choices.'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, color: colors.textSecondary),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final Product product;
  final bool on;
  final CataloguePrices prices;
  final bool wide;
  final VoidCallback onTap;

  const _Row({
    super.key,
    required this.product,
    required this.on,
    required this.prices,
    required this.wide,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    final price = Catalogue.price(p, prices);
    final pack = Catalogue.packPrice(p, prices);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.divider)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 20, 10),
            child: Opacity(
              // Left out: still there to tick again, but quieter.
              opacity: on ? 1 : 0.5,
              child: Row(
                children: [
                  SizedBox(
                    width: _checkWidth,
                    child: Checkbox(value: on, onChanged: (_) => onTap()),
                  ),
                  ProductThumb(product: p, size: 40),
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
                        if (p.isOutOfStock || pack != null)
                          Text(
                            [
                              if (pack != null) pack,
                              if (p.isOutOfStock) tr('Out of stock'),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13,
                                color: p.isOutOfStock
                                    ? colors.danger
                                    : colors.textSecondary),
                          ),
                      ],
                    ),
                  ),
                  if (wide)
                    SizedBox(
                      width: 160,
                      child: Text(
                          p.category.trim().isEmpty
                              ? '—'
                              : trData(p.category.trim()),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14.5, color: colors.textSecondary)),
                    ),
                  SizedBox(
                    width: 150,
                    child: Text(price ?? '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoProducts extends StatelessWidget {
  const _NoProducts();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.catalogue, size: 40, color: colors.textMuted),
          const SizedBox(height: 12),
          Text(tr('No products yet'),
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary)),
          const SizedBox(height: 4),
          Text(tr('Add products first, then send them to your customers.'),
              style: TextStyle(fontSize: 14.5, color: colors.textSecondary)),
        ],
      ),
    );
  }
}
