import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/theme_reveal.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../customers/presentation/customers_cubit.dart';
import '../invoices/presentation/invoices_cubit.dart';
import '../product/presentation/bloc/product_bloc.dart';
import '../reminders/reminders.dart';
import '../reminders/reminders_page.dart';
import 'desktop_menu.dart';
import 'desktop_sidebar.dart';
import 'sell/desktop_sell_page.dart';

/// The bar above every page on a computer.
class DesktopTopBar extends StatelessWidget {
  final GoRouter router;
  final String location;
  final FocusNode searchFocus;

  static const height = 64.0;

  const DesktopTopBar({
    super.key,
    required this.router,
    required this.location,
    required this.searchFocus,
  });

  bool get _invoicing => Uri.parse(location).path == '/invoices/new';

  /// Back to selling: to the bill the invoice came from, or a new sale.
  void _backToSale() {
    final matches = router.routerDelegate.currentConfiguration.matches;
    if (matches.length >= 2) {
      final before = matches[matches.length - 2];
      final where = before is ImperativeRouteMatch
          ? before.matches.uri.toString()
          : before.matchedLocation;
      if (isSellingPage(where)) {
        router.pop();
        return;
      }
    }
    router.pushReplacement('/scan');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: [
          if (router.canPop()) ...[
            _BarButton(
              key: const ValueKey('desktop-back'),
              icon: AppIcons.back,
              tooltip: tr('Back'),
              onTap: router.pop,
              boxed: true,
            ),
            const SizedBox(width: 12),
          ],
          // The selling and invoice screens have their own search.
          if (isSellingPage(location) || _invoicing)
            const Spacer()
          else ...[
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: _SearchBox(router: router, focus: searchFocus),
                ),
              ),
            ),
            const SizedBox(width: 16),
          ],
          if ((isSellingPage(location) || _invoicing) &&
              context.read<InvoicesCubit?>() != null) ...[
            _SaleOrInvoice(
              invoice: _invoicing,
              onSale: _backToSale,
              onInvoice: () => openInvoiceFromBill(context, router),
            ),
            const SizedBox(width: 8),
          ],
          const _ThemeSwitch(),
          const SizedBox(width: 8),
          const _LanguageButton(),
          const SizedBox(width: 4),
          _AttentionButton(router: router),
          _BarButton(
            icon: AppIcons.help,
            tooltip: tr('Help & support'),
            onTap: () => router.go('/help'),
          ),
        ],
      ),
    );
  }
}

/// "Sale | Invoice" on the selling screen: Invoice turns the bill into one.
class _SaleOrInvoice extends StatelessWidget {
  /// The invoice page is open (else the selling screen).
  final bool invoice;
  final VoidCallback onSale;
  final VoidCallback onInvoice;

  const _SaleOrInvoice(
      {required this.invoice, required this.onSale, required this.onInvoice});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget option(String key, String label, bool on, VoidCallback? onTap) =>
        Material(
          key: ValueKey(key),
          color: on ? colors.card : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on ? colors.textPrimary : colors.textMuted,
                ),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.stepperBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option('mode-sale', tr('Sale'), !invoice, invoice ? onSale : null),
          option('mode-invoice', tr('Invoice'), invoice,
              invoice ? null : onInvoice),
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  /// Drawn as a bordered box, the size of the search field.
  final bool boxed;

  const _BarButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.boxed = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        type: boxed ? MaterialType.canvas : MaterialType.transparency,
        color: boxed ? colors.card : null,
        shape: boxed
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: colors.border))
            : null,
        clipBehavior: boxed ? Clip.antiAlias : Clip.none,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox.square(
            dimension: boxed ? 42 : 40,
            child: Icon(icon, size: 20, color: colors.textSecondary),
          ),
        ),
      ),
    );
  }
}

