import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../inventory/presentation/inventory_cubit.dart';
import '../../../inventory/presentation/widgets/expiry_widgets.dart';
import '../../../staff/staff.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/barcode_generator.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';
import '../photo_tools.dart';
import '../product_catalog.dart';
import '../widgets/product_thumb.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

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
  final _wholesale = TextEditingController();
  final _mrp = TextEditingController();
  final _packSize = TextEditingController();
  final _packPrice = TextEditingController();
  final _shelf = TextEditingController();
  final _description = TextEditingController();
  final _nameFocus = FocusNode();

  /// Also sold by the pack, and what the pack is called.
  bool _hasPack = false;
  String _packName = 'Box';

  List<TextEditingController> get _controllers => [
        _name, _price, _cost, _barcode, _stock, _wholesale, _mrp,
        _packSize, _packPrice, _shelf, _description,
      ];

  String _unit = Product.defaultUnit;
  String _category = '';
  String? _imagePath;

  /// A photo added on this visit: the cropped photo and, once ready, the
  /// version with the background removed. The one not chosen is deleted.
  String? _originalPhoto;
  String? _cutoutPhoto;
  bool _removingBackground = false;
  CutoutProblem? _cutoutProblem;
  bool _saved = false;
  bool _trackStock = false;

  /// Expiry date of the opening stock of a new product.
  DateTime? _expiry;
  String _batchNo = '';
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
      _stock.text = p.trackStock ? plainQty(p.stock) : '';
      _wholesale.text = p.wholesalePrice > 0 ? _plain.format(p.wholesalePrice) : '';
      _mrp.text = p.mrp > 0 ? _plain.format(p.mrp) : '';
      _hasPack = p.hasPack;
      if (p.packName.isNotEmpty) _packName = p.packName;
      _packSize.text = p.hasPack ? plainQty(p.packSize) : '';
      _packPrice.text = p.packPrice > 0 ? _plain.format(p.packPrice) : '';
      _shelf.text = p.shelf;
      _description.text = p.description;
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
    for (final c in _controllers) {
      c.dispose();
    }
    _nameFocus.dispose();
    // Left without saving: this visit's photos aren't used.
    if (!_saved) _forgetNewPhotos();
    super.dispose();
  }

  /// Deletes this visit's photo files, except [keep].
  void _forgetNewPhotos({String? keep}) {
    for (final p in [_originalPhoto, _cutoutPhoto]) {
      if (p != null && p != keep) ProductPhotos.delete(p);
    }
    _originalPhoto = null;
    _cutoutPhoto = null;
    _cutoutProblem = null;
    _removingBackground = false;
  }

  Future<void> _removeBackground(String original) async {
    setState(() {
      _removingBackground = true;
      _cutoutProblem = null;
    });
    final result = await PhotoTools.removeBackground(original);
    // Gone, or another photo was chosen meanwhile.
    if (!mounted || _originalPhoto != original) {
      if (result.ok) ProductPhotos.delete(result.path);
      return;
    }
    setState(() {
      _removingBackground = false;
      if (result.ok) {
        _cutoutPhoto = result.path;
        _imagePath = result.path;
      } else {
        _cutoutProblem = result.problem;
      }
    });
  }

  void _useOriginal(bool original) {
    Haptics.select();
    setState(() => _imagePath = original ? _originalPhoto : _cutoutPhoto);
  }

  Widget? _photoNote(PosColors colors) {
    if (_originalPhoto == null) return null;
    Widget link(String label, VoidCallback onTap) => TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 36),
          ),
          child: Text(label,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        );
    Widget label(IconData icon, String text, Color color) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(text,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: color)),
            ),
          ],
        );
    final List<Widget> parts;
    if (_removingBackground) {
      parts = [
        SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
              strokeWidth: 2, color: colors.accent),
        ),
        const SizedBox(width: 8),
        Text(tr('Removing background…'),
            style: TextStyle(fontSize: 15, color: colors.textSecondary)),
      ];
    } else if (_cutoutPhoto != null && _imagePath == _cutoutPhoto) {
      parts = [
        label(Icons.auto_awesome_rounded, tr('Background removed'),
            colors.success),
        link(tr('Use original'), () => _useOriginal(true)),
      ];
    } else if (_cutoutPhoto != null) {
      parts = [
        label(Icons.image_outlined, tr('Original photo'), colors.textSecondary),
        link(tr('Remove background'), () => _useOriginal(false)),
      ];
    } else {
      final original = _originalPhoto!;
      parts = switch (_cutoutProblem) {
        CutoutProblem.noProduct => [
            label(Icons.info_outline_rounded,
                tr('No product found to cut out. Keeping the photo as it is.'),
                colors.textSecondary),
          ],
        CutoutProblem.notReady => [
            label(
                Icons.cloud_download_outlined,
                tr('Background removal is still downloading. Connect to the '
                    'internet once, then'),
                colors.textSecondary),
            link(tr('Try again'), () => _removeBackground(original)),
          ],
        CutoutProblem.failed => [
            label(Icons.error_outline_rounded,
                tr("Couldn't remove the background."), colors.textSecondary),
            link(tr('Try again'), () => _removeBackground(original)),
          ],
        null => const [],
      };
    }
    if (parts.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: parts,
      ),
    );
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
      title: tr('Product photo'),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: MenuGroup(children: [
          MenuTile(
            icon: Icons.photo_camera_outlined,
            title: tr('Take photo'),
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
          ),
          MenuTile(
            icon: Icons.photo_library_outlined,
            title: tr('Choose from library'),
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
          ),
          if (_imagePath != null)
            MenuTile(
              icon: Icons.delete_outline_rounded,
              title: tr('Remove photo'),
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
      setState(() {
        _forgetNewPhotos();
        _imagePath = null;
      });
      return;
    }
    try {
      final path = await ProductPhotos.pick(source as ImageSource);
      if (path == null) return;
      if (!mounted) {
        ProductPhotos.delete(path);
        return;
      }
      setState(() {
        _forgetNewPhotos();
        _originalPhoto = path;
        _imagePath = path;
      });
      _removeBackground(path);
    } on ProductPhotoException catch (e) {
      if (mounted) _snack(e.message, error: true);
    }
  }

  Future<void> _pickCategory() async {
    var wantsNew = false;
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('Category'),
      selected: _category,
      searchHint: tr('Search categories'),
      options: [
        PickerOption('', tr('No category'), icon: Icons.block_rounded),
        for (final c in ProductCatalogPrefs.categories(_products))
          PickerOption(c, c, icon: Icons.grid_view_rounded),
      ],
      actionLabel: tr('New category'),
      onAction: () => wantsNew = true,
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _category = picked);
    } else if (wantsNew) {
      final name = await showTextPromptSheet(
        context: context,
        title: tr('New category'),
        hint: tr('e.g. Drinks'),
        actionLabel: tr('Add category'),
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
      title: tr('Sold by'),
      selected: _unit,
      searchHint: tr('Search units'),
      options: [
        for (final u in ProductCatalogPrefs.units(_products))
          PickerOption(u.name, unitLabel(u.name), icon: u.icon, tag: u.tag),
      ],
      actionLabel: tr('Add your own unit'),
      onAction: () => wantsNew = true,
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _unit = picked);
    } else if (wantsNew) {
      final name = await showTextPromptSheet(
        context: context,
        title: tr('New unit'),
        hint: tr('e.g. Crate'),
        actionLabel: tr('Add unit'),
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
      _snack(tr('Another product already uses barcode {barcode}', {'barcode': barcode}), error: true);
      return null;
    }

    final stock = _trackStock ? parseQty(_stock.text) ?? 0.0 : 0.0;
    final packSize = _hasPack ? parseQty(_packSize.text) ?? 0.0 : 0.0;
    final hasPack = _hasPack && packSize > 1;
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
      wholesalePrice: _parseMoney(_wholesale.text) ?? 0,
      mrp: _parseMoney(_mrp.text) ?? 0,
      packName: hasPack ? _packName : '',
      packSize: hasPack ? packSize : 0,
      packPrice: hasPack ? _parseMoney(_packPrice.text) ?? 0 : 0,
      shelf: _shelf.text.trim(),
      description: _description.text.trim(),
    );
  }

  void _save({bool andNew = false}) {
    final product = _buildProduct();
    if (product == null) return;
    final bloc = context.read<ProductBloc>();
    final old = widget.product;
    _forgetNewPhotos(keep: product.imagePath);
    if (!andNew) _saved = true;

    if (old != null) {
      bloc.add(UpdateProduct(product));
      if (old.imagePath != product.imagePath) {
        ProductPhotos.delete(old.imagePath);
      }
      context.pop();
      return;
    }

    bloc.add(AddProduct(product));
    final expiry = _expiry;
    if (expiry != null && product.trackStock && product.stock > 0) {
      context.read<InventoryCubit?>()?.addExpiry(
            product: product,
            quantity: product.stock,
            expiry: expiry,
            batchNo: _batchNo,
          );
    }
    if (andNew) {
      _snack(tr('Saved "{name}"', {'name': product.name}));
      // Category and unit are usually the same for the next item.
      setState(() {
        _formKey.currentState!.reset();
        for (final c in _controllers) {
          c.clear();
        }
        _hasPack = false;
        _expiry = null;
        _batchNo = '';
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

  Future<void> _editExpiry() async {
    final choice = await showExpirySheet(
      context,
      product: Product(
          id: '', name: _name.text.trim(), barcode: '', price: 0, unit: _unit),
      expiry: _expiry,
      batchNo: _batchNo,
    );
    if (choice == null || !mounted) return;
    setState(() {
      _expiry = choice.expiry;
      _batchNo = choice.batchNo;
    });
  }

  Future<void> _delete() async {
    final product = widget.product!;
    final ok = await showAppSheet<bool>(
      context: context,
      title: tr('Delete product?'),
      subtitle: tr('"{name}" goes to the recycle bin for 30 days. Past '
          'receipts keep their records.', {'name': product.name}),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: AppButton(
                label: tr('Keep'),
                style: AppButtonStyle.secondary,
                onPressed: () => Navigator.of(sheetContext).pop(false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppButton(
                label: tr('Delete'),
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
    context.pop();
  }

  // ── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final unitText = unitLabel(_unit);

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
                    tooltip: tr('Back'),
                    onPressed: () => context.pop(),
                    icon: Icon(Icons.arrow_back_ios_new_rounded,
                        size: 22, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      _isEdit ? tr('Edit product') : tr('Add product'),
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
                    photoNote: _photoNote(colors),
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
                    unit: unitText,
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
                    unit: unitText,
                    decimal: unitAllowsDecimals(_unit),
                    onTrackChanged: (v) => setState(() => _trackStock = v),
                    expiry: context.read<InventoryCubit?>() == null
                        ? null
                        : !_isEdit
                            ? ExpiryButton(
                                key: const ValueKey('opening-expiry'),
                                expiry: _expiry,
                                batchNo: _batchNo,
                                onTap: _editExpiry,
                              )
                            : StaffSession.instance.can(Permission.manageStock)
                                ? TextButton.icon(
                                    onPressed: () =>
                                        context.push('/inventory/expiry'),
                                    icon: const Icon(Icons.event_note_outlined,
                                        size: 20),
                                    label: Text(tr('Expiry dates')),
                                  )
                                : null,
                  ),
                  const SizedBox(height: 14),
                  _MoreDetailsCard(
                    initiallyOpen: _isEdit &&
                        (_wholesale.text.isNotEmpty ||
                            _mrp.text.isNotEmpty ||
                            _hasPack ||
                            _shelf.text.isNotEmpty ||
                            _description.text.isNotEmpty),
                    unit: _unit,
                    price: _price,
                    wholesale: _wholesale,
                    mrp: _mrp,
                    hasPack: _hasPack,
                    packName: _packName,
                    packSize: _packSize,
                    packPrice: _packPrice,
                    shelf: _shelf,
                    description: _description,
                    onHasPack: (v) => setState(() {
                      _hasPack = v;
                      if (v && _packSize.text.trim().isEmpty) {
                        _packSize.text = _packName == 'Dozen' ? '12' : '';
                      }
                    }),
                    onPackName: (v) => setState(() {
                      _packName = v;
                      if (v == 'Dozen') _packSize.text = '12';
                    }),
                  ),
                  if (_isEdit) ...[
                    const SizedBox(height: 14),
                    AppButton(
                      label: tr('Delete product'),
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
  final Widget? photoNote;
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
    this.photoNote,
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
              hintText: tr('Product name'),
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
                (v == null || v.trim().isEmpty) ? tr('Enter a product name') : null,
          ),
          AnimatedSize(
            duration: Motion.of(context, Motion.fast),
            child: photoNote ?? const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _PickerPill(
                  label: tr('Category'),
                  value: category.isEmpty ? tr('None') : category,
                  icon: Icons.grid_view_rounded,
                  onTap: onCategory,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PickerPill(
                  label: tr('Sold by'),
                  value: unitLabel(unit),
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
      message: hasPhoto ? tr('Change photo') : tr('Add photo'),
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
                          tr('Photo'),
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
          _CardTitle(tr('Price')),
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
              label: tr('Selling price / {unit}', {'unit': unit}),
              hint: '0',
              prefix: 'TZS  ',
            ),
            validator: (v) {
              final value = _parseMoney(v ?? '');
              if (v == null || v.trim().isEmpty) return tr('Enter the price');
              if (value == null || value < 0) return tr('Enter a valid price');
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
                    label: tr('Cost price'),
                    hint: '0',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final value = _parseMoney(v);
                    return value == null || value < 0 ? tr('Not valid') : null;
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
            loss ? tr('Loss') : tr('Profit'),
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
              tr('{p}% of price', {'p': (profit / p * 100).round()}),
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
              _CardTitle(tr('Barcode')),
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
                  label: tr('Barcode number'),
                  hint: tr('Scan or type'),
                  suffixIcon: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Tooltip(
                      message: tr('Scan barcode with camera'),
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
                    tr('No barcode? Leave it empty and an in-store code is '
                    'created when you save.'),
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
                    tr('Print label after saving'),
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
                          ? tr('Generate one now')
                          : tr('Replace with in-store code')),
                    ),
                  if (onPrintNow != null)
                    TextButton.icon(
                      onPressed: onPrintNow,
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: Text(tr('Print label')),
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
  final bool decimal;
  final ValueChanged<bool> onTrackChanged;

  /// Shown under the stock field.
  final Widget? expiry;

  const _StockCard({
    required this.track,
    required this.controller,
    required this.unit,
    required this.onTrackChanged,
    this.decimal = false,
    this.expiry,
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
              tr('Track stock'),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            subtitle: Text(
              track
                  ? tr('Goes down with every sale; you are warned when it runs low.')
                  : tr('Not counted: can always be sold (services, loose goods).'),
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
          ),
          if (track)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 8, 12),
              child: TextFormField(
                key: const ValueKey('stock-field'),
                controller: controller,
                keyboardType: decimal
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.number,
                inputFormatters: [
                  decimal
                      ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                      : FilteringTextInputFormatter.digitsOnly,
                ],
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
                decoration: _boxDecoration(
                  colors,
                  label: tr('In stock now'),
                  hint: decimal ? 'e.g. 12.5' : 'e.g. 24',
                  suffix: unit,
                ),
                validator: (v) => parseQty(v ?? '') == null
                    ? tr('Enter how many you have')
                    : null,
              ),
            ),
          if (track && expiry != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10, right: 8),
              child: Align(alignment: Alignment.centerLeft, child: expiry),
            ),
        ],
      ),
    );
  }
}

/// Wholesale price, MRP, selling by the pack, shelf and description. Closed
/// until opened, since most products don't need them.
class _MoreDetailsCard extends StatelessWidget {
  final bool initiallyOpen;
  final String unit;
  final TextEditingController price;
  final TextEditingController wholesale;
  final TextEditingController mrp;
  final bool hasPack;
  final String packName;
  final TextEditingController packSize;
  final TextEditingController packPrice;
  final TextEditingController shelf;
  final TextEditingController description;
  final ValueChanged<bool> onHasPack;
  final ValueChanged<String> onPackName;

  const _MoreDetailsCard({
    required this.initiallyOpen,
    required this.unit,
    required this.price,
    required this.wholesale,
    required this.mrp,
    required this.hasPack,
    required this.packName,
    required this.packSize,
    required this.packPrice,
    required this.shelf,
    required this.description,
    required this.onHasPack,
    required this.onPackName,
  });

  static const packNames = [
    'Box', 'Carton', 'Dozen', 'Pack', 'Packet', 'Tray', 'Bundle', 'Sack',
  ];

  static final _moneyInput = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
  ];

  Widget _money(PosColors colors, TextEditingController c, String label,
          {String? hint, Key? key}) =>
      TextFormField(
        key: key,
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: _moneyInput,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: colors.textPrimary,
        ),
        decoration: _boxDecoration(colors,
            label: label, hint: hint ?? '0', prefix: 'TZS  '),
        validator: (v) {
          if (v == null || v.trim().isEmpty) return null;
          final value = _parseMoney(v);
          return value == null || value < 0 ? tr('Not valid') : null;
        },
      );

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final unitText = unitLabel(unit);
    final small = TextStyle(fontSize: 13, color: colors.textSecondary);
    final heading = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('more-details'),
          initiallyExpanded: initiallyOpen,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.fromLTRB(0, 0, 8, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(
            tr('More details'),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          subtitle: Text(
            tr('Wholesale price, selling by the box, shelf, description'),
            style: small,
          ),
          children: [
            Text(tr('Other prices'), style: heading),
            const SizedBox(height: 10),
            _money(colors, wholesale,
                tr('Wholesale price / {unit}', {'unit': unitText}),
                key: const ValueKey('wholesale-field')),
            const SizedBox(height: 4),
            Text(
              tr('Used when the cart is switched to Wholesale.'),
              style: small,
            ),
            const SizedBox(height: 12),
            _money(colors, mrp, tr('MRP / {unit}', {'unit': unitText}),
                key: const ValueKey('mrp-field')),
            const SizedBox(height: 4),
            Text(tr('The price printed on the item, for your reference.'),
                style: small),
            const SizedBox(height: 18),
            SwitchListTile.adaptive(
              key: const ValueKey('pack-switch'),
              value: hasPack,
              onChanged: onHasPack,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Also sold by the box or pack'), style: heading),
              subtitle: Text(
                tr('Sell one {unit} or a whole pack. Stock is counted in {unit}.',
                    {'unit': unitText}),
                style: small,
              ),
            ),
            if (hasPack) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in packNames)
                    ChoiceChip(
                      key: ValueKey('pack-name-$name'),
                      label: Text(unitLabel(name)),
                      selected: packName == name,
                      showCheckmark: false,
                      selectedColor: AppTheme.primaryColor,
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: packName == name
                            ? Colors.white
                            : colors.textPrimary,
                      ),
                      onSelected: (_) => onPackName(name),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const ValueKey('pack-size-field'),
                controller: packSize,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
                decoration: _boxDecoration(
                  colors,
                  label: tr('{unit} in one {pack}',
                      {'unit': unitText, 'pack': unitLabel(packName)}),
                  hint: 'e.g. 24',
                ),
                validator: (v) {
                  final n = parseQty(v ?? '');
                  return n == null || n <= 1
                      ? tr('Enter how many are in one {pack}',
                          {'pack': unitLabel(packName)})
                      : null;
                },
              ),
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: Listenable.merge([price, packSize]),
                builder: (context, _) {
                  final p = _parseMoney(price.text) ?? 0;
                  final n = parseQty(packSize.text) ?? 0;
                  final full = p > 0 && n > 1 ? p * n : 0.0;
                  return _money(
                    colors,
                    packPrice,
                    tr('Price of one {pack}', {'pack': unitLabel(packName)}),
                    hint: full > 0 ? _plain.format(full) : '0',
                    key: const ValueKey('pack-price-field'),
                  );
                },
              ),
              const SizedBox(height: 4),
              Text(
                tr('Leave empty to charge the full price of every {unit}.',
                    {'unit': unitText}),
                style: small,
              ),
            ],
            const SizedBox(height: 18),
            TextFormField(
              key: const ValueKey('shelf-field'),
              controller: shelf,
              textCapitalization: TextCapitalization.characters,
              style: TextStyle(fontSize: 16, color: colors.textPrimary),
              decoration: _boxDecoration(
                colors,
                label: tr('Shelf or location'),
                hint: tr('e.g. Shelf B2'),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('description-field'),
              controller: description,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(fontSize: 16, color: colors.textPrimary),
              decoration: _boxDecoration(
                colors,
                label: tr('Description'),
                hint: tr('Size, colour, how to use…'),
              ),
            ),
          ],
        ),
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
                    label: tr('Save & new'),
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
                  label: isEdit ? tr('Save changes') : tr('Save'),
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
