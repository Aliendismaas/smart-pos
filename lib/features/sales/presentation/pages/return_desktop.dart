part of 'return_page.dart';

/// The window frame: a title bar, a body that scrolls, and a footer.
class _ReturnWindow extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? footer;
  final VoidCallback? onSave;

  const _ReturnWindow({
    required this.title,
    required this.child,
    required this.footer,
    this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final size = MediaQuery.sizeOf(context);
    void close() => context.goBack('/sales');
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): close,
        if (onSave != null)
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              onSave!,
      },
      child: FocusScope(
        autofocus: true,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 1000,
                maxHeight: (size.height - 48).clamp(320, 1000),
              ),
              child: Material(
                key: const ValueKey('return-window'),
                color: colors.card,
                elevation: 18,
                shadowColor: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WindowHeader(title: title, onClose: close),
                    Flexible(child: child),
                    if (footer != null) footer!,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Taking items back on a computer: the items on the left; why, stock
/// and how the money goes back on the right; the refund in the footer.
class _DesktopReturn extends StatelessWidget {
  final _ReturnFormState form;
  final List<double> left;
  final List<double> returned;
  final List<_RefundMethod> methods;
  final double refund;
  final List<SaleCharge> charges;
  final String subtitle;

  const _DesktopReturn({
    required this.form,
    required this.left,
    required this.returned,
    required this.methods,
    required this.refund,
    required this.charges,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final f = form;
    final sale = f._sale;
    final anyLeft = left.any((n) => n > 0);
    final units = f._units;
    final canSave = anyLeft && units > 0 && !f._saving;

    Widget chip(String label, bool selected, VoidCallback onTap,
            {Key? key, IconData? icon}) =>
        ChoiceChip(
          key: key,
          avatar: icon == null
              ? null
              : Icon(icon,
                  size: 18,
                  color: selected ? Colors.white : colors.textSecondary),
          label: Text(label),
          selected: selected,
          selectedColor: colors.accent,
          labelStyle: TextStyle(
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : colors.textPrimary,
          ),
          showCheckmark: false,
          onSelected: (_) => onTap(),
        );

    final items = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: WindowSection(tr('Items to return'))),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextButton.icon(
                key: const ValueKey('return-all'),
                onPressed: () => f._returnAll(left),
                icon: Icon(Icons.done_all_rounded,
                    size: 18, color: colors.accent),
                label: Text(tr('Return all'),
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.accent)),
              ),
            ),
          ],
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < sale.items.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.divider),
                  _LineRow(
                    key: ValueKey('return-line-$i'),
                    name: sale.items[i].productName,
                    detail: [
                      tr('{n} sold', {'n': sale.items[i].quantityText}),
                      formatTzs(sale.items[i].price),
                      if (returned[i] > 0)
                        tr('{i} returned before',
                            {'i': formatQty(returned[i])}),
                    ].join(' · '),
                    quantity: f._quantities[i] ?? 0,
                    max: left[i],
                    onChanged: (q) => f._setQuantity(i, q, left[i]),
                    onType: () => f._typeQuantity(i, left[i]),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );

    final options = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WindowSection(tr('Why is it coming back?')),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in ReturnReason.values)
              chip(r.label, f._reason == r, () => f._pickReason(r)),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('return-note'),
          controller: f._note,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 120,
          style: windowFieldText(colors),
          decoration: windowBox(colors,
                  hint: f._reason == ReturnReason.other
                      ? tr('What happened?')
                      : tr('Note (optional)'))
              .copyWith(counterText: ''),
        ),
        const SizedBox(height: 8),
        ToggleRow(
          key: const ValueKey('back-in-stock'),
          title: tr('Put back in stock'),
          subtitle: f._backInStock
              ? tr('The items can be sold again')
              : tr('Written off as damaged, counted as a loss'),
          value: f._backInStock,
          onChanged: (v) => f._set(() => f._backInStock = v),
        ),
        if (charges.isNotEmpty)
          ToggleRow(
            key: const ValueKey('with-charges'),
            title: tr('Give back extra charges'),
            subtitle: '${charges.map((c) => c.name).join(', ')} · '
                '${formatTzs(SaleCharge.total(charges))}',
            value: f._withCharges,
            onChanged: (v) => f._set(() => f._withCharges = v),
          ),
        WindowSection(tr('Give the money back by')),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in methods)
              chip(m.label, f._method == m.value,
                  () => f._set(() => f._method = m.value),
                  key: ValueKey('refund-${m.value}'), icon: m.icon),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          f._method == SaleTransaction.payLater
              ? tr('Nothing is paid out; {name} will owe less.',
                  {'name': sale.customerName ?? tr('the customer')})
              : f._method == 'Cash'
                  ? tr('The cash comes out of today\'s drawer.')
                  : tr('Send the money back the same way, then '
                      'record it here.'),
          style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
        ),
      ],
    );

    return _ReturnWindow(
      title: '${tr('Return items')} · $subtitle',
      onSave: canSave ? f._submit : null,
      footer: anyLeft
          ? _ReturnFooter(
              refund: refund,
              units: units,
              saving: f._saving,
              onCancel: () => context.goBack('/sales'),
              onRefund: canSave ? f._submit : null,
            )
          : null,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(30, 0, 30, 24),
        child: !anyLeft
            ? Padding(
                padding: const EdgeInsets.only(top: 8),
                child: EmptyState(
                  icon: Icons.assignment_return_outlined,
                  title: tr('Everything was returned'),
                  message: tr('Nothing is left to return on this sale.'),
                ),
              )
            : LayoutBuilder(builder: (context, box) {
                if (box.maxWidth < 760) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [items, options],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: items),
                    const SizedBox(width: 28),
                    Expanded(flex: 5, child: options),
                  ],
                );
              }),
      ),
    );
  }
}

class _ReturnFooter extends StatelessWidget {
  final double refund;
  final int units;
  final bool saving;
  final VoidCallback onCancel;
  final VoidCallback? onRefund;

  const _ReturnFooter({
    required this.refund,
    required this.units,
    required this.saving,
    required this.onCancel,
    required this.onRefund,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    const label = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 14, 24, 16),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                key: const ValueKey('return-summary'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                units == 0
                    ? TextSpan(
                        text: tr('Choose items'),
                        style: TextStyle(color: colors.textSecondary))
                    : TextSpan(children: [
                        TextSpan(
                            text: '${trn(units, '{n} item', '{n} items')}  ·  ',
                            style: TextStyle(color: colors.textSecondary)),
                        TextSpan(
                            text: formatTzs(refund),
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary)),
                      ]),
                style: const TextStyle(fontSize: 15),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              key: const ValueKey('return-cancel'),
              onPressed: onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(tr('Cancel'), style: label),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: 'Ctrl+Enter',
              child: FilledButton.icon(
                key: const ValueKey('refund-button'),
                onPressed: onRefund,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.danger,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: Icon(Icons.undo_rounded,
                    size: 18, color: onRefund == null ? null : Colors.white),
                label: Text(saving ? tr('Saving…') : tr('Refund'),
                    style: label.copyWith(
                        color: onRefund == null ? null : Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