/// Light, dark, or as Windows is set.
class _ThemeSwitch extends StatelessWidget {
  const _ThemeSwitch();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final box = HiveDatabase.settingsBox;
    return ValueListenableBuilder(
      valueListenable: box.listenable(keys: ['dark_mode', themeSystemKey]),
      builder: (context, _, __) {
        final system = box.get(themeSystemKey) == true;
        final dark = box.get('dark_mode') == true;
        Widget option(String key, IconData icon, String tip, bool on,
                Future<void> Function(BuildContext) pick) =>
            Builder(
              builder: (context) => Tooltip(
                message: tip,
                child: Material(
                  key: ValueKey('theme-$key'),
                  color: on ? colors.card : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: on ? null : () => pick(context),
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 34,
                      height: 30,
                      child: Icon(icon,
                          size: 16,
                          color: on ? colors.accent : colors.textMuted),
                    ),
                  ),
                ),
              ),
            );
        Future<void> look(BuildContext context, bool toDark) async {
          await box.put(themeSystemKey, false);
          if (!context.mounted) return;
          if (toDark == dark) return;
          await setDarkMode(context, toDark, origin: centreOf(context));
        }

        return Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: colors.stepperBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              option('light', AppIcons.sun, tr('Light'), !system && !dark,
                  (c) => look(c, false)),
              option('dark', AppIcons.moon, tr('Dark'), !system && dark,
                  (c) => look(c, true)),
              option('system', AppIcons.monitor, tr('Same as Windows'), system,
                  (_) => box.put(themeSystemKey, true)),
            ],
          ),
        );
      },
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton();

  /// The language's name in English, under its own name.
  static String _english(AppLanguage l) => switch (l) {
        AppLanguage.en => tr('English'),
        AppLanguage.sw => tr('Swahili'),
      };

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return TopDropdown(
      key: const ValueKey('desktop-language'),
      width: 280,
      button: (open) => Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: colors.stepperBg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.language, size: 16, color: colors.textSecondary),
            const SizedBox(width: 6),
            Text(
              L10n.current.name_,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(AppIcons.down, size: 14, color: colors.textMuted),
          ],
        ),
      ),
      tooltip: tr('Language'),
      panel: (close) => Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final l in AppLanguage.values)
              _DropRow(
                key: ValueKey('language-${l.code}'),
                selected: l == L10n.current,
                onTap: () {
                  close();
                  if (l != L10n.current) L10n.set(l);
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(l.name_,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: l == L10n.current
                                ? colors.accent
                                : colors.textPrimary,
                          )),
                    ),
                    if (_english(l) != l.name_)
                      Text(_english(l),
                          style:
                              TextStyle(fontSize: 13, color: colors.textMuted)),
                    if (l == L10n.current) ...[
                      const SizedBox(width: 10),
                      Icon(AppIcons.check, size: 18, color: colors.accent),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A button in the bar that opens a panel under it, like a menu. The
/// panel closes on a tap outside, on Esc, or when [panel] calls close.
class TopDropdown extends StatefulWidget {
  final Widget Function(bool open) button;
  final Widget Function(VoidCallback close) panel;
  final double width;
  final String tooltip;

  const TopDropdown({
    super.key,
    required this.button,
    required this.panel,
    required this.width,
    required this.tooltip,
  });

  @override
  State<TopDropdown> createState() => _TopDropdownState();
}

class _TopDropdownState extends State<TopDropdown> {
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(0, 8),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shadowColor: WidgetStatePropertyAll(colors.shadow),
        elevation: const WidgetStatePropertyAll(10),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.border),
        )),
      ),
      onOpen: () => setState(() {}),
      onClose: () => setState(() {}),
      menuChildren: [
        SizedBox(width: widget.width, child: widget.panel(_menu.close)),
      ],
      builder: (context, menu, _) => Tooltip(
        message: menu.isOpen ? '' : widget.tooltip,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
            borderRadius: BorderRadius.circular(10),
            child: widget.button(menu.isOpen),
          ),
        ),
      ),
    );
  }
}

