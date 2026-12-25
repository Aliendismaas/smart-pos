import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/window_parts.dart';
import '../../domain/entities/food_label.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';

part 'food_label_desktop.dart';

/// What to print on the label of a packed food. Everything is optional.
/// Route: /products/view/:id/food.
class FoodLabelPage extends StatefulWidget implements DesktopLayout {
  final String id;

  const FoodLabelPage({super.key, required this.id});

  @override
  State<FoodLabelPage> createState() => _FoodLabelPageState();
}

class _FoodLabelPageState extends State<FoodLabelPage> {
  final _formKey = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _days = TextEditingController();
  final _ingredients = TextEditingController();
  final _allergens = TextEditingController();
  final _storage = TextEditingController();
  final _nutrition = {
    for (final key in FoodLabel.nutrients.keys) key: TextEditingController(),
  };
  bool? _veg;

  /// As it is now: stock may change while this page is open.
  Product? get _product => context
      .read<ProductBloc>()
      .state
      .products
      .where((p) => p.id == widget.id)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    final label = _product?.foodLabel;
    if (label == null) return;
    _veg = label.veg;
    _quantity.text = label.netQuantity;
    _days.text = '${label.shelfLifeDays ?? ''}';
    _ingredients.text = label.ingredients;
    _allergens.text = label.allergens;
    _storage.text = label.storage;
    label.nutrition.forEach((key, v) => _nutrition[key]?.text = plainQty(v));
  }

  @override
  void dispose() {
    for (final c in [
      _quantity,
      _days,
      _ingredients,
      _allergens,
      _storage,
      ..._nutrition.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final product = _product;
    if (product == null) {
      context.goBack('/products');
      return;
    }
    final wrong = _formKey.currentState!.validateGranularly();
    if (wrong.isNotEmpty) {
      // Show the field that needs fixing.
      Scrollable.ensureVisible(
        wrong.first.context,
        alignment: 0.3,
        duration: Motion.of(context, Motion.medium),
      );
      return;
    }
    final label = FoodLabel(
      veg: _veg,
      netQuantity: _quantity.text.trim(),
      shelfLifeDays: int.tryParse(_days.text.trim()),
      ingredients: _ingredients.text.trim(),
      allergens: _allergens.text.trim(),
      storage: _storage.text.trim(),
      nutrition: {
        for (final e in _nutrition.entries)
          if (parseQty(e.value.text) case final double v) e.key: v,
      },
    );
    if (label != (product.foodLabel ?? const FoodLabel())) {
      context
          .read<ProductBloc>()
          .add(UpdateProduct(product.copyWith(foodLabel: label)));
    }
    context.goBack('/products');
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String hint, {
    int lines = 1,
    int max = 120,
    bool digits = false,
  }) {
    final colors = PosColors.of(context);
    return TextFormField(
      controller: controller,
      style: _valueStyle(colors),
      minLines: 1,
      maxLines: lines,
      keyboardType: digits ? TextInputType.number : null,
      textCapitalization: TextCapitalization.sentences,
      inputFormatters: [
        if (digits) FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(max),
      ],
      decoration: boxFieldDecoration(colors, label: label, hint: hint),
    );
  }

  static TextStyle _valueStyle(PosColors colors) => TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: colors.textPrimary,
      );

  void _set(VoidCallback change) => setState(change);

  Widget _nutrient(String key, String name) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              trData(name),
              style: TextStyle(fontSize: 15, color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 108,
            child: TextFormField(
              key: ValueKey('nutrient-$key'),
              controller: _nutrition[key],
              style: _valueStyle(colors),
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
              decoration: boxFieldDecoration(colors, hint: '—'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    if (DesktopScope.of(context)) return _DesktopFoodLabel(page: this);
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.panel,
          border: Border(top: BorderSide(color: colors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: AppButton(label: tr('Save'), onPressed: _save),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Back'),
                    onPressed: () => context.goBack('/products'),
                    icon: Icon(AppIcons.back,
                        size: 26, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Food label details'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppSize.pageTitle,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          _product?.name ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14, color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Form(
                key: _formKey,
                // Not a lazy list: fields out of sight are checked too.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children: [
                            PillToggle<bool?>(
                              value: _veg,
                              trackColor: colors.stepperBg,
                              options: [
                                PillOption(true, tr('Vegetarian'),
                                    icon: AppIcons.veg),
                                PillOption(false, tr('Not vegetarian'),
                                    icon: AppIcons.meat),
                              ],
                              // Tapping the chosen one takes it off again.
                              onChanged: (v) =>
                                  setState(() => _veg = v == _veg ? null : v),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _field(
                                      _quantity, tr('Net quantity'), '250 g',
                                      max: 30),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _field(
                                      _days, tr('Shelf life (days)'), '5',
                                      max: 4, digits: true),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SectionCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children: [
                            _field(_ingredients, tr('Ingredients'),
                                tr('Wheat flour, sugar, butter, milk'),
                                lines: 5, max: 600),
                            const SizedBox(height: 10),
                            _field(_allergens, tr('Contains (allergens)'),
                                tr('Wheat, milk, nuts'),
                                lines: 3, max: 200),
                            const SizedBox(height: 10),
                            _field(_storage, tr('Storage'),
                                tr('Keep in a cool, dry place'),
                                lines: 3, max: 200),
                          ],
                        ),
                      ),
                      SectionTitle(tr('Nutrition per 100 g')),
                      SectionCard(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: Column(
                          children: [
                            for (final e in FoodLabel.nutrients.entries)
                              _nutrient(e.key, e.value),
                          ],
                        ),
                      ),
                    ],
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
