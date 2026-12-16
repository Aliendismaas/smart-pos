import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/barcode_generator.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';
import '../product_catalog.dart';
import '../widgets/product_thumb.dart';

final NumberFormat _plain = NumberFormat('0.##');

double? _parseMoney(String text) =>
    double.tryParse(text.replaceAll(',', '').trim());

/// Add a product, or edit [product] when given. Routes: /products/add
/// (optionally with a scanned barcode) and /products/edit/:id.
class ProductFormPage extends StatefulWidget {
  final Product? product;

  /// Prefills the barcode when adding, e.g. one that was just scanned.
  final String? initialBarcode;

  const ProductFormPage({super.key, this.product, this.initialBarcode});

  @override
  State<ProductFormPage> createState() => _ProductFormPageState();
}

class _ProductFormPageState extends State<ProductFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _cost = TextEditingController();
  final _barcode = TextEditingController();
  final _stock = TextEditingController();
  final _nameFocus = FocusNode();

  String _unit = Product.defaultUnit;
  String _category = '';
  String? _imagePath;
  bool _trackStock = false;
  bool _printLabelAfterSave = true;

  bool get _isEdit => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      _name.text = p.name;
      _price.text = _plain.format(p.price);
      _cost.text = p.costPrice > 0 ? _plain.format(p.costPrice) : '';
      _barcode.text = p.barcode;
      _stock.text = p.trackStock ? '${p.stock}' : '';
      _unit = p.unit;
      _category = p.category;
      _imagePath = p.imagePath;
      _trackStock = p.trackStock;
    } else {
      _barcode.text = widget.initialBarcode ?? '';
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _price, _cost, _barcode, _stock]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  List<Product> get _products => context.read<ProductBloc>().state.products;

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  // ── Pickers ──────────────────────────────────────────────────────────────

  Future<void> _pickPhoto() async {
    final source = await showAppSheet<Object>(
      context: context,
      title: 'Product photo',
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: MenuGroup(children: [
          MenuTile(
            icon: Icons.photo_camera_outlined,
            title: 'Take photo',
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
          ),
          MenuTile(
            icon: Icons.photo_library_outlined,
            title: 'Choose from library',
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
          ),
          if (_imagePath != null)
            MenuTile(
              icon: Icons.delete_outline_rounded,
              title: 'Remove photo',
              iconColor: PosColors.of(sheetContext).danger,
              iconBackground: PosColors.of(sheetContext).dangerSoft,
              showChevron: false,
              onTap: () => Navigator.of(sheetContext).pop(false),
            ),
        ]),
      ),
    );
    if (!mounted || source == null) return;
    if (source == false) {
      setState(() => _imagePath = null);
      return;
    }
    try {
      final path = await ProductPhotos.pick(source as ImageSource);
      if (path != null && mounted) setState(() => _imagePath = path);
    } on ProductPhotoException catch (e) {
      if (mounted) _snack(e.message, error: true);
    }
  }

  Future<void> _pickCategory() async {
    var wantsNew = false;
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: 'Category',
      selected: _category,
      searchHint: 'Search categories',
      options: [
        const PickerOption('', 'No category', icon: Icons.block_rounded),
        for (final c in ProductCatalogPrefs.categories(_products))
          PickerOption(c, c, icon: Icons.grid_view_rounded),
      ],
      actionLabel: 'New category',
      onAction: () => wantsNew = true,
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _category = picked);
    } else if (wantsNew) {
      final name = await showTextPromptSheet(
        context: context,
        title: 'New category',
        hint: 'e.g. Drinks',
        actionLabel: 'Add category',
      );
      if (name == null || !mounted) return;
      await ProductCatalogPrefs.addCategory(name);
      setState(() => _category = name);
    }
  }

  Future<void> _pickUnit() async {
    var wantsNew = false;
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: 'Sold by',
      selected: _unit,
      searchHint: 'Search units',
      options: [
        for (final u in ProductCatalogPrefs.units(_products))
          PickerOption(u.name, u.name, icon: u.icon, tag: u.tag),
      ],
      actionLabel: 'Add your own unit',
      onAction: () => wantsNew = true,
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _unit = picked);
    } else if (wantsNew) {
      final name = await showTextPromptSheet(
        context: context,
        title: 'New unit',
        hint: 'e.g. Crate',
        actionLabel: 'Add unit',
      );
      if (name == null || !mounted) return;
      await ProductCatalogPrefs.addUnit(name);
      setState(() => _unit = name);
    }
  }

  Future<void> _scanBarcode() async {
    final result = await context.push<String>('/scanner');
    if (result != null && result.isNotEmpty && mounted) {
      setState(() => _barcode.text = result);
    }
  }

  /// For items with no manufacturer barcode: create an in-store EAN-13.
  void _generateBarcode() {
    final products = _products;
    setState(() {
      _barcode.text = BarcodeGenerator.generate(
        isTaken: (code) => products.any((p) => p.barcode == code),
      );
    });
    FocusScope.of(context).unfocus();
  }

  // ── Saving ───────────────────────────────────────────────────────────────

  /// Validates and builds the product, or returns null (after telling the
  /// cashier what's wrong).
  Product? _buildProduct() {
    if (!_formKey.currentState!.validate()) return null;
    final products = _products;
    final selfId = widget.product?.id;

    var barcode = _barcode.text.trim();
    if (barcode.isEmpty) {
      barcode = BarcodeGenerator.generate(
        isTaken: (code) => products.any((p) => p.barcode == code),
      );
    } else if (products.any((p) => p.barcode == barcode && p.id != selfId)) {
      _snack('Another product already uses barcode $barcode', error: true);
      return null;
    }

    final stock = _trackStock ? int.tryParse(_stock.text.trim()) ?? 0 : 0;
    return Product(
      id: selfId ?? const Uuid().v4(),
      name: _name.text.trim(),
      barcode: barcode,
      price: _parseMoney(_price.text) ?? 0,
      stock: stock,
      trackStock: _trackStock,
      unit: _unit,
      costPrice: _parseMoney(_cost.text) ?? 0,
      category: _category,
      imagePath: _imagePath,
      reorderLevel: widget.product?.reorderLevel,
    );
  }

  void _save({bool andNew = false}) {
    final product = _buildProduct();
    if (product == null) return;
    final bloc = context.read<ProductBloc>();
    final old = widget.product;

    if (old != null) {
      bloc.add(UpdateProduct(product));
      if (old.imagePath != product.imagePath) {
        ProductPhotos.delete(old.imagePath);
      }
      context.pop();
      return;
    }

    bloc.add(AddProduct(product));
    if (andNew) {
      _snack('Saved "${product.name}"');
      // Category and unit are usually the same for the next item.
      setState(() {
        _formKey.currentState!.reset();
        for (final c in [_name, _price, _cost, _barcode, _stock]) {
          c.clear();
        }
        _imagePath = null;
      });
      _nameFocus.requestFocus();
    } else if (_printLabelAfterSave &&
        BarcodeGenerator.isInStoreCode(product.barcode)) {
      // Go straight to label printing with the new product ticked.
      context.pushReplacement('/products/labels', extra: [product.id]);
    } else {
      context.pop();
    }
  }

  Future<void> _delete() async {
    final product = widget.product!;
    final ok = await showAppSheet<bool>(
      context: context,
      title: 'Delete product?',
      subtitle: '"${product.name}" will be removed. Past receipts keep '
          'their records.',
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: AppButton(
                label: 'Keep',
                style: AppButtonStyle.secondary,
                onPressed: () => Navigator.of(sheetContext).pop(false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppButton(
                label: 'Delete',
                icon: Icons.delete_outline_rounded,
                style: AppButtonStyle.danger,
                onPressed: () => Navigator.of(sheetContext).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    context.read<ProductBloc>().add(DeleteProduct(product.id));
    ProductPhotos.delete(product.imagePath);
    context.pop();
  }

  // ── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final unitLabel = _unit;

    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: _SaveBar(
        isEdit: _isEdit,
        onSave: () => _save(),
        onSaveAndNew: () => _save(andNew: true),
      ),
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () => context.pop(),
                    icon: Icon(Icons.arrow_back_ios_new_rounded,
                        size: 22, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      _isEdit ? 'Edit product' : 'Add product',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  _IdentityCard(
                    name: _name,
                    nameFocus: _nameFocus,
                    autofocusName: !_isEdit,
                    imagePath: _imagePath,
                    category: _category,
                    unit: _unit,
                    onPhoto: _pickPhoto,
                    onCategory: _pickCategory,
                    onUnit: _pickUnit,
                  ),
                  const SizedBox(height: 14),
                  _PriceCard(
                    price: _price,
                    cost: _cost,
                    unit: unitLabel,
                  ),
                  const SizedBox(height: 14),
                  _BarcodeCard(
                    controller: _barcode,
                    isEdit: _isEdit,
                    printLabel: _printLabelAfterSave,
                    onPrintLabelChanged: (v) =>
                        setState(() => _printLabelAfterSave = v),
                    onScan: _scanBarcode,
                    onGenerate: _generateBarcode,
                    onPrintNow: _isEdit
                        ? () => context.push('/products/labels',
                            extra: [widget.product!.id])
                        : null,
                  ),
                  const SizedBox(height: 14),
                  _StockCard(
                    track: _trackStock,
                    controller: _stock,
                    unit: unitLabel,
                    onTrackChanged: (v) => setState(() => _trackStock = v),
                  ),
                  if (_isEdit) ...[
                    const SizedBox(height: 14),
                    AppButton(
                      label: 'Delete product',
                      icon: Icons.delete_outline_rounded,
                      style: AppButtonStyle.dangerTonal,
                      onPressed: _delete,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Shared field look ──────────────────────────────────────────────────────

InputDecoration _boxDecoration(
  PosColors colors, {
  required String label,
  String? hint,
  String? prefix,
  String? suffix,
  Widget? suffixIcon,
}) {
  OutlineInputBorder border(Color color, [double width = 1.5]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field + 2),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: colors.textSecondary,
    ),
    hintText: hint,
    hintStyle: TextStyle(color: colors.textMuted),
    prefixText: prefix,
    prefixStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary,
    ),
    suffixText: suffix,
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: colors.card,
    contentPadding: const EdgeInsets.fromLTRB(18, 22, 14, 16),
    border: border(colors.border),
    enabledBorder: border(colors.border),
    focusedBorder: border(colors.accent),
    errorBorder: border(colors.danger),
    focusedErrorBorder: border(colors.danger),
  );
}

class _CardTitle extends StatelessWidget {
  final String text;

  const _CardTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: PosColors.of(context).textPrimary,
        ),
      ),
    );
  }
}

