part of 'invoice_editor_page.dart';

/// The invoice editor on a computer: the details in cards on the left, the
/// page as it will print on the right, and Review & save under it.
class _DesktopEditor extends StatefulWidget {
  final _InvoiceEditorPageState editor;
  final Shop shop;

  const _DesktopEditor({required this.editor, required this.shop});

  @override
  State<_DesktopEditor> createState() => _DesktopEditorState();
}

class _DesktopEditorState extends State<_DesktopEditor> {
  final _find = TextEditingController();
  final _findFocus = FocusNode(debugLabel: 'invoice find');
  final _discount = TextEditingController();
  final _paidNow = TextEditingController();
  bool _datesOpen = false;
  late bool _adjustOpen = _draft.discount > 0;
  bool _payOpen = false;

  _InvoiceEditorPageState get _e => widget.editor;
  Invoice get _draft => _e._draft;

  static final _day = DateFormat('d MMM y');

  @override
  void initState() {
    super.initState();
    if (_draft.discount > 0) _discount.text = _plain(_draft.discount);
  }

  @override
  void dispose() {
    _find.dispose();
    _findFocus.dispose();
    _discount.dispose();
    _paidNow.dispose();
    super.dispose();
  }

  static String _plain(double v) => NumberFormat('0.##').format(v);

  /// The draft as it will be saved: number and kind included.
  Invoice get _preview => _draft.copyWith(
        kind: _e._args.convert ? InvoiceKind.invoice : null,
        number: _e._number,
      );

  /// What the page shows as paid, from "Mark as".
  double get _paidOnPage {
    if (_e._asEstimate || _e._locked) return 0;
    return switch (_e._paidAs) {
      InvoicePaidAs.paid => _draft.total,
      InvoicePaidAs.partly => _e._amountPaid,
      InvoicePaidAs.unpaid => 0,
    };
  }

  // ── Items ──────────────────────────────────────────────────────────────

