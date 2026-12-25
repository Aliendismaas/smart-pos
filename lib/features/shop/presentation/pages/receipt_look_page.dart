import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/data/hive_database.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/services/receipt_doc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../billing/presentation/bloc/billing_bloc.dart';
import '../../domain/entities/shop.dart';
import '../bloc/shop_bloc.dart';
import '../widgets/shop_fields.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';

part 'receipt_look_desktop.dart';

/// How receipts look, with a live preview: the layout, which parts show,
/// the message at the bottom and this phone's paper size.
/// Route: /shop/receipt.
class ReceiptLookPage extends StatefulWidget implements DesktopLayout {
  const ReceiptLookPage({super.key});

  @override
  State<ReceiptLookPage> createState() => _ReceiptLookPageState();
}

class _ReceiptLookPageState extends State<ReceiptLookPage> {
  final _footer = TextEditingController();
  Shop? _saved;
  ReceiptLayout _layout = ReceiptLayout.classic;
  Set<String> _hidden = {};
  ReceiptPaper _paper = ReceiptPaper.mm58;

  @override
  void initState() {
    super.initState();
    _paper = ReceiptPaper.parse(
        HiveDatabase.settingsBox.get(ReceiptPaper.settingKey));
    final state = context.read<ShopBloc>().state;
    if (state is ShopLoaded) {
      _fill(state.shop);
    } else {
      context.read<ShopBloc>().add(LoadShopEvent());
    }
  }

  void _fill(Shop shop) {
    _saved = shop;
    _layout = ReceiptLayout.of(shop);
    _hidden = {...shop.receiptHidden};
    _footer.text = shop.footerText;
  }

  @override
  void dispose() {
    _footer.dispose();
    super.dispose();
  }

  /// The shop with the choices made here.
  Shop get _shop => (_saved ?? const Shop()).copyWith(
        receiptLayout: _layout.name,
        receiptHidden: _hidden.toList(),
        footerText: _footer.text.trim(),
      );

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _leave() => context.canPop() ? context.pop() : context.go('/manage');

  /// Paper belongs to the printer, so it is saved as soon as it's picked.
  void _pickPaper(ReceiptPaper paper) {
    setState(() => _paper = paper);
    HiveDatabase.settingsBox.put(ReceiptPaper.settingKey, paper.mm);
  }

  void _toggle(ReceiptPart part) => setState(() {
        if (!_hidden.remove(part.name)) _hidden.add(part.name);
      });

  void _save() {
    context.read<ShopBloc>().add(UpdateShopEvent(_shop));
    _snack(tr('Receipt look saved'));
    // On a computer the page stays open; the side menu leads on.
    if (context.canPop() || !DesktopScope.of(context)) _leave();
  }

  void _testPrint() => context
      .read<BillingBloc>()
      .add(ReprintReceiptEvent(shop: _shop, sale: ReceiptDoc.sampleSale()));