// ── Cards ──────────────────────────────────────────────────────────────────

class _IdentityCard extends StatelessWidget {
  final TextEditingController name;
  final FocusNode nameFocus;
  final bool autofocusName;
  final String? imagePath;
  final String category;
  final String unit;
  final VoidCallback onPhoto;
  final VoidCallback onCategory;
  final VoidCallback onUnit;

  const _IdentityCard({
    required this.name,
    required this.nameFocus,
    required this.autofocusName,
    required this.imagePath,
    required this.category,
    required this.unit,
    required this.onPhoto,
    required this.onCategory,
    required this.onUnit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final unitIcon = builtInUnits
            .where((u) => u.name == unit)
            .map((u) => u.icon)
            .firstOrNull ??
        Icons.label_outline_rounded;

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: _PhotoTile(imagePath: imagePath, onTap: onPhoto)),
          const SizedBox(height: 10),
          TextFormField(
            controller: name,
            focusNode: nameFocus,
            autofocus: autofocusName,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: 'Product name',
              hintStyle: TextStyle(
                color: colors.textMuted,
                fontWeight: FontWeight.w600,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              filled: false,
              errorStyle: const TextStyle(height: 1),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter a product name' : null,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _PickerPill(
                  label: 'Category',
                  value: category.isEmpty ? 'None' : category,
                  icon: Icons.grid_view_rounded,
                  onTap: onCategory,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PickerPill(
                  label: 'Sold by',
                  value: unit,
                  icon: unitIcon,
                  onTap: onUnit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  final String? imagePath;
  final VoidCallback onTap;

  const _PhotoTile({required this.imagePath, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    const size = 96.0;
    final hasPhoto = imagePath != null;
    return Tooltip(
      message: hasPhoto ? 'Change photo' : 'Add photo',
      child: Material(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: hasPhoto
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      ProductThumb(
                        product: Product(
                          id: '',
                          name: '?',
                          barcode: '',
                          price: 0,
                          imagePath: imagePath,
                        ),
                        size: size,
                      ),
                      Align(
                        alignment: Alignment.bottomRight,
                        child: Container(
                          margin: const EdgeInsets.all(6),
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: colors.card,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.edit_rounded,
                              size: 16, color: colors.accent),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_photo_alternate_outlined,
                          size: 34, color: colors.accent),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Photo',
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _PickerPill extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  const _PickerPill({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 6),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
        ),
        Semantics(
          button: true,
          label: '$label: $value',
          excludeSemantics: true,
          child: Material(
            color: colors.accentSoft,
            shape: StadiumBorder(
              side: BorderSide(color: colors.accent.withValues(alpha: 0.18)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                  child: Row(
                    children: [
                      Icon(icon, size: 19, color: colors.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.accent,
                          ),
                        ),
                      ),
                      Icon(Icons.keyboard_arrow_down_rounded,
                          size: 20, color: colors.accent),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PriceCard extends StatelessWidget {
  final TextEditingController price;
  final TextEditingController cost;
  final String unit;

  const _PriceCard({
    required this.price,
    required this.cost,
    required this.unit,
  });

  static final _moneyInput = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardTitle('Price'),
          TextFormField(
            controller: price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: _moneyInput,
            textInputAction: TextInputAction.next,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
            decoration: _boxDecoration(
              colors,
              label: 'Selling price / $unit',
              hint: '0',
              prefix: 'TZS  ',
            ),
            validator: (v) {
              final value = _parseMoney(v ?? '');
              if (v == null || v.trim().isEmpty) return 'Enter the price';
              if (value == null || value < 0) return 'Enter a valid price';
              return null;
            },
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: cost,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: _moneyInput,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                  decoration: _boxDecoration(
                    colors,
                    label: 'Cost price',
                    hint: '0',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final value = _parseMoney(v);
                    return value == null || value < 0 ? 'Not valid' : null;
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([price, cost]),
                  builder: (context, _) => _ProfitBox(
                    price: _parseMoney(price.text),
                    cost: _parseMoney(cost.text),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfitBox extends StatelessWidget {
  final double? price;
  final double? cost;

  const _ProfitBox({required this.price, required this.cost});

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

    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: !known
            ? colors.card
            : (loss ? colors.dangerSoft : colors.successSoft),
        borderRadius: BorderRadius.circular(AppRadius.field + 2),
        border: Border.all(
            color: known ? Colors.transparent : colors.border, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            loss ? 'Loss' : 'Profit',
            style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              known ? formatTzs(profit) : '—',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
          if (known)
            Text(
              '${(profit / p * 100).round()}% of price',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: color),
            ),
        ],
      ),
    );
  }
}

class _BarcodeCard extends StatelessWidget {
  final TextEditingController controller;
  final bool isEdit;
  final bool printLabel;
  final ValueChanged<bool> onPrintLabelChanged;
  final VoidCallback onScan;
  final VoidCallback onGenerate;
  final VoidCallback? onPrintNow;

  const _BarcodeCard({
    required this.controller,
    required this.isEdit,
    required this.printLabel,
    required this.onPrintLabelChanged,
    required this.onScan,
    required this.onGenerate,
    required this.onPrintNow,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final code = value.text.trim();
          final inStore = BarcodeGenerator.isInStoreCode(code);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _CardTitle('Barcode'),
              TextFormField(
                controller: controller,
                keyboardType: TextInputType.number,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: colors.textPrimary,
                ),
                decoration: _boxDecoration(
                  colors,
                  label: 'Barcode number',
                  hint: 'Scan or type',
                  suffixIcon: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Tooltip(
                      message: 'Scan barcode with camera',
                      child: Material(
                        color: AppTheme.primaryColor,
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.chip),
                          onTap: onScan,
                          child: const SizedBox.square(
                            dimension: 44,
                            child: Icon(Icons.qr_code_scanner_rounded,
                                color: Colors.white, size: 22),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (code.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 10, 0, 0),
                  child: Text(
                    'No barcode? Leave it empty and an in-store code is '
                    'created when you save.',
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ),
              if (inStore) ...[
                const SizedBox(height: 12),
                Container(
                  color: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  // White so the preview stays scannable in dark mode.
                  child: BarcodeWidget(
                    barcode: Barcode.ean13(),
                    data: code,
                    height: 70,
                    style: const TextStyle(color: Colors.black, fontSize: 12),
                  ),
                ),
              ],
              if (!isEdit && (code.isEmpty || inStore))
                SwitchListTile.adaptive(
                  value: printLabel,
                  onChanged: onPrintLabelChanged,
                  contentPadding: const EdgeInsets.only(left: 6),
                  title: Text(
                    'Print label after saving',
                    style: TextStyle(fontSize: 15, color: colors.textPrimary),
                  ),
                ),
              Wrap(
                spacing: 4,
                children: [
                  if (code.isNotEmpty || !isEdit)
                    TextButton.icon(
                      onPressed: onGenerate,
                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                      label: Text(code.isEmpty
                          ? 'Generate one now'
                          : 'Replace with in-store code'),
                    ),
                  if (onPrintNow != null)
                    TextButton.icon(
                      onPressed: onPrintNow,
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text('Print label'),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StockCard extends StatelessWidget {
  final bool track;
  final TextEditingController controller;
  final String unit;
  final ValueChanged<bool> onTrackChanged;

  const _StockCard({
    required this.track,
    required this.controller,
    required this.unit,
    required this.onTrackChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(18, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            value: track,
            onChanged: onTrackChanged,
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Track stock',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            subtitle: Text(
              track
                  ? 'Goes down with every sale; you are warned when it runs low.'
                  : 'Not counted: can always be sold (services, loose goods).',
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
          ),
          if (track)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 8, 12),
              child: TextFormField(
                controller: controller,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
                decoration: _boxDecoration(
                  colors,
                  label: 'In stock now',
                  hint: 'e.g. 24',
                  suffix: unit,
                ),
                validator: (v) => int.tryParse(v?.trim() ?? '') == null
                    ? 'Enter how many you have'
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  final bool isEdit;
  final VoidCallback onSave;
  final VoidCallback onSaveAndNew;

  const _SaveBar({
    required this.isEdit,
    required this.onSave,
    required this.onSaveAndNew,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              if (!isEdit) ...[
                // "Save & new" is the longer label; give it more room.
                Expanded(
                  flex: 6,
                  child: AppButton(
                    label: 'Save & new',
                    style: AppButtonStyle.secondary,
                    height: 56,
                    onPressed: onSaveAndNew,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                flex: isEdit ? 1 : 5,
                child: AppButton(
                  label: isEdit ? 'Save changes' : 'Save',
                  height: 56,
                  onPressed: onSave,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
