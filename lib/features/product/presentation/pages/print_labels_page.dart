import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/go_back.dart';
import '../../../../core/utils/on_web.dart';
import '../../../../core/widgets/ui/app_icons.dart';
import '../../../../core/services/label_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/ui/motion.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/barcode_generator.dart';
import '../../../billing/presentation/widgets/quantity_stepper.dart';
import '../../../settings/presentation/bloc/printer_bloc.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/window_parts.dart';
import '../widgets/product_thumb.dart';

part 'print_labels_desktop.dart';

final NumberFormat _money = NumberFormat('#,##0.##');

enum _PdfAction { print, share }

/// Choose products and copies, then print barcode labels on the Bluetooth
/// thermal printer or export them as an A4 PDF (sticker or counter sheet).
class PrintLabelsPage extends StatefulWidget
    implements DesktopLayout {
  /// Products to tick when the page opens (e.g. the one just created).
  final List<String> preselectedIds;

  const PrintLabelsPage({super.key, this.preselectedIds = const []});

  @override
  State<PrintLabelsPage> createState() => _PrintLabelsPageState();
}

class _PrintLabelsPageState extends State<PrintLabelsPage> {
  final _labelService = LabelService();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  /// Selected product id → number of copies.
  final Map<String, int> _copies = {};

  late bool _inStoreOnly;
  String _query = '';
  LabelSheetLayout _layout = LabelSheetLayout.stickers;
  bool _showPrice = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final id in widget.preselectedIds) {
      _copies[id] = 1;
    }
    // Opening from a specific product shows the whole catalog; otherwise
    // start with the products that need labels: those with in-store codes.
    _inStoreOnly = widget.preselectedIds.isEmpty;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) => setState(change);

  /// On a computer: the print dialog, or the PDF opened in the viewer.
  Future<void> _desktopOutput(List<Product> all, {required bool print}) async {
    final requests = _requests(all);
    if (requests.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _labelService.buildPdf(
        requests,
        layout: _layout,
        showPrice: _showPrice,
      );
      if (print) {
        await _labelService.printPdf(bytes);
      } else {
        await _labelService.sharePdf(bytes);
      }
    } catch (e) {
      if (mounted) {
        _showMessage(tr('Could not create the PDF: {e}', {'e': e}),
            success: false);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _labelCount => _copies.values.fold(0, (sum, n) => sum + n);

  List<Product> _visible(List<Product> all) {
    final q = _query.toLowerCase();
    return all
        .where((p) =>
            (!_inStoreOnly || BarcodeGenerator.isInStoreCode(p.barcode)) &&
            (q.isEmpty ||
                p.name.toLowerCase().contains(q) ||
                p.barcode.contains(q)))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  List<LabelRequest> _requests(List<Product> all) => [
        for (final p in all)
          if (_copies.containsKey(p.id))
            LabelRequest(
              name: p.name,
              barcode: p.barcode,
              price: p.price,
              copies: _copies[p.id]!,
            ),
      ];

  void _showMessage(String text, {bool success = true}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(text),
        backgroundColor: success ? AppTheme.successColor : AppTheme.errorColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _setCopies(String id, int n) {
    setState(() {
      if (n <= 0) {
        _copies.remove(id);
      } else {
        _copies[id] = n;
      }
    });
  }

  void _toggleAll(List<Product> visible, bool allSelected) {
    setState(() {
      for (final p in visible) {
        if (allSelected) {
          _copies.remove(p.id);
        } else {
          _copies.putIfAbsent(p.id, () => 1);
        }
      }
    });
  }

  Future<void> _printThermal(List<Product> all) async {
    final requests = _requests(all);
    if (requests.isEmpty) return;
    final mac = context.read<PrinterBloc>().state.connectedMac;

    setState(() => _busy = true);
    final error = await _labelService.printThermal(
      requests,
      showPrice: _showPrice,
      savedPrinterMac: mac,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    _showMessage(
      error ??
          trn(_labelCount, 'Sent {n} label to the printer', 'Sent {n} labels to the printer'),
      success: error == null,
    );
  }

  Future<void> _exportPdf(List<Product> all) async {
    final requests = _requests(all);
    if (requests.isEmpty) return;

    final action = await showModalBottomSheet<_PdfAction>(
    sheetAnimationStyle: Motion.sheet,
      context: context,
      showDragHandle: true,
      backgroundColor: PosColors.of(context).panel,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  trn(_labelCount, '{title} · {n} '
                  'label', '{title} · {n} '
                  'labels', {'title': _layout.title}),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.print_rounded),
                title: Text(tr('Print or save as PDF')),
                onTap: () => Navigator.pop(ctx, _PdfAction.print),
              ),
              ListTile(
                leading: const Icon(Icons.share_rounded),
                title: Text(tr('Share (WhatsApp, email…)')),
                onTap: () => Navigator.pop(ctx, _PdfAction.share),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final bytes = await _labelService.buildPdf(
        requests,
        layout: _layout,
        showPrice: _showPrice,
      );
      if (action == _PdfAction.print) {
        await _labelService.printPdf(bytes);
      } else {
        await _labelService.sharePdf(bytes);
      }
    } catch (e) {
      if (mounted) _showMessage(tr('Could not create the PDF: {e}', {'e': e}), success: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopLabels(this);
    final colors = PosColors.of(context);

    return BlocBuilder<ProductBloc, ProductState>(
      builder: (context, state) {
        final all = state.products;
        final visible = _visible(all);
        final allVisibleSelected = visible.isNotEmpty &&
            visible.every((p) => _copies.containsKey(p.id));
        final inStoreCount =
            all.where((p) => BarcodeGenerator.isInStoreCode(p.barcode)).length;

        return Scaffold(
          backgroundColor: colors.panel,
          appBar: AppBar(
            backgroundColor: colors.panel,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: Icon(AppIcons.back,
              size: 26, color: colors.textPrimary),
              tooltip: tr('Back'),
              onPressed: () => context.goBack('/products'),
            ),
            title: Text(
              tr('Print labels'),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 18,
                color: colors.textPrimary,
              ),
            ),
            centerTitle: true,
            actions: [
              if (visible.isNotEmpty)
                TextButton(
                  onPressed: () => _toggleAll(visible, allVisibleSelected),
                  style: TextButton.styleFrom(foregroundColor: colors.accent),
                  child: Text(
                    allVisibleSelected ? tr('Clear') : tr('Select all'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: _SearchField(
                  colors: colors,
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  onClear: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: _FilterPill(
                        colors: colors,
                        label: tr('In-store codes'),
                        count: inStoreCount,
                        selected: _inStoreOnly,
                        onTap: () => setState(() => _inStoreOnly = true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FilterPill(
                        colors: colors,
                        label: tr('All products'),
                        count: all.length,
                        selected: !_inStoreOnly,
                        onTap: () => setState(() => _inStoreOnly = false),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: visible.isEmpty
                    ? _EmptyState(
                        colors: colors,
                        inStoreOnly: _inStoreOnly && _query.isEmpty,
                        onShowAll: () => setState(() => _inStoreOnly = false),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: visible.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final p = visible[i];
                          return _LabelProductRow(
                            key: ValueKey(p.id),
                            colors: colors,
                            product: p,
                            copies: _copies[p.id] ?? 0,
                            onTap: () => _setCopies(
                                p.id, _copies.containsKey(p.id) ? 0 : 1),
                            onCopiesChanged: (n) => _setCopies(p.id, n),
                          );
                        },
                      ),
              ),
            ],
          ),
          bottomNavigationBar: _OutputPanel(
            colors: colors,
            layout: _layout,
            showPrice: _showPrice,
            busy: _busy,
            productCount: _copies.length,
            labelCount: _labelCount,
            onLayoutChanged: (l) => setState(() {
              _layout = l;
              // Counter sheets are read by the cashier, so prices help;
              // item stickers usually skip them.
              _showPrice = l == LabelSheetLayout.counter;
            }),
            onShowPriceChanged: (v) => setState(() => _showPrice = v),
            onThermal: () => _printThermal(all),
            onPdf: () => _exportPdf(all),
          ),
        );
      },
    );
  }
}

// ── Widgets ─────────────────────────────────────────────────────────────────

class _SearchField extends StatelessWidget {
  final PosColors colors;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _SearchField({
    required this.colors,
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.border),
    );
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(color: colors.textPrimary, fontSize: 15),
      decoration: InputDecoration(
        hintText: tr('Search name or barcode'),
        hintStyle: TextStyle(color: colors.textSecondary),
        prefixIcon: Icon(Icons.search_rounded, color: colors.textSecondary),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.cancel_rounded, size: 20),
                color: colors.textSecondary,
                tooltip: tr('Clear search'),
              ),
        filled: true,
        fillColor: colors.card,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final PosColors colors;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.colors,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.accent : colors.card,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? colors.accent : colors.border),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: selected ? Colors.white : colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.22)
                      : colors.textSecondary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: selected ? Colors.white : colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabelProductRow extends StatelessWidget {
  final PosColors colors;
  final Product product;
  final int copies;
  final VoidCallback onTap;
  final ValueChanged<int> onCopiesChanged;

  const _LabelProductRow({
    super.key,
    required this.colors,
    required this.product,
    required this.copies,
    required this.onTap,
    required this.onCopiesChanged,
  });

  @override
  Widget build(BuildContext context) {
    final selected = copies > 0;

    return Material(
      color: selected ? colors.accent.withValues(alpha: 0.08) : colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color:
              selected ? colors.accent.withValues(alpha: 0.5) : colors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: selected ? colors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected ? colors.accent : colors.textSecondary,
                    width: 1.6,
                  ),
                ),
                child: selected
                    ? const Icon(Icons.check_rounded,
                        size: 18, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      product.barcode,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        letterSpacing: 0.6,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'TZS ${_money.format(product.price)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    QuantityStepper(
                      quantity: copies.toDouble(),
                      colors: colors,
                      onIncrement: () => onCopiesChanged(copies + 1),
                      onDecrement: () => onCopiesChanged(copies - 1),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      copies == 1 ? tr('1 copy') : tr('{copies} copies', {'copies': copies}),
                      style:
                          TextStyle(fontSize: 11, color: colors.textSecondary),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom panel: label format, price option and the two ways to print.
class _OutputPanel extends StatelessWidget {
  final PosColors colors;
  final LabelSheetLayout layout;
  final bool showPrice;
  final bool busy;
  final int productCount;
  final int labelCount;
  final ValueChanged<LabelSheetLayout> onLayoutChanged;
  final ValueChanged<bool> onShowPriceChanged;
  final VoidCallback onThermal;
  final VoidCallback onPdf;

  const _OutputPanel({
    required this.colors,
    required this.layout,
    required this.showPrice,
    required this.busy,
    required this.productCount,
    required this.labelCount,
    required this.onLayoutChanged,
    required this.onShowPriceChanged,
    required this.onThermal,
    required this.onPdf,
  });

  @override
  Widget build(BuildContext context) {
    final ready = !busy && labelCount > 0;

    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border)),
        boxShadow: colors.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                  blurRadius: 16,
                  offset: const Offset(0, -4),
                ),
              ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  for (final l in LabelSheetLayout.values) ...[
                    if (l != LabelSheetLayout.values.first)
                      const SizedBox(width: 10),
                    Expanded(
                      child: _LayoutOption(
                        colors: colors,
                        layout: l,
                        selected: l == layout,
                        onTap: () => onLayoutChanged(l),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Show price on label'),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (showPrice)
                          Text(
                            tr('Reprint labels when prices change'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11.5, color: colors.textSecondary),
                          ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: showPrice,
                    onChanged: onShowPriceChanged,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  if (!onComputer) ...[
                    SizedBox(
                      height: 52,
                      child: OutlinedButton.icon(
                        onPressed: ready ? onThermal : null,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.accent,
                          side: BorderSide(
                            color: ready
                                ? colors.accent.withValues(alpha: 0.5)
                                : colors.border,
                            width: 1.4,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.print_rounded, size: 20),
                        label: Text(tr('Thermal'),
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: ready ? onPdf : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryColor,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              colors.textSecondary.withValues(alpha: 0.15),
                          disabledForegroundColor:
                              colors.textSecondary.withValues(alpha: 0.7),
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.picture_as_pdf_rounded,
                                size: 20),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            labelCount == 0
                                ? tr('Select products')
                                : trn(labelCount, 'PDF · {n} '
                                    'label', 'PDF · {n} '
                                    'labels'),
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (labelCount > 0) ...[
                const SizedBox(height: 8),
                Text(
                  '${trn(productCount, '{n} product', '{n} products')} · '
                  '${trn(_pages(labelCount), '{n} A4 page for PDF', '{n} A4 pages for PDF')}',
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  int _pages(int labels) {
    final perPage = layout.columns * layout.rows;
    return (labels + perPage - 1) ~/ perPage;
  }
}

class _LayoutOption extends StatelessWidget {
  final PosColors colors;
  final LabelSheetLayout layout;
  final bool selected;
  final VoidCallback onTap;

  const _LayoutOption({
    required this.colors,
    required this.layout,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isStickers = layout == LabelSheetLayout.stickers;
    return Material(
      color: selected ? colors.accent.withValues(alpha: 0.10) : colors.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? colors.accent : colors.border,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          child: Row(
            children: [
              Icon(
                isStickers
                    ? Icons.grid_view_rounded
                    : Icons.view_agenda_rounded,
                size: 20,
                color: selected ? colors.accent : colors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isStickers ? tr('Stickers') : tr('Counter sheet'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      tr('{rows} per A4 page', {'rows': layout.columns * layout.rows}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final PosColors colors;
  final bool inStoreOnly;
  final VoidCallback onShowAll;

  const _EmptyState({
    required this.colors,
    required this.inStoreOnly,
    required this.onShowAll,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child:
                  Icon(Icons.qr_code_2_rounded, size: 34, color: colors.accent),
            ),
            const SizedBox(height: 14),
            Text(
              inStoreOnly
                  ? tr('No in-store codes yet')
                  : tr('No products match your search'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: colors.textPrimary,
              ),
            ),
            if (inStoreOnly) ...[
              const SizedBox(height: 6),
              Text(
                tr('When adding a product without a barcode, tap "Generate" '
                'to create one.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: onShowAll,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.accent,
                  side: BorderSide(color: colors.accent.withValues(alpha: 0.4)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(tr('Show all products')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