/// A row in a [TopDropdown] panel; the chosen one is tinted.
class _DropRow extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final EdgeInsets padding;

  const _DropRow({
    super.key,
    required this.onTap,
    required this.child,
    this.selected = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: selected ? colors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// The bell: how many things need the owner, and a panel listing them by
/// kind. A row opens the page that deals with it.
class _AttentionButton extends StatelessWidget {
  final GoRouter router;

  const _AttentionButton({required this.router});

  static const _kindRoutes = {
    ReminderKind.debts: '/customers',
    ReminderKind.stock: '/products?filter=restock',
    ReminderKind.expiry: '/inventory/expiry',
    ReminderKind.orders: '/inventory/orders',
    ReminderKind.expenses: '/expenses',
  };

  static String _names(List<ReminderItem> items) => items.length <= 2
      ? items.map((i) => i.title).join(', ')
      : tr('{names} and {n} more', {
          'names': items.take(2).map((i) => i.title).join(', '),
          'n': items.length - 2,
        });

  static (String, String) _summary(ReminderKind kind, List<ReminderItem> items) {
    final n = items.length;
    return switch (kind) {
      ReminderKind.debts => (
          trn(n, '{n} customer owes you', '{n} customers owe you'),
          tr('{amount} to collect', {
            'amount': formatTzs(items.fold<double>(
                0, (s, i) => s + (i.account?.balance ?? 0))),
          }),
        ),
      ReminderKind.stock => (
          trn(n, '{n} product needs restocking',
              '{n} products need restocking'),
          _names(items),
        ),
      ReminderKind.expiry => (
          trn(n, '{n} batch expiring', '{n} batches expiring'),
          _names(items),
        ),
      ReminderKind.orders => (
          trn(n, '{n} order is due', '{n} orders are due'),
          _names(items),
        ),
      ReminderKind.expenses => (
          trn(n, '{n} monthly expense to add', '{n} monthly expenses to add'),
          _names(items),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ListenableBuilder(
      listenable: ReminderSettings.changes,
      builder: (context, _) {
        final items = remindersNow(context);
        final groups = [
          for (final kind in ReminderKind.values)
            if (items.where((i) => i.kind == kind).toList()
                case final List<ReminderItem> list when list.isNotEmpty)
              (kind, list),
        ];
        return TopDropdown(
          key: const ValueKey('desktop-bell'),
          width: 400,
          tooltip: tr('Needs attention'),
          button: (open) => SizedBox.square(
            dimension: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(AppIcons.bell,
                    size: 20,
                    color: open ? colors.accent : colors.textSecondary),
                if (items.isNotEmpty)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: _CountBadge(items.length),
                  ),
              ],
            ),
          ),
          panel: (close) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(tr('Needs attention'),
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary)),
                    ),
                    if (items.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 2),
                        decoration: BoxDecoration(
                          color: colors.dangerSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text('${items.length}',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: colors.danger)),
                      ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.divider),
              if (groups.isEmpty)
                Padding(
                  key: const ValueKey('attention-clear'),
                  padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
                  child: Column(
                    children: [
                      Icon(AppIcons.done, size: 28, color: colors.success),
                      const SizedBox(height: 8),
                      Text(tr('All clear'),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary)),
                      const SizedBox(height: 2),
                      Text(tr('Nothing needs you right now.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 13.5, color: colors.textSecondary)),
                    ],
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (kind, list) in groups)
                          _attentionRow(colors, kind, list, close),
                      ],
                    ),
                  ),
                ),
              Divider(height: 1, color: colors.divider),
              TextButton(
                key: const ValueKey('attention-all'),
                onPressed: () {
                  close();
                  router.go('/reminders');
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const RoundedRectangleBorder(),
                ),
                child: Text(tr('See all reminders')),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _attentionRow(PosColors colors, ReminderKind kind,
      List<ReminderItem> list, VoidCallback close) {
    final (title, detail) = _summary(kind, list);
    final urgent = list.any((i) => i.urgent);
    return _DropRow(
      key: ValueKey('attention-${kind.name}'),
      padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
      onTap: () {
        close();
        router.go(list.length == 1 ? list.first.route : _kindRoutes[kind]!);
      },
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: urgent ? colors.dangerSoft : colors.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(kind.icon,
                size: 20, color: urgent ? colors.danger : colors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
                const SizedBox(height: 2),
                Text(detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 13, color: colors.textSecondary)),
              ],
            ),
          ),
          Icon(AppIcons.forward, size: 18, color: colors.textMuted),
        ],
      ),
    );
  }
}