  List<Product> _matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final products = context.read<ProductBloc>().state.products;
    final found = [
      for (final p in products)
        if (p.name.toLowerCase().contains(q) || p.barcode.contains(q)) p,
    ]..sort((a, b) {
        final aStarts = a.name.toLowerCase().startsWith(q);
        final bStarts = b.name.toLowerCase().startsWith(q);
        if (aStarts != bStarts) return aStarts ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return found.take(6).toList();
  }

  void _add(Product product) {
    _e._addProductLine(product);
    _find.clear();
    _findFocus.requestFocus();
  }

  /// Enter: the product with that barcode (a scan), or the first found.
  void _submitFind(String text) {
    final q = text.trim();
    if (q.isEmpty) return;
    final products = context.read<ProductBloc>().state.products;
    final byCode = products.where((p) => p.barcode == q).firstOrNull;
    final pick = byCode ?? _matches(q).firstOrNull;
    if (pick != null) {
      _add(pick);
    } else {
      _findFocus.requestFocus();
    }
  }

  void _setQuantity(int index, double quantity) {
    final lines = [..._draft.lines];
    if (quantity <= 0) {
      lines.removeAt(index);
    } else {
      lines[index] = lines[index].copyWith(quantity: roundQty(quantity));
    }
    _e._set(_draft.copyWith(lines: lines));
  }

  void _setDiscount(String text) {
    final value = double.tryParse(text) ?? 0;
    _e._set(_draft.copyWith(
        discount: value.clamp(0, _draft.subtotal).toDouble()));
  }

  // ── Look and saving ────────────────────────────────────────────────────

  Future<void> _pickTemplate() async {
    final result = await showDialog<(InvoiceTemplate, int)>(
      context: context,
      builder: (_) => _TemplateDialog(
          invoice: _preview, shop: widget.shop, paid: _paidOnPage),
    );
    if (result == null) return;
    await InvoiceDefaults.saveLook(result.$1, result.$2);
    _e._set(_draft.copyWith(template: result.$1, color: result.$2));
  }

  Future<void> _review() async {
    if (_e._saving) return;
    final problem = _e._problem();
    if (problem != null) {
      _e._snack(problem, error: true);
      return;
    }
    final save = await showDialog<bool>(
      context: context,
      builder: (_) => _ReviewDialog(
        invoice: _preview,
        shop: widget.shop,
        paid: _paidOnPage,
        note: _e._asEstimate || _e._locked ? null : _payNote(),
      ),
    );
    if (save == true && mounted) await _e._save();
  }

  String _payNote() {
    final total = _draft.total;
    final hasCustomer = _draft.customerId != null;
    return switch (_e._paidAs) {
      InvoicePaidAs.unpaid => hasCustomer
          ? tr(
              '{amount} goes on '
              '{customerName}\'s account until paid.',
              {'amount': formatTzs(total), 'customerName': _draft.customerName})
          : tr('Choose who the invoice is for first.'),
      InvoicePaidAs.partly => hasCustomer
          ? tr(
              'The rest, {amount}, '
              'goes on {customerName}\'s account.',
              {
                'amount': formatTzs(
                    (total - _e._amountPaid).clamp(0, total).toDouble()),
                'customerName': _draft.customerName
              })
          : tr('Choose who the invoice is for first.'),
      InvoicePaidAs.paid => tr('Recorded as a sale paid in full.'),
    };
  }

  // ── Layout ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final locked = _e._locked;
    final estimate = _e._asEstimate;
    final cards = <Widget>[
      _numberCard(colors),
      _templateCard(colors),
      _billCard(colors),
      _itemsCard(colors),
      _totalCard(colors),
      if (!estimate && !locked) _paymentCard(colors),
      _Card(
        child: _CardRow(
          key: const ValueKey('invoice-notes'),
          icon: AppIcons.note,
          title: tr('Terms or notes'),
          subtitle: _draft.notes.isEmpty ? tr('Optional') : _draft.notes,
          onTap: _e._editNotes,
        ),
      ),
      if (estimate)
        Text(
          tr('An estimate sells nothing and leaves stock as it '
              'is. Turn it into an invoice when the customer '
              'agrees.'),
          style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
        ),
    ];

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f1): _findFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            _review,
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // A handful of cards: built together, not lazily.
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 24, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: cards,
                ),
              ),
            ),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                      Colors.black.withValues(alpha: dark ? 0.28 : 0.045),
                      colors.panel),
                  border: Border(left: BorderSide(color: colors.border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(32, 32, 32, 32),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: InvoicePaper(
                              key: const ValueKey('invoice-paper'),
                              invoice: _preview,
                              shop: widget.shop,
                              paid: _paidOnPage,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(28, 16, 28, 20),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: colors.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                formatTzs(_draft.total),
                                key: const ValueKey('invoice-total'),
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _ReviewButton(
                            saving: _e._saving,
                            onTap: _draft.lines.isEmpty || _e._saving
                                ? null
                                : _review,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numberCard(PosColors colors) {
    final due = _draft.dueDate;
    final estimate = _e._asEstimate;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const ValueKey('invoice-number'),
            onTap: () => setState(() => _datesOpen = !_datesOpen),
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 18, 20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _e._number,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            _day.format(_draft.date),
                            if (due != null)
                              '${estimate ? tr('Valid until') : tr('Due by')} '
                                  '${_day.format(due)}',
                          ].join(' · '),
                          style: TextStyle(
                              fontSize: 14.5, color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  StatusTag(
                    label: estimate ? tr('Estimate') : tr('Invoice'),
                    color: colors.accent,
                    background: colors.accentSoft,
                  ),
                  const SizedBox(width: 8),
                  Icon(
                      _datesOpen ? AppIcons.up : AppIcons.forward,
                      size: 20,
                      color: colors.textSecondary),
                ],
              ),
            ),
          ),
          if (_datesOpen) ...[
            Divider(height: 1, color: colors.divider),
            if (!_e._locked)
              _ValueRow(
                key: const ValueKey('invoice-date'),
                label: tr('Date'),
                value: _day.format(_draft.date),
                onTap: () => _e._pickDate(due: false),
              ),
            _ValueRow(
              key: const ValueKey('invoice-due'),
              label: estimate ? tr('Valid until') : tr('Due by'),
              value: due == null ? tr('No date') : _day.format(due),
              onTap: () => _e._pickDate(due: true),
              onClear: due == null
                  ? null
                  : () => _e._set(_draft.copyWith(clearDueDate: true)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _templateCard(PosColors colors) => _Card(
        child: _CardRow(
          key: const ValueKey('invoice-templates'),
          icon: AppIcons.template,
          title: tr('Templates'),
          subtitle: _draft.template.label,
          onTap: _pickTemplate,
          trailing: Container(
            width: 62,
            decoration: BoxDecoration(
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(4),
            ),
            child: InvoicePaper(
                invoice: _preview,
                shop: widget.shop,
                paid: _paidOnPage,
                shadow: false),
          ),
        ),
      );

  Widget _billCard(PosColors colors) {
    final hasCustomer = _draft.customerId != null;
    final canShop = StaffSession.instance.can(Permission.manageShop);
    final name = widget.shop.name.trim();
    return _Card(
      child: Column(
        children: [
          _CardRow(
            key: const ValueKey('bill-from'),
            icon: AppIcons.building,
            title: tr('Bill from'),
            subtitle: name.isEmpty ? tr('Add your shop details') : name,
            onTap: canShop ? () => context.push('/shop') : null,
          ),
          Divider(height: 1, color: colors.divider),
          _CardRow(
            key: const ValueKey('bill-to'),
            icon: AppIcons.customers,
            iconColor: colors.warning,
            iconBackground: colors.warningSoft,
            title: tr('Bill to'),
            subtitle: hasCustomer
                ? [
                    _draft.customerName,
                    if (_draft.customerPhone.isNotEmpty) _draft.customerPhone,
                  ].join(' · ')
                : tr('Choose a customer'),
            onTap: _e._locked ? null : _e._pickCustomer,
            trailing: _e._locked
                ? const SizedBox.shrink()
                : _RoundAdd(
                    icon: hasCustomer ? AppIcons.edit : AppIcons.add,
                    onTap: _e._pickCustomer,
                  ),
          ),
          if (hasCustomer || _draft.billToAddress.isNotEmpty) ...[
            Divider(height: 1, color: colors.divider),
            _CardRow(
              key: const ValueKey('bill-address'),
              icon: AppIcons.places,
              title: tr('Address'),
              subtitle: _draft.billToAddress.isEmpty
                  ? tr('Optional')
                  : _draft.billToAddress,
              onTap: _e._editAddress,
            ),
          ],
        ],
      ),
    );
  }

  Widget _itemsCard(PosColors colors) {
    final locked = _e._locked;
    final lines = _draft.lines;
    return _Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _IconChip(
                  icon: AppIcons.receipt,
                  color: colors.success,
                  background: colors.successSoft,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Items'), style: _titleStyle(colors)),
                      Text(
                        trn(lines.length, '{n} item', '{n} items'),
                        style: _subtitleStyle(colors),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (!locked) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('add-custom-line'),
                  onPressed: _e._addCustom,
                  icon: const Icon(AppIcons.add, size: 18),
                  label: Text(tr('Add a line not in your catalogue'),
                      overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('invoice-find'),
                controller: _find,
                focusNode: _findFocus,
                autofocus: true,
                onSubmitted: _submitFind,
                onEditingComplete: () {},
                style: TextStyle(fontSize: 15, color: colors.textPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.stepperBg,
                  hintText: tr('Scan a barcode or search products'),
                  hintStyle: TextStyle(color: colors.textMuted),
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  prefixIcon:
                      Icon(AppIcons.search, size: 20, color: colors.textMuted),
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KeyHint('F1',
                            color: colors.textSecondary,
                            background: colors.card),
                      ],
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.accent, width: 1.5),
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: _find,
                builder: (context, _) {
                  final found = _matches(_find.text);
                  if (_find.text.trim().isEmpty) return const SizedBox();
                  return Container(
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(
                      color: colors.panel,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.border),
                    ),
                    child: found.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(tr('Nothing found'),
                                style: _subtitleStyle(colors)),
                          )
                        : Column(
                            children: [
                              for (final p in found)
                                InkWell(
                                  key: ValueKey('invoice-found-${p.id}'),
                                  onTap: () => _add(p),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(p.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.textPrimary)),
                                        ),
                                        Text(formatTzs(p.price),
                                            style: _subtitleStyle(colors)),
                                        const SizedBox(width: 10),
                                        Icon(AppIcons.add,
                                            size: 18, color: colors.accent),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  );
                },
              ),
            ],
            const SizedBox(height: 8),
            if (lines.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(tr('No items yet.'), style: _subtitleStyle(colors)),
              ),
            for (var i = 0; i < lines.length; i++)
              _ItemRow(
                key: ValueKey('invoice-line-$i'),
                index: i,
                line: lines[i],
                locked: locked,
                onEdit: () => _e._editLine(i),
                onQuantity: (q) => _setQuantity(i, q),
              ),
            Divider(height: 24, color: colors.divider),
            _Sum(tr('Subtotal'), formatTzs(_draft.subtotal)),
          ],
        ),
      ),
    );
  }

  Widget _totalCard(PosColors colors) {
    final locked = _e._locked;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!locked) ...[
            _CardRow(
              key: const ValueKey('invoice-adjust'),
              icon: AppIcons.adjust,
              title: tr('Adjustment'),
              subtitle: _draft.discount > 0
                  ? '${tr('Discount')} − ${formatTzs(_draft.discount)}'
                  : tr('Add a discount or a charge'),
              onTap: () => setState(() => _adjustOpen = !_adjustOpen),
              trailing: Icon(AppIcons.switchBusiness,
                  size: 20, color: colors.textSecondary),
            ),
            if (_adjustOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(tr('Discount'),
                              style: TextStyle(
                                  fontSize: 15, color: colors.textPrimary)),
                        ),
                        SizedBox(
                          width: 200,
                          child: _MoneyField(
                            key: const ValueKey('invoice-discount'),
                            controller: _discount,
                            onChanged: _setDiscount,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _e._addCustom,
                        icon: const Icon(AppIcons.add, size: 18),
                        label: Text(tr('Delivery or other charge')),
                      ),
                    ),
                  ],
                ),
              ),
            Divider(height: 1, color: colors.divider),
          ] else if (_draft.discount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
              child: _Sum(tr('Discount'), '− ${formatTzs(_draft.discount)}'),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
            child: _Sum(tr('Total'), formatTzs(_draft.total), strong: true),
          ),
        ],
      ),
    );
  }

  Widget _paymentCard(PosColors colors) {
    final paidAs = _e._paidAs;
    final (label, ink, back) = switch (paidAs) {
      InvoicePaidAs.paid => (tr('Paid'), colors.success, colors.successSoft),
      InvoicePaidAs.partly => (
          tr('Part paid'),
          colors.accent,
          colors.accentSoft
        ),
      InvoicePaidAs.unpaid => (
          tr('Unpaid'),
          colors.warning,
          colors.warningSoft
        ),
    };
    final method = invoicePayMethods
            .where((m) => m.$1 == _e._method)
            .map((m) => tr(m.$2))
            .firstOrNull ??
        _e._method;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardRow(
            key: const ValueKey('invoice-payment'),
            icon: AppIcons.cash,
            title: tr('Payment method'),
            onTap: () => setState(() => _payOpen = !_payOpen),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StatusTag(label: label, color: ink, background: back),
                if (paidAs != InvoicePaidAs.unpaid) ...[
                  const SizedBox(width: 10),
                  Text(method,
                      style: TextStyle(
                          fontSize: 14.5, color: colors.textSecondary)),
                ],
                const SizedBox(width: 6),
                Icon(_payOpen ? AppIcons.up : AppIcons.forward,
                    size: 20, color: colors.textSecondary),
              ],
            ),
          ),
          if (_payOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PillToggle<InvoicePaidAs>(
                    trackColor: colors.stepperBg,
                    options: [
                      PillOption(InvoicePaidAs.unpaid, tr('Unpaid')),
                      PillOption(InvoicePaidAs.partly, tr('Part paid')),
                      PillOption(InvoicePaidAs.paid, tr('Paid')),
                    ],
                    value: paidAs,
                    onChanged: (v) => _e._update(() => _e._paidAs = v),
                  ),
                  if (paidAs == InvoicePaidAs.partly) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(tr('Paid now'),
                              style: TextStyle(
                                  fontSize: 15, color: colors.textPrimary)),
                        ),
                        SizedBox(
                          width: 200,
                          child: _MoneyField(
                            key: const ValueKey('invoice-paid-now'),
                            controller: _paidNow,
                            onChanged: (v) => _e._update(() =>
                                _e._amountPaid = double.tryParse(v) ?? 0),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (paidAs != InvoicePaidAs.unpaid) ...[
                    const SizedBox(height: 12),
                    PayMethodChips(
                      selected: _e._method,
                      onChanged: (m) => _e._update(() => _e._method = m),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(_payNote(),
                      style: TextStyle(
                          fontSize: 13.5, color: colors.textSecondary)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

TextStyle _titleStyle(PosColors colors) => TextStyle(
    fontSize: 16.5, fontWeight: FontWeight.w600, color: colors.textPrimary);

TextStyle _subtitleStyle(PosColors colors) =>
    TextStyle(fontSize: 14, color: colors.textSecondary);

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _IconChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color background;

  const _IconChip(
      {required this.icon, required this.color, required this.background});

  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(color: background, shape: BoxShape.circle),
        child: Icon(icon, size: 22, color: color),
      );
}

/// Icon, title and what is set, with a chevron (or [trailing]).
class _CardRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final Color? iconBackground;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _CardRow({
    super.key,
    required this.icon,
    this.iconColor,
    this.iconBackground,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 18, 16),
        child: Row(
          children: [
            _IconChip(
              icon: icon,
              color: iconColor ?? colors.accent,
              background: iconBackground ?? colors.accentSoft,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _titleStyle(colors)),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _subtitleStyle(colors),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            trailing ??
                (onTap == null
                    ? const SizedBox.shrink()
                    : Icon(AppIcons.forward,
                        size: 20, color: colors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _ValueRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(fontSize: 15, color: colors.textSecondary)),
            ),
            Text(value,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
            const SizedBox(width: 6),
            if (onClear != null)
              IconButton(
                tooltip: tr('No date'),
                visualDensity: VisualDensity.compact,
                onPressed: onClear,
                icon: Icon(AppIcons.close,
                    size: 16, color: colors.textSecondary),
              )
            else
              Icon(AppIcons.calendar, size: 18, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _RoundAdd extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _RoundAdd({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.accent,
      shape: const CircleBorder(),
      child: InkWell(
        key: const ValueKey('bill-to-pick'),
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: 40,
          child: Icon(icon, size: 19, color: Colors.white),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  final int index;
  final InvoiceLine line;
  final bool locked;
  final VoidCallback onEdit;
  final ValueChanged<double> onQuantity;

  const _ItemRow({
    super.key,
    required this.index,
    required this.line,
    required this.locked,
    required this.onEdit,
    required this.onQuantity,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget step(IconData icon, String tip, VoidCallback? onTap) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: Icon(icon, size: 16),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text('${index + 1}',
                style: TextStyle(fontSize: 13, color: colors.textMuted)),
          ),
          Expanded(
            child: InkWell(
              onTap: locked ? null : onEdit,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                  Text(
                    line.unit.trim().isEmpty || line.unit == 'Piece'
                        ? tr('{amount} each', {'amount': formatTzs(line.price)})
                        : '${formatTzs(line.price)} / ${unitLabel(line.unit)}',
                    style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ),
          if (locked)
            Text('× ${formatQty(line.quantity)}',
                style: TextStyle(fontSize: 14, color: colors.textSecondary))
          else
            Container(
              decoration: BoxDecoration(
                color: colors.stepperBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  step(AppIcons.minus, tr('One less'),
                      line.quantity > 1 ? () => onQuantity(line.quantity - 1) : null),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 28),
                    child: Text(formatQty(line.quantity),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                  ),
                  step(AppIcons.add, tr('One more'),
                      () => onQuantity(line.quantity + 1)),
                ],
              ),
            ),
          SizedBox(
            width: 118,
            child: Text(formatTzs(line.total),
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          if (!locked)
            IconButton(
              tooltip: tr('Remove item'),
              visualDensity: VisualDensity.compact,
              onPressed: () => onQuantity(0),
              icon: Icon(AppIcons.close, size: 16, color: colors.textMuted),
            ),
        ],
      ),
    );
  }
}

class _Sum extends StatelessWidget {
  final String label;
  final String value;
  final bool strong;

  const _Sum(this.label, this.value, {this.strong = false});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = TextStyle(
      fontSize: strong ? 19 : 16.5,
      fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
      color: colors.textPrimary,
    );
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(value, style: style),
      ],
    );
  }
}

class _MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _MoneyField({super.key, required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textAlign: TextAlign.right,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      style: TextStyle(
          fontSize: 15, fontWeight: FontWeight.w600, color: colors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: colors.stepperBg,
        hintText: '0',
        prefixText: 'TZS  ',
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
      ),
    );
  }
}

class _ReviewButton extends StatelessWidget {
  final bool saving;
  final VoidCallback? onTap;

  const _ReviewButton({required this.saving, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final on = onTap != null;
    return Material(
      key: const ValueKey('invoice-review'),
      color: on ? colors.accent : colors.stepperBg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 56,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                saving ? tr('Saving…') : tr('Review & save'),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: on ? Colors.white : colors.textMuted,
                ),
              ),
              const SizedBox(width: 10),
              KeyHint('Ctrl ↵',
                  color: on ? Colors.white : colors.textMuted,
                  background:
                      on ? Colors.white.withValues(alpha: 0.18) : colors.card),
            ],
          ),
        ),
      ),
    );
  }
}

