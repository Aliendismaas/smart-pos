import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:printing/printing.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../inventory/presentation/widgets/inventory_widgets.dart';
import '../inventory/presentation/widgets/stock_ui.dart';
import '../product/domain/entities/product.dart';
import '../product/presentation/bloc/product_bloc.dart';
import '../product/presentation/widgets/product_thumb.dart';
import '../shop/domain/entities/shop.dart';
import '../shop/presentation/bloc/shop_bloc.dart';
import '../shop/presentation/widgets/shop_fields.dart';
import '../desktop/catalogue/desktop_catalogue_page.dart';
import '../desktop/desktop_frame.dart';
import 'catalogue.dart';
import 'catalogue_pdf.dart';

/// Picks products and sends them to customers as a PDF with photos, or as
/// a price list in a message. Route: /catalogue.
class CataloguePage extends StatefulWidget
    implements DesktopLayout {
  const CataloguePage({super.key});

  @override
  State<CataloguePage> createState() => _CataloguePageState();
}

class _CataloguePageState extends State<CataloguePage> {
  late CatalogueOptions _options = CatalogueOptions.load();
  late final _note = TextEditingController(text: _options.note);

  /// Categories to send; empty means all of them.
  final _categories = <String>{};

  /// Products left out by hand.
  final _left = <String>{};
  String _query = '';
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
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

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      await work();
    } catch (_) {
      if (mounted) {
        showStockMessage(context, tr('Could not make the catalogue'),
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePdf(List<Product> products) => _run(() async {
        final shop = _shop;
        final bytes = await CataloguePdf.build(products, shop, _options);
        await CatalogueShare.file(bytes, shop);
      });

  Future<void> _shareText(List<Product> products) =>
      _run(() => CatalogueShare.text(products, _shop, _options));

  void _preview(List<Product> products) {
    final shop = _shop, options = _options;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          _PreviewPage(products: products, shop: shop, options: options),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return const DesktopCataloguePage();
    final colors = PosColors.of(context);
    // Loads the shop if nothing has yet: its name goes at the top.
    context.watch<ShopBloc>();
    return BlocBuilder<ProductBloc, ProductState>(
      buildWhen: (p, c) => p.products != c.products,
      builder: (context, state) {
        final all = state.products;
        final categories = {
          for (final p in all) p.category.trim(),
        }.where((c) => c.isNotEmpty).toList()
          ..sort((a, b) =>
              trData(a).toLowerCase().compareTo(trData(b).toLowerCase()));
        final offered = all
            .where((p) =>
                (!_options.hideOut || !p.isOutOfStock) &&
                (_categories.isEmpty ||
                    _categories.contains(p.category.trim())))
            .toList()
          ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final chosen = offered.where((p) => !_left.contains(p.id)).toList();
        final q = _query.trim().toLowerCase();
        final shown = q.isEmpty
            ? offered
            : offered.where((p) => p.name.toLowerCase().contains(q)).toList();

        return Scaffold(
          backgroundColor: colors.panel,
          bottomNavigationBar:
              all.isEmpty ? null : _sendBar(colors, chosen),
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                InventoryHeader(title: tr('Catalogue')),
                Expanded(
                  child: all.isEmpty
                      ? Center(
                          child: EmptyState(
                            icon: Icons.menu_book_outlined,
                            title: tr('No products yet'),
                            message: tr('Add products first, then send them '
                                'to your customers.'),
                          ),
                        )
                      : CustomScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(
                                  AppSpacing.lg, 4, AppSpacing.lg, 0),
                              sliver: SliverList.list(
                                  children: _settings(colors, categories)),
                            ),
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg),
                              sliver: SliverToBoxAdapter(
                                child: _listHead(
                                    colors, offered, chosen.length),
                              ),
                            ),
                            if (shown.isEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    tr('Nothing matches'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 15,
                                        color: colors.textSecondary),
                                  ),
                                ),
                              ),
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(
                                  AppSpacing.lg, 0, AppSpacing.lg, 24),
                              sliver: SliverList.builder(
                                itemCount: shown.length,
                                itemBuilder: (context, i) =>
                                    _row(colors, shown[i]),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _settings(PosColors colors, List<String> categories) => [
        PillToggle<CataloguePrices>(
          options: [
            PillOption(CataloguePrices.retail, tr('Retail')),
            PillOption(CataloguePrices.wholesale, tr('Wholesale')),
            PillOption(CataloguePrices.none, tr('No prices')),
          ],
          value: _options.prices,
          onChanged: (v) => _set(_options.copyWith(prices: v)),
        ),
        const SizedBox(height: AppSpacing.md),
        MenuGroup(children: [
          MenuTile(
            key: const ValueKey('catalogue-photos'),
            icon: Icons.photo_outlined,
            title: tr('Show photos'),
            subtitle: tr('Off makes a short price list'),
            trailing: Switch(
              value: _options.photos,
              onChanged: (v) => _set(_options.copyWith(photos: v)),
            ),
            onTap: () => _set(_options.copyWith(photos: !_options.photos)),
          ),
          MenuTile(
            key: const ValueKey('catalogue-hide-out'),
            icon: Icons.remove_shopping_cart_outlined,
            title: tr('Leave out what has run out'),
            iconColor: colors.warning,
            iconBackground: colors.warningSoft,
            trailing: Switch(
              value: _options.hideOut,
              onChanged: (v) => _set(_options.copyWith(hideOut: v)),
            ),
            onTap: () => _set(_options.copyWith(hideOut: !_options.hideOut)),
          ),
        ]),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const ValueKey('catalogue-note'),
          controller: _note,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) => _set(_options.copyWith(note: v)),
          style: TextStyle(fontSize: 16, color: colors.textPrimary),
          decoration: shopField(context, tr('Message at the top (optional)'),
                  tr('e.g. Free delivery in town'),
                  icon: Icons.campaign_outlined)
              .copyWith(counterText: ''),
        ),
        if (categories.length > 1) ...[
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in [null, ...categories])
                _chip(
                  colors,
                  c == null ? tr('All') : trData(c),
                  selected:
                      c == null ? _categories.isEmpty : _categories.contains(c),
                  onTap: () => setState(() {
                    if (c == null) {
                      _categories.clear();
                    } else if (!_categories.remove(c)) {
                      _categories.add(c);
                    }
                  }),
                ),
            ],
          ),
        ],
      ];

  Widget _chip(PosColors colors, String label,
          {required bool selected, required VoidCallback onTap}) =>
      ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: AppTheme.primaryColor,
        showCheckmark: false,
        labelStyle: TextStyle(
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : colors.textPrimary,
        ),
        onSelected: (_) => onTap(),
      );

  Widget _listHead(PosColors colors, List<Product> offered, int chosen) {
    final all = chosen == offered.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          trn(chosen, '{n} product to send', '{n} products to send'),
          actionLabel: offered.isEmpty
              ? null
              : all
                  ? tr('Untick all')
                  : tr('Tick all'),
          onAction: offered.isEmpty
              ? null
              : () => setState(() {
                    for (final p in offered) {
                      all ? _left.add(p.id) : _left.remove(p.id);
                    }
                  }),
        ),
        if (offered.length > 8)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: AppSearchField(
              hint: tr('Search products'),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
      ],
    );
  }

  Widget _row(PosColors colors, Product p) {
    final on = !_left.contains(p.id);
    void flip() =>
        setState(() => on ? _left.add(p.id) : _left.remove(p.id));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SectionCard(
        key: ValueKey('catalogue-${p.id}'),
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        onTap: flip,
        child: Row(
          children: [
            ProductThumb(product: p, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (Catalogue.price(p, _options.prices) case final price?)
                    Text(
                      price,
                      style:
                          TextStyle(fontSize: 13.5, color: colors.textSecondary),
                    ),
                ],
              ),
            ),
            Checkbox(value: on, onChanged: (_) => flip()),
          ],
        ),
      ),
    );
  }

  Widget _sendBar(PosColors colors, List<Product> chosen) => DecoratedBox(
        decoration: BoxDecoration(
          color: colors.card,
          border: Border(top: BorderSide(color: colors.divider)),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppButton(
                  key: const ValueKey('catalogue-pdf'),
                  label: _busy ? tr('Making it…') : tr('Send as PDF'),
                  icon: Icons.picture_as_pdf_outlined,
                  onPressed:
                      _busy || chosen.isEmpty ? null : () => _sharePdf(chosen),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        key: const ValueKey('catalogue-preview'),
                        label: tr('Preview'),
                        icon: Icons.visibility_outlined,
                        style: AppButtonStyle.secondary,
                        onPressed: _busy || chosen.isEmpty
                            ? null
                            : () => _preview(chosen),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppButton(
                        key: const ValueKey('catalogue-text'),
                        label: tr('Send as text'),
                        icon: Icons.chat_outlined,
                        style: AppButtonStyle.tonal,
                        onPressed: _busy || chosen.isEmpty
                            ? null
                            : () => _shareText(chosen),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

class _PreviewPage extends StatelessWidget {
  final List<Product> products;
  final Shop shop;
  final CatalogueOptions options;

  const _PreviewPage({
    required this.products,
    required this.shop,
    required this.options,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        child: Column(
          children: [
            InventoryHeader(title: tr('Catalogue')),
            Expanded(
              child: PdfPreview(
                build: (_) => CataloguePdf.build(products, shop, options),
                pdfFileName: 'Catalogue.pdf',
                canChangeOrientation: false,
                canChangePageFormat: false,
                canDebug: false,
                scrollViewDecoration: BoxDecoration(color: colors.panel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
