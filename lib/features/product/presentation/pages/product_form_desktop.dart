part of 'product_form_page.dart';

/// The add / edit form on a computer: a window over the page it was opened
/// from, with labelled fields side by side. Same fields, same saving as on
/// a phone; only the layout differs.
class _DesktopForm extends StatelessWidget {
  final _ProductFormPageState form;

  const _DesktopForm(this.form);

  static final _moneyInput = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final f = form;
    final isEdit = f._isEdit;
    final unitText = unitLabel(f._unit);
    final size = MediaQuery.sizeOf(context);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            context.goBack('/products'),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): f._save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            f._save,
      },
      // Its own scope: a field that loses focus hands it to the window,
      // so the keys above still work.
      child: FocusScope(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 980,
              maxHeight: (size.height - 48).clamp(320, 1000),
            ),
            child: Material(
              key: const ValueKey('product-form'),
              color: colors.card,
              elevation: 18,
              shadowColor: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    title: isEdit ? tr('Edit product') : tr('New product'),
                    onClose: () => context.goBack('/products'),
                  ),
                  Flexible(
                    child: Form(
                      key: f._formKey,
                      // After a save found something wrong, fields are
                      // checked again as they are typed in.
                      autovalidateMode: f._checkAsTyped
                          ? AutovalidateMode.always
                          : AutovalidateMode.disabled,
                      // Not lazy: a field out of sight must still be there
                      // to be checked when saving.
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(30, 4, 30, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _details(context, colors, unitText),
                            _Section(tr('Barcode')),
                            _barcode(context, colors),
                            _Section(tr('Bigger unit')),
                            _pack(context, colors, unitText),
                            _Section(tr('Stock')),
                            _stock(context, colors, unitText),
                            _Section(tr('Description')),
                            TextFormField(
                              key: const ValueKey('description-field'),
                              controller: f._description,
                              minLines: 2,
                              maxLines: 5,
                              textCapitalization:
                                  TextCapitalization.sentences,
                              style: _fieldText(colors),
                              decoration: _box(colors,
                                  hint: tr('Size, colour, how to use…')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _Footer(
                    isEdit: isEdit,
                    onDelete: isEdit ? f._delete : null,
                    onCancel: () => context.goBack('/products'),
                    onSave: f._save,
                    onSaveAndNew: () => f._save(andNew: true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }

  // ── Sections ─────────────────────────────────────────────────────────────

  /// Photo beside name, category and unit; then the prices.
  Widget _details(BuildContext context, PosColors colors, String unitText) {
    final f = form;
    final note = f._photoNote(colors);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                _Photo(imagePath: f._imagePath, onTap: f._pickPhoto),
                if (f._imagePath != null)
                  TextButton(
                    key: const ValueKey('form-photo-remove'),
                    onPressed: () => f._set(() {
                      f._forgetNewPhotos();
                      f._imagePath = null;
                    }),
                    style: TextButton.styleFrom(
                        foregroundColor: colors.danger,
                        minimumSize: const Size(0, 36)),
                    child: Text(tr('Remove photo'),
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
            const SizedBox(width: 22),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Labelled(
                    label: tr('Name'),
                    child: TextFormField(
                      key: const ValueKey('name-field'),
                      controller: f._name,
                      focusNode: f._nameFocus,
                      autofocus: !f._isEdit,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      style: _fieldText(colors),
                      decoration: _box(colors, hint: tr('e.g. Sugar 1kg')),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? tr('Enter a product name')
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _Pair(
                    first: _Labelled(
                      label: tr('Category'),
                      child: _Choice(
                        key: const ValueKey('form-category'),
                        value: f._category.isEmpty
                            ? tr('No category')
                            : f._category,
                        options: [
                          ('', tr('No category')),
                          for (final c
                              in ProductCatalogPrefs.categories(f._products))
                            (c, c),
                        ],
                        selected: f._category,
                        newLabel: tr('New category'),
                        onPicked: (v) => f._set(() => f._category = v),
                        onNew: () => _addNew(
                          context,
                          title: tr('New category'),
                          hint: tr('e.g. Drinks'),
                          action: tr('Add category'),
                          save: ProductCatalogPrefs.addCategory,
                          then: (v) => f._set(() => f._category = v),
                        ),
                      ),
                    ),
                    second: _Labelled(
                      label: tr('Sold by'),
                      child: _Choice(
                        key: const ValueKey('form-unit'),
                        value: unitText,
                        options: [
                          for (final u
                              in ProductCatalogPrefs.units(f._products))
                            (u.name, unitLabel(u.name)),
                        ],
                        selected: f._unit,
                        newLabel: tr('Add your own unit'),
                        onPicked: (v) => f._set(() => f._unit = v),
                        onNew: () => _addNew(
                          context,
                          title: tr('New unit'),
                          hint: tr('e.g. Crate'),
                          action: tr('Add unit'),
                          save: ProductCatalogPrefs.addUnit,
                          then: (v) => f._set(() => f._unit = v),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (note != null)
          Align(alignment: Alignment.centerLeft, child: note),
        const SizedBox(height: 18),
        LayoutBuilder(builder: (context, box) {
          final three = box.maxWidth >= 640;
          final price = _Labelled(
            label: tr('Selling price / {unit}', {'unit': unitText}),
            child: _money(colors, f._price,
                key: const ValueKey('price-field'),
                hint: '0',
                required: true),
          );
          final cost = _Labelled(
            label: tr('Cost price'),
            note: tr('For profit reports'),
            child: _money(colors, f._cost,
                key: const ValueKey('cost-field'), hint: tr('Optional')),
          );
          final profit = ListenableBuilder(
            listenable: Listenable.merge([f._price, f._cost]),
            builder: (context, _) => _Profit(
              price: _parseMoney(f._price.text),
              cost: _parseMoney(f._cost.text),
            ),
          );
          return three
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: price),
                    const SizedBox(width: 16),
                    Expanded(child: cost),
                    const SizedBox(width: 16),
                    Expanded(child: profit),
                  ],
                )
              : Column(children: [
                  price,
                  const SizedBox(height: 16),
                  _Pair(first: cost, second: profit),
                ]);
        }),
        const SizedBox(height: 16),
        _Pair(
          first: _Labelled(
            label: tr('Wholesale price / {unit}', {'unit': unitText}),
            note: tr('Used when the cart is switched to Wholesale.'),
            child: _money(colors, f._wholesale,
                key: const ValueKey('wholesale-field'), hint: tr('Optional')),
          ),
          second: _Labelled(
            label: tr('MRP / {unit}', {'unit': unitText}),
            child: _money(colors, f._mrp,
                key: const ValueKey('mrp-field'), hint: tr('Optional')),
          ),
        ),
      ],
    );
  }

  Widget _barcode(BuildContext context, PosColors colors) {
    final f = form;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: f._barcode,
      builder: (context, value, _) {
        final code = value.text.trim();
        final inStore = BarcodeGenerator.isInStoreCode(code);
        final small = TextStyle(fontSize: 13.5, color: colors.textSecondary);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const ValueKey('barcode-field'),
                      controller: f._barcode,
                      style: _fieldText(colors),
                      // A barcode scanner types here by itself.
                      decoration: _box(colors,
                          hint: tr('Scan or type a code'),
                          prefix: Icon(AppIcons.barcode,
                              size: 19, color: colors.textMuted)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Never more than half the line; the text is cut short
                  // before the line runs out of room.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: _Outline(
                            key: const ValueKey('form-generate'),
                            icon: AppIcons.sparkles,
                            label: code.isEmpty || inStore
                                ? tr('Generate a code')
                                : tr('Replace with in-store code'),
                            onPressed: f._generateBarcode,
                          ),
                        ),
                        if (f._isEdit) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            child: _Outline(
                              key: const ValueKey('form-print-now'),
                              icon: AppIcons.printer,
                              label: tr('Print label'),
                              onPressed: () => context.push(
                                  '/products/labels',
                                  extra: [f.widget.product!.id]),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (code.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                  tr('No barcode? Leave it empty and an in-store code is '
                      'created when you save.'),
                  style: small),
            ],
            if (inStore) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  // White so it stays scannable in dark mode.
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.border),
                  ),
                  child: BarcodeWidget(
                    barcode: Barcode.ean13(),
                    data: code,
                    width: 220,
                    height: 64,
                    style: const TextStyle(color: Colors.black, fontSize: 12),
                  ),
                ),
              ),
            ],
            if (!f._isEdit && (code.isEmpty || inStore))
              _Toggle(
                key: const ValueKey('form-print-after'),
                title: tr('Print label after saving'),
                value: f._printLabelAfterSave,
                onChanged: (v) => f._set(() => f._printLabelAfterSave = v),
              ),
          ],
        );
      },
    );
  }

  Widget _pack(BuildContext context, PosColors colors, String unitText) {
    final f = form;
    final pack = unitLabel(f._packName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toggle(
          key: const ValueKey('pack-switch'),
          title: tr('Sell by box or pack'),
          subtitle: tr(
              'Sell one {unit} or a whole pack. Stock is counted in {unit}.',
              {'unit': unitText}),
          value: f._hasPack,
          onChanged: (v) => f._set(() {
            f._hasPack = v;
            if (v && f._packSize.text.trim().isEmpty) {
              f._packSize.text = f._packName == 'Dozen' ? '12' : '';
            }
          }),
        ),
        if (f._hasPack) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in _MoreDetailsCard.packNames)
                _PackChip(
                  key: ValueKey('pack-name-$name'),
                  label: unitLabel(name),
                  selected: f._packName == name,
                  onTap: () => f._set(() {
                    f._packName = name;
                    if (name == 'Dozen') f._packSize.text = '12';
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _Pair(
            first: _Labelled(
              label: tr('{unit} in one {pack}',
                  {'unit': unitText, 'pack': pack}),
              child: TextFormField(
                key: const ValueKey('pack-size-field'),
                controller: f._packSize,
                inputFormatters: _moneyInput,
                style: _fieldText(colors),
                decoration: _box(colors, hint: 'e.g. 24'),
                validator: (v) {
                  final n = parseQty(v ?? '');
                  return n == null || n <= 1
                      ? tr('Enter how many are in one {pack}', {'pack': pack})
                      : null;
                },
              ),
            ),
            second: ListenableBuilder(
              listenable: Listenable.merge([f._price, f._packSize]),
              builder: (context, _) {
                final p = _parseMoney(f._price.text) ?? 0;
                final n = parseQty(f._packSize.text) ?? 0;
                final full = p > 0 && n > 1 ? p * n : 0.0;
                return _Labelled(
                  label: tr('Price of one {pack}', {'pack': pack}),
                  note: tr(
                      'Leave empty to charge the full price of every {unit}.',
                      {'unit': unitText}),
                  child: _money(colors, f._packPrice,
                      key: const ValueKey('pack-price-field'),
                      hint: full > 0 ? _plain.format(full) : '0'),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _stock(BuildContext context, PosColors colors, String unitText) {
    final f = form;
    final decimal = unitAllowsDecimals(f._unit);
    final input = [
      decimal
          ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
          : FilteringTextInputFormatter.digitsOnly,
    ];
    final hasInventory = context.read<InventoryCubit?>() != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toggle(
          key: const ValueKey('track-stock'),
          title: tr('Track stock'),
          subtitle: f._trackStock
              ? tr('Counts down as you sell, and warns when it runs low.')
              : tr('Not counted: can always be sold (services, loose goods).'),
          value: f._trackStock,
          onChanged: (v) => f._set(() => f._trackStock = v),
        ),
        if (f._trackStock) ...[
          const SizedBox(height: 8),
          _Pair(
            first: _Labelled(
              label: tr('In stock ({unit})', {'unit': unitText}),
              child: TextFormField(
                key: const ValueKey('stock-field'),
                controller: f._stock,
                inputFormatters: input,
                style: _fieldText(colors),
                decoration: _box(colors, hint: decimal ? 'e.g. 12.5' : 'e.g. 24'),
                validator: (v) => parseQty(v ?? '') == null
                    ? tr('Enter how many you have')
                    : null,
              ),
            ),
            second: _Labelled(
              label: tr('Alert me below'),
              child: TextFormField(
                key: const ValueKey('alert-field'),
                controller: f._alert,
                inputFormatters: input,
                style: _fieldText(colors),
                decoration:
                    _box(colors, hint: 'e.g. ${Product.lowStockThreshold}'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _Pair(
          first: _Labelled(
            label: tr('Shelf or location'),
            child: TextFormField(
              key: const ValueKey('shelf-field'),
              controller: f._shelf,
              textCapitalization: TextCapitalization.characters,
              style: _fieldText(colors),
              decoration: _box(colors, hint: tr('e.g. Shelf B2')),
            ),
          ),
          second: !f._trackStock || !hasInventory
              ? const SizedBox()
              : !f._isEdit
                  ? _Labelled(
                      label: tr('Expiry date'),
                      child: _expiryButton(colors),
                    )
                  : StaffSession.instance.can(Permission.manageStock)
                      ? _Labelled(
                          label: tr('Expiry dates'),
                          child: _Outline(
                            icon: AppIcons.expiry,
                            label: tr('Expiry dates'),
                            onPressed: () => context.push('/inventory/expiry'),
                            wide: true,
                          ),
                        )
                      : const SizedBox(),
        ),
      ],
    );
  }

  Widget _expiryButton(PosColors colors) {
    final f = form;
    final e = f._expiry;
    final past = e != null && daysLeft(e, DateTime.now()) < 0;
    final text = e == null
        ? tr('Add expiry date')
        : [
            tr('Exp. {date}', {'date': expiryDate(e)}),
            if (f._batchNo.isNotEmpty) f._batchNo,
          ].join(' · ');
    return _Outline(
      key: const ValueKey('opening-expiry'),
      icon: e == null ? AppIcons.add : AppIcons.expiry,
      label: text,
      color: past ? colors.danger : null,
      onPressed: f._editExpiry,
      wide: true,
    );
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  Widget _money(PosColors colors, TextEditingController c,
      {Key? key, required String hint, bool required = false}) {
    return TextFormField(
      key: key,
      controller: c,
      inputFormatters: _moneyInput,
      style: _fieldText(colors),
      decoration: _box(colors,
          hint: hint,
          prefix: Padding(
            padding: const EdgeInsets.only(left: 16, right: 8),
            child: Text('TZS',
                style: TextStyle(fontSize: 14.5, color: colors.textMuted)),
          )),
      validator: (v) {
        if (v == null || v.trim().isEmpty) {
          return required ? tr('Enter the price') : null;
        }
        final value = _parseMoney(v);
        if (value == null || value < 0) {
          return required ? tr('Enter a valid price') : tr('Not valid');
        }
        return null;
      },
    );
  }

  Future<void> _addNew(
    BuildContext context, {
    required String title,
    required String hint,
    required String action,
    required Future<void> Function(String) save,
    required ValueChanged<String> then,
  }) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: title, hint: hint, action: action),
    );
    if (name == null || name.trim().isEmpty || !form.mounted) return;
    await save(name.trim());
    then(name.trim());
  }
}

/// Profit on one, worked out as the prices are typed.
class _Profit extends StatelessWidget {
  final double? price;
  final double? cost;

  const _Profit({required this.price, required this.cost});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = price;
    final c = cost;
    final known = p != null && p > 0 && c != null && c > 0;
    final profit = known ? p - c : 0.0;
    final loss = profit < 0;
    final color =
        !known ? colors.textMuted : (loss ? colors.danger : colors.success);
    return _Labelled(
      label: loss ? tr('Loss') : tr('Profit'),
      child: Container(
        key: const ValueKey('form-profit'),
        height: 51,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: !known
              ? colors.panel
              : (loss ? colors.dangerSoft : colors.successSoft),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: known ? formatTzs(profit) : '—',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            if (known)
              TextSpan(
                  text: '  ·  ${tr('{p}% of price', {
                        'p': (profit / p * 100).round()
                      })}'),
          ]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, color: color),
        ),
      ),
    );
  }
}

/// A field with its name above and, if given, a grey note under it.

/// Two fields side by side, or one under the other when narrow.

class _Photo extends StatelessWidget {
  final String? imagePath;
  final VoidCallback onTap;

  const _Photo({required this.imagePath, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final path = imagePath;
    return Tooltip(
      message: path == null ? tr('Add photo') : tr('Change photo'),
      child: Material(
        color: colors.panel,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('form-photo'),
          onTap: onTap,
          child: Container(
            width: 128,
            height: 128,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: path != null
                ? Image(image: appFileImage(path), fit: BoxFit.cover)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(AppIcons.photo, size: 30, color: colors.textMuted),
                      const SizedBox(height: 8),
                      Text(tr('Add photo'),
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textSecondary)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A box that opens a list of choices, with a way to add a new one.

/// A line with a switch; the whole line can be clicked.

class _Outline extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;
  final bool wide;

  const _Outline({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    this.wide = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final tint = color ?? colors.textPrimary;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: tint,
        side: BorderSide(color: colors.border),
        minimumSize: Size(wide ? double.infinity : 0, 51),
        alignment: wide ? Alignment.centerLeft : Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Row(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color ?? colors.accent),
          const SizedBox(width: 8),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w600, color: tint)),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final bool isEdit;
  final VoidCallback? onDelete;
  final VoidCallback onCancel;
  final VoidCallback onSave;
  final VoidCallback onSaveAndNew;

  const _Footer({
    required this.isEdit,
    required this.onDelete,
    required this.onCancel,
    required this.onSave,
    required this.onSaveAndNew,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    ButtonStyle outline() => OutlinedButton.styleFrom(
          foregroundColor: colors.textPrimary,
          side: BorderSide(color: colors.border),
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        );
    const label = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
        child: Row(
          children: [
            if (onDelete != null)
              TextButton.icon(
                key: const ValueKey('form-delete'),
                onPressed: onDelete,
                style: TextButton.styleFrom(
                    foregroundColor: colors.danger,
                    minimumSize: const Size(0, 46)),
                icon: Icon(AppIcons.delete, size: 18, color: colors.danger),
                label: Text(tr('Delete product'), style: label),
              ),
            const Spacer(),
            OutlinedButton(
              key: const ValueKey('form-cancel'),
              onPressed: onCancel,
              style: outline(),
              child: Text(tr('Cancel'), style: label),
            ),
            if (!isEdit) ...[
              const SizedBox(width: 10),
              OutlinedButton(
                key: const ValueKey('form-save-new'),
                onPressed: onSaveAndNew,
                style: outline(),
                child: Text(tr('Save & new'), style: label),
              ),
            ],
            const SizedBox(width: 10),
            Tooltip(
              message: 'Ctrl+S',
              child: FilledButton(
                key: const ValueKey('form-save'),
                onPressed: onSave,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(isEdit ? tr('Save changes') : tr('Add product'),
                    style: label.copyWith(color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the name of a new category or unit.
class _NameDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String action;

  const _NameDialog(
      {required this.title, required this.hint, required this.action});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final name = _text.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Dialog(
      backgroundColor: colors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title,
                  style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('new-name'),
                controller: _text,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                style: _fieldText(colors),
                decoration: _box(colors, hint: widget.hint),
                onSubmitted: (_) => _done(),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(tr('Cancel'),
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('new-name-done'),
                    onPressed: _done,
                    style: FilledButton.styleFrom(
                        backgroundColor: colors.accent,
                        minimumSize: const Size(0, 44)),
                    child: Text(widget.action,
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Shared window pieces, under the names this file has always used.
typedef _Header = WindowHeader;
typedef _Section = WindowSection;
typedef _Labelled = Labelled;
typedef _Pair = FieldPair;
typedef _Choice = ChoiceBox;
typedef _Toggle = ToggleRow;
TextStyle _fieldText(PosColors colors) => windowFieldText(colors);
InputDecoration _box(PosColors colors, {String? hint, Widget? prefix}) =>
    windowBox(colors, hint: hint, prefix: prefix);