/// The look of the PDF: a colour and a template, with the page beside them.
class _TemplateDialog extends StatefulWidget {
  final Invoice invoice;
  final Shop shop;
  final double paid;

  const _TemplateDialog(
      {required this.invoice, required this.shop, required this.paid});

  @override
  State<_TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<_TemplateDialog> {
  late InvoiceTemplate _template = widget.invoice.template;
  late int _color = widget.invoice.color;

  Invoice get _look =>
      widget.invoice.copyWith(template: _template, color: _color);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(32),
      backgroundColor: colors.panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: (size.width - 64).clamp(0, 1060).toDouble(),
        height: (size.height - 64).clamp(0, 720).toDouble(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 420,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Templates'),
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                    const SizedBox(height: 20),
                    Text(tr('Colour'),
                        style: TextStyle(
                            fontSize: 15, color: colors.textSecondary)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final c in invoiceColors)
                          Tooltip(
                            message: '#${c.toRadixString(16).substring(2).toUpperCase()}',
                            child: InkWell(
                              key: ValueKey('look-colour-$c'),
                              onTap: () => setState(() => _color = c),
                              customBorder: const CircleBorder(),
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: Color(c),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: c == _color
                                        ? colors.textPrimary
                                        : Colors.transparent,
                                    width: 2.5,
                                  ),
                                ),
                                child: c == _color
                                    ? const Icon(AppIcons.check,
                                        size: 16, color: Colors.white)
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Expanded(
                      child: GridView.count(
                        crossAxisCount: 3,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 0.58,
                        children: [
                          for (final t in InvoiceTemplate.values)
                            _TemplateTile(
                              key: ValueKey('look-${t.name}'),
                              label: t.label,
                              selected: t == _template,
                              onTap: () => setState(() => _template = t),
                              child: InvoicePaper(
                                invoice: widget.invoice
                                    .copyWith(template: t, color: _color),
                                shop: widget.shop,
                                paid: widget.paid,
                                shadow: false,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(tr('Cancel')),
                        ),
                        const Spacer(),
                        FilledButton(
                          key: const ValueKey('look-done'),
                          onPressed: () =>
                              Navigator.of(context).pop((_template, _color)),
                          child: Text(tr('Done')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Container(
                color: Color.alphaBlend(
                    Colors.black.withValues(alpha: 0.06), colors.panel),
                padding: const EdgeInsets.all(28),
                child: SingleChildScrollView(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: InvoicePaper(
                          invoice: _look,
                          shop: widget.shop,
                          paid: widget.paid),
                    ),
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

class _TemplateTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  const _TemplateTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Column(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? colors.accent : colors.border,
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: ClipRect(child: child),
            ),
          ),
          const SizedBox(height: 8),
          Text(label,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? colors.accent : colors.textPrimary)),
        ],
      ),
    );
  }
}

/// The page large, with what will happen on saving, before it is saved.
class _ReviewDialog extends StatelessWidget {
  final Invoice invoice;
  final Shop shop;
  final double paid;
  final String? note;

  const _ReviewDialog({
    required this.invoice,
    required this.shop,
    required this.paid,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(32),
      backgroundColor: colors.panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: (size.width - 64).clamp(0, 960).toDouble(),
        height: (size.height - 64).clamp(0, 760).toDouble(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                color: Color.alphaBlend(
                    Colors.black.withValues(alpha: 0.06), colors.panel),
                padding: const EdgeInsets.all(24),
                child: SingleChildScrollView(
                  child: InvoicePaper(invoice: invoice, shop: shop, paid: paid),
                ),
              ),
            ),
            SizedBox(
              width: 300,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr('Review'),
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    Text('${invoice.kind.label} ${invoice.number}',
                        style: _subtitleStyle(colors)),
                    const SizedBox(height: 20),
                    Text(tr('Bill to'), style: _subtitleStyle(colors)),
                    Text(
                      invoice.customerName.trim().isEmpty
                          ? tr('Walk-in customer')
                          : invoice.customerName,
                      style: _titleStyle(colors),
                    ),
                    const SizedBox(height: 14),
                    Text(tr('Total'), style: _subtitleStyle(colors)),
                    Text(formatTzs(invoice.total),
                        style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary)),
                    if (note != null) ...[
                      const SizedBox(height: 14),
                      Text(note!,
                          style: TextStyle(
                              fontSize: 14, color: colors.textSecondary)),
                    ],
                    const Spacer(),
                    FilledButton(
                      key: const ValueKey('review-save'),
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52)),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: Text(tr('Save')),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: Text(tr('Keep editing')),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
