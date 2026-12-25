import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../onboarding/onboarding.dart';
import '../../../product/presentation/product_catalog.dart';
import '../../domain/entities/shop.dart';
import '../bloc/shop_bloc.dart';
import '../widgets/shop_fields.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';

part 'shop_details_desktop.dart';

/// Shop name and contacts, what it sells, ways to pay, VAT and the receipt
/// footer. Route: /shop.
class ShopDetailsPage extends StatefulWidget implements DesktopLayout {
  const ShopDetailsPage({super.key});

  @override
  State<ShopDetailsPage> createState() => _ShopDetailsPageState();
}

class _ShopDetailsPageState extends State<ShopDetailsPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address1 = TextEditingController();
  final _address2 = TextEditingController();
  final _footer = TextEditingController();
  final _tin = TextEditingController();
  final _vrn = TextEditingController();
  PaymentChoices _payments = PaymentChoices();
  bool _paymentsTouched = false;
  String _business = '';
  bool _vat = false;
  Shop? _shop;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final state = context.read<ShopBloc>().state;
    if (state is ShopLoaded) {
      _fill(state.shop);
    } else {
      context.read<ShopBloc>().add(LoadShopEvent());
    }
    for (final c in [_name, _tin]) {
      c.addListener(() => setState(() {}));
    }
  }

  void _fill(Shop shop) {
    _shop = shop;
    _name.text = shop.name;
    _phone.text = shop.phoneNumber;
    _address1.text = shop.addressLine1;
    _address2.text = shop.addressLine2;
    _footer.text = shop.footerText;
    _tin.text = shop.tin;
    _vrn.text = shop.vrn;
    _business = shop.businessType;
    _vat = shop.vatRegistered;
    _payments.dispose();
    _payments = PaymentChoices.of(shop);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _phone,
      _address1,
      _address2,
      _footer,
      _tin,
      _vrn
    ]) {
      c.dispose();
    }
    _payments.dispose();
    super.dispose();
  }

  bool get _valid =>
      _name.text.trim().isNotEmpty && (!_vat || validTin(_tin.text));

  Future<void> _pickBusiness() async {
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('What do you sell?'),
      selected: _business,
      searchHint: tr('Search'),
      options: [
        for (final t in BusinessTypes.all)
          PickerOption(t.name, t.label, icon: t.icon),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _business = picked);
  }

  Future<void> _save() async {
    if (!_valid || _saving) return;
    setState(() => _saving = true);
    final base = _shop ?? const Shop();
    final shop = base.copyWith(
      name: _name.text.trim(),
      phoneNumber: _phone.text.trim(),
      addressLine1: _address1.text.trim(),
      addressLine2: _address2.text.trim(),
      footerText: _footer.text.trim(),
      businessType: _business,
      // A shop that never chose keeps offering every method until the
      // owner changes something here.
      paymentMethods: _paymentsTouched || base.paymentMethods != null
          ? _payments.paymentMethods
          : null,
      lipaNumbers: _payments.lipaNumbers,
      vatRegistered: _vat,
      tin: _vat ? _tin.text.trim() : '',
      vrn: _vat ? _vrn.text.trim() : '',
    );
    context.read<ShopBloc>().add(UpdateShopEvent(shop));
    if (_business != base.businessType) {
      for (final c
          in BusinessTypes.byName(_business)?.localCategories ?? const []) {
        await ProductCatalogPrefs.addCategory(c);
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('Shop details saved')),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
    if (context.canPop()) {
      context.pop();
    } else if (!DesktopScope.of(context)) {
      context.go('/manage');
    }
  }

  /// Name, phone, address and what the shop sells.
  List<Widget> _mainFields(PosColors colors, BusinessType? type) => [
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: shopField(
                              context, tr('Shop name'), tr('e.g. Mama Neema Shop'),
                              icon: Icons.storefront_outlined)
                          .copyWith(
                        errorText: _name.text.trim().isEmpty
                            ? tr('Your shop needs a name')
                            : null,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: shopField(
                          context, tr('Phone'), 'e.g. 0712 345 678',
                          icon: Icons.call_outlined),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _address1,
                      textCapitalization: TextCapitalization.words,
                      decoration: shopField(
                          context, tr('Area'), tr('e.g. Kariakoo, Dar es Salaam'),
                          icon: Icons.place_outlined),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _address2,
                      textCapitalization: TextCapitalization.words,
                      decoration: shopField(context, tr('Street or landmark'),
                          tr('Optional, e.g. Opposite the market'),
                          icon: Icons.signpost_outlined),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    MenuGroup(children: [
                      MenuTile(
                        icon: type?.icon ?? Icons.category_outlined,
                        title: tr('What you sell'),
                        value: _business.isEmpty ? tr('Choose') : _business,
                        onTap: _pickBusiness,
                      ),
                    ]),
      ];

  /// Which ways to pay checkout offers.
  List<Widget> _paymentPart(PosColors colors) => [
                    if (_shop?.paymentMethods == null && !_paymentsTouched)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                        child: Text(
                          tr('Checkout shows every way to pay. Turn on your '
                          'mobile money networks to add Lipa numbers to '
                          'receipts.'),
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.35,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    PaymentOptions(
                      choices: _payments,
                      onChanged: () => setState(() => _paymentsTouched = true),
                    ),
      ];

  Widget _vatPart() => VatOptions(
                      registered: _vat,
                      tin: _tin,
                      vrn: _vrn,
                      onChanged: (v) => setState(() => _vat = v),
                    );

  Widget _footerField() => TextField(
                      controller: _footer,
                      maxLines: 2,
                      inputFormatters: [LengthLimitingTextInputFormatter(150)],
                      textCapitalization: TextCapitalization.sentences,
                      decoration: shopField(context, tr('Bottom of the receipt'),
                          tr('e.g. Asante, karibu tena!')),
                    );

  void _set(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopShopDetails(this);
    final colors = PosColors.of(context);
    final type = BusinessTypes.byName(_business);
    return BlocListener<ShopBloc, ShopState>(
      listenWhen: (_, s) => s is ShopLoaded && _shop == null,
      listener: (_, s) => setState(() => _fill((s as ShopLoaded).shop)),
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
                onPressed: _valid && !_saving ? _save : null,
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
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go('/manage'),
                      icon: Icon(AppIcons.back,
                          size: 26, color: colors.textPrimary),
                    ),
                    Expanded(
                      child: Text(
                        tr('Shop details'),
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
                      AppSpacing.lg, 8, AppSpacing.lg, AppSpacing.xl),
                  children: [
                    ..._mainFields(colors, type),
                    SectionTitle(tr('Ways to pay')),
                    ..._paymentPart(colors),
                    SectionTitle(tr('VAT')),
                    _vatPart(),
                    SectionTitle(tr('Receipt message')),
                    _footerField(),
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
