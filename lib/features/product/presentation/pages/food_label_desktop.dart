part of 'food_label_page.dart';

/// A food label on a computer: a window over the product, with what is in
/// it on the left and nutrition on the right. Same saving as on a phone.
class _DesktopFoodLabel extends StatelessWidget {
  final _FoodLabelPageState page;

  const _DesktopFoodLabel({required this.page});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;

    Widget field(
      String key,
      TextEditingController controller,
      String label,
      String hint, {
      int lines = 1,
      int max = 120,
      bool digits = false,
    }) =>
        Labelled(
          label: label,
          child: TextFormField(
            key: ValueKey('food-$key'),
            controller: controller,
            style: windowFieldText(colors),
            minLines: 1,
            maxLines: lines,
            keyboardType: digits ? TextInputType.number : null,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [
              if (digits) FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(max),
            ],
            decoration: windowBox(colors, hint: hint),
          ),
        );

    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WindowSection(tr('Details')),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (veg, label, icon) in [
              (true, tr('Vegetarian'), AppIcons.veg),
              (false, tr('Not vegetarian'), AppIcons.meat),
            ])
              ChoiceChip(
                key: ValueKey('food-veg-$veg'),
                avatar: Icon(icon,
                    size: 17,
                    color: p._veg == veg ? Colors.white : colors.textSecondary),
                label: Text(label),
                selected: p._veg == veg,
                selectedColor: colors.accent,
                showCheckmark: false,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: p._veg == veg ? Colors.white : colors.textPrimary,
                ),
                // Clicking the chosen one takes it off again.
                onSelected: (_) =>
                    p._set(() => p._veg = p._veg == veg ? null : veg),
              ),
          ],
        ),
        const SizedBox(height: 16),
        FieldPair(
          first: field('quantity', p._quantity, tr('Net quantity'), '250 g',
              max: 30),
          second: field('days', p._days, tr('Shelf life (days)'), '5',
              max: 4, digits: true),
        ),
        const SizedBox(height: 16),
        field('ingredients', p._ingredients, tr('Ingredients'),
            tr('Wheat flour, sugar, butter, milk'),
            lines: 5, max: 600),
        const SizedBox(height: 16),
        field('allergens', p._allergens, tr('Contains (allergens)'),
            tr('Wheat, milk, nuts'),
            lines: 3, max: 200),
        const SizedBox(height: 16),
        field('storage', p._storage, tr('Storage'),
            tr('Keep in a cool, dry place'),
            lines: 3, max: 200),
      ],
    );

    final nutrition = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WindowSection(tr('Nutrition per 100 g')),
        for (final e in FoodLabel.nutrients.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(trData(e.value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 14.5, color: colors.textPrimary)),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 110,
                  child: TextFormField(
                    key: ValueKey('nutrient-${e.key}'),
                    controller: p._nutrition[e.key],
                    style: windowFieldText(colors),
                    textAlign: TextAlign.end,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      LengthLimitingTextInputFormatter(8),
                    ],
                    validator: (t) =>
                        (t ?? '').trim().isEmpty || parseQty(t!) != null
                            ? null
                            : tr('Not valid'),
                    decoration: windowBox(colors, hint: '—'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    return FormWindow(
      name: 'food',
      title: tr('Food label details'),
      maxWidth: 940,
      onClose: () => context.goBack('/products'),
      onSave: p._save,
      saveLabel: tr('Save'),
      summary: Text(p._product?.name ?? '',
          key: const ValueKey('food-product'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary)),
      child: Form(
        key: p._formKey,
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth < 700
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [about, nutrition],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: about),
                    const SizedBox(width: 32),
                    Expanded(flex: 2, child: nutrition),
                  ],
                ),
        ),
      ),
    );
  }
}