  Widget _choice({
    required String key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = PosColors.of(context);
    return ChoiceChip(
      key: ValueKey(key),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppTheme.primaryColor,
      showCheckmark: false,
      labelStyle: TextStyle(
        fontWeight: FontWeight.w600,
        color: selected ? Colors.white : colors.textPrimary,
      ),
    );
  }


  /// The layout chips and what the picked one is like.
  List<Widget> _layoutPart(TextStyle hint) => [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final l in ReceiptLayout.values)
                          _choice(
                            key: 'layout-${l.name}',
                            label: l.label,
                            selected: _layout == l,
                            onTap: () => setState(() => _layout = l),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(_layout.description, style: hint),
                    const SizedBox(height: AppSpacing.md),
      ];

  /// What shows on receipts, and the message at the bottom.
  List<Widget> _showPart() => [
                    SectionTitle(tr('Show on receipts')),
                    MenuGroup(children: [
                      for (final p in ReceiptPart.values)
                        MenuTile(
                          icon: switch (p) {
                            ReceiptPart.contact => Icons.place_outlined,
                            ReceiptPart.customer =>
                              Icons.person_outline_rounded,
                            ReceiptPart.servedBy => Icons.badge_outlined,
                            ReceiptPart.lipa => Icons.phone_android_rounded,
                          },
                          title: p.label,
                          showChevron: false,
                          onTap: () => _toggle(p),
                          trailing: Switch(
                            key: ValueKey('show-${p.name}'),
                            value: !_hidden.contains(p.name),
                            onChanged: (_) => _toggle(p),
                            activeThumbColor: Colors.white,
                            activeTrackColor: AppTheme.primaryColor,
                          ),
                        ),
                    ]),
                    SectionTitle(tr('Receipt message')),
                    TextField(
                      key: const ValueKey('receipt-footer'),
                      controller: _footer,
                      maxLines: 2,
                      inputFormatters: [LengthLimitingTextInputFormatter(150)],
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                      decoration: shopField(
                          context,
                          tr('Bottom of the receipt'),
                          tr('e.g. Asante, karibu tena!')),
                    ),
      ];

  /// Paper width and a test print.
  List<Widget> _paperPart(TextStyle hint) => [
                    SectionTitle(tr('Printer paper')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in ReceiptPaper.values)
                          _choice(
                            key: 'paper-${p.mm}',
                            label: '${p.mm} mm',
                            selected: _paper == p,
                            onTap: () => _pickPaper(p),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(tr('For the printer this phone uses.'), style: hint),
                    const SizedBox(height: AppSpacing.md),
                    BlocBuilder<BillingBloc, BillingState>(
                      buildWhen: (a, b) => a.isPrinting != b.isPrinting,
                      builder: (context, state) => AppButton(
                        key: const ValueKey('test-print'),
                        label: state.isPrinting
                            ? tr('Printing…')
                            : tr('Print a test receipt'),
                        icon: Icons.print_outlined,
                        style: AppButtonStyle.secondary,
                        onPressed: state.isPrinting ? null : _testPrint,
                      ),
                    ),
      ];

  void _set(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopReceiptLook(this);
    final colors = PosColors.of(context);
    final hint = TextStyle(fontSize: 14, color: colors.textSecondary);
    return MultiBlocListener(
      listeners: [
        BlocListener<ShopBloc, ShopState>(
          listenWhen: (_, s) => s is ShopLoaded && _saved == null,
          listener: (_, s) => setState(() => _fill((s as ShopLoaded).shop)),
        ),
        BlocListener<BillingBloc, BillingState>(
          listenWhen: (p, c) =>
              (c.printSuccess && !p.printSuccess) ||
              (c.error != null && c.error != p.error),
          listener: (_, s) => s.error != null
              ? _snack(s.error!, error: true)
              : _snack(tr('Receipt sent to the printer')),
        ),
      ],
      child: Scaffold(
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
              child: AppButton(
                label: tr('Save changes'),
                icon: Icons.check_rounded,
                onPressed: _saved == null ? null : _save,
              ),
            ),
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: tr('Back'),
                      onPressed: _leave,
                      icon: Icon(AppIcons.back,
                          size: 26, color: colors.textPrimary),
                    ),
                    Expanded(
                      child: Text(
                        tr('Receipt look'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppSize.pageTitle,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                  children: [
                    ..._layoutPart(hint),
                    ReceiptPreview(
                        doc: ReceiptDoc.sample(_shop), width: _paper.chars),
                    ..._showPart(),
                    ..._paperPart(hint),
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

/// [doc] drawn line by line as the till roll prints it.
class ReceiptPreview extends StatelessWidget {
  final ReceiptDoc doc;

  /// Characters on one line of the paper.
  final int width;

  const ReceiptPreview({super.key, required this.doc, required this.width});

  /// Width of one character, before scaling.
  static const _char = 8.0;
  static const _ink = Color(0xFF1F2937);

  static TextStyle _style(PrintLine l) => TextStyle(
        fontSize: l.large ? 24 : 13,
        height: 1.35,
        fontWeight: l.strong ? FontWeight.w700 : FontWeight.w400,
        color: _ink,
      );

  Widget _line(PrintLine l) {
    if (l.isRule) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Divider(height: 1, color: _ink),
      );
    }
    final right = l.right;
    if (right != null) {
      return Row(
        children: [
          Expanded(
            child: Text(l.left,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(l)),
          ),
          Text(right, maxLines: 1, style: _style(l)),
        ],
      );
    }
    return Align(
      alignment: l.center ? Alignment.center : Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(l.left, maxLines: 1, softWrap: false, style: _style(l)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      // Paper keeps its size whatever the phone's text size.
      child: MediaQuery.withNoTextScaling(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            key: const ValueKey('receipt-preview'),
            width: width * _char + 32,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 12,
                    offset: Offset(0, 4)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final l in receiptPrintLines(doc, width)) _line(l),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