/// The red number on the bell.
class _CountBadge extends StatelessWidget {
  final int count;

  const _CountBadge(this.count);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: colors.danger,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 9 ? '9+' : '$count',
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// One thing the search found.
class _Hit {
  final IconData icon;
  final String title;
  final String kind;
  final String path;

  const _Hit(this.icon, this.title, this.kind, this.path);
}

/// Finds pages, products and customers as you type.
class _SearchBox extends StatefulWidget {
  final GoRouter router;
  final FocusNode focus;

  const _SearchBox({required this.router, required this.focus});

  @override
  State<_SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<_SearchBox> {
  final _text = TextEditingController();
  final _portal = OverlayPortalController();
  final _link = LayerLink();

  /// The box's width, so the list under it matches.
  double _width = 460;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_update);
    _text.addListener(_update);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_update);
    _text.dispose();
    super.dispose();
  }

  void _update() {
    final show = widget.focus.hasFocus && _text.text.trim().isNotEmpty;
    if (show != _portal.isShowing) {
      show ? _portal.show() : _portal.hide();
    }
    setState(() {});
  }

  List<_Hit> _hits() {
    final q = _text.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    bool has(String s) => s.toLowerCase().contains(q);
    final hits = <_Hit>[
      for (final g in desktopMenu())
        for (final l in g.links)
          if (has(l.label) || has(g.label))
            _Hit(g.icon, l.label, tr('Page'), l.path),
    ];
    final products = context.read<ProductBloc>().state.products;
    hits.addAll([
      for (final p in products)
        if (has(p.name) || p.barcode.isNotEmpty && has(p.barcode))
          _Hit(AppIcons.products, p.name, tr('Product'),
              '/products/view/${p.id}'),
    ].take(6));
    final customers = context.read<CustomersCubit>().state.customers;
    hits.addAll([
      for (final c in customers)
        if (has(c.name) || c.phone.isNotEmpty && has(c.phone))
          _Hit(AppIcons.customers, c.name, tr('Customer'),
              '/customers/${c.id}'),
    ].take(5));
    return hits.take(14).toList();
  }

  void _open(_Hit hit) {
    _text.clear();
    widget.focus.unfocus();
    widget.router.go(hit.path);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final hits = _hits();
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) => Positioned(
          width: _width,
          child: CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.bottomLeft,
            offset: const Offset(0, 6),
            child: TextFieldTapRegion(
              child: Material(
                color: colors.card,
                elevation: 8,
                shadowColor: colors.shadow,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: hits.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(tr('Nothing found'),
                              style: TextStyle(color: colors.textMuted)),
                        )
                      : ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(6),
                          children: [
                            for (final h in hits)
                              ListTile(
                                dense: true,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                                leading: Icon(h.icon,
                                    size: 18, color: colors.accent),
                                title: Text(h.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                trailing: Text(h.kind,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: colors.textMuted)),
                                onTap: () => _open(h),
                              ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              _text.clear();
              widget.focus.unfocus();
            },
          },
          child: LayoutBuilder(builder: (context, box) {
            _width = box.maxWidth;
            return TextField(
            key: const ValueKey('desktop-search'),
            controller: _text,
            focusNode: widget.focus,
            onSubmitted: (_) {
              if (hits.isNotEmpty) _open(hits.first);
            },
            style: TextStyle(fontSize: 14, color: colors.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('Search products, customers, pages…'),
              prefixIcon:
                  Icon(AppIcons.search, size: 18, color: colors.textMuted),
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: KeyHint('Ctrl K',
                      color: colors.textSecondary,
                      background: colors.stepperBg),
                ),
              ),
              filled: true,
              fillColor: colors.card,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: colors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: colors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: colors.accent),
              ),
            ),
          );
          }),
        ),
      ),
    );
  }
}
