import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../product/presentation/product_catalog.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import '../../shop/domain/entities/shop.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../../shop/presentation/widgets/shop_fields.dart';
import '../onboarding.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language_picker.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/services/google_auth.dart';
import '../../account/google_button.dart';
import '../../account/google_flow.dart';
import '../../subscription/connect_page.dart';

/// First-run setup: welcome, shop details, what it sells, how customers
/// pay, VAT, then the shop's online account (Continue with Google), which
/// starts the free trial. Route: /welcome.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  static const _steps = 6;
  final _pages = PageController();
  int _step = 0;

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _area = TextEditingController();
  String _business = '';
  final _payments = PaymentChoices()..methods.add(SaleTransaction.payLater);
  bool? _vat;
  final _tin = TextEditingController();
  final _vrn = TextEditingController();
  bool _saving = false;
  bool _shopSaved = false;
  String _server = SyncService.serverUrl;
  String? _accountError;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _tin]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    for (final c in [_name, _phone, _area, _tin, _vrn]) {
      c.dispose();
    }
    _payments.dispose();
    super.dispose();
  }

  bool get _canContinue => switch (_step) {
        1 => _name.text.trim().isNotEmpty,
        2 => _business.isNotEmpty,
        4 => _vat == false || (_vat == true && validTin(_tin.text)),
        _ => true,
      };

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
    _pages.animateToPage(step,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic);
  }

  /// Saves the shop on this phone (once), then signs in with Google. The
  /// account is made with the shop's name, and set-up is done.
  Future<void> _finish() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _accountError = null;
    });
    if (!_shopSaved) {
      await _saveShop();
      _shopSaved = true;
    }
    if (!mounted) return;
    if (!GoogleAuth.available) {
      setState(() => _saving = false);
      context.push('/account?from=welcome');
      return;
    }
    final result = await continueWithGoogle(
      context,
      serverUrl: _server,
      businessName: _name.text.trim(),
      phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (result != null && !result.success) _accountError = result.message;
    });
    if (result == null || !result.success) return;
    await Onboarding.markDone();
    if (!mounted) return;
    showSuccessBurst(context,
        title: tr('Account created'), subtitle: SyncService.businessName);
    context.go('/home');
  }

  Future<void> _saveShop() async {
    final bloc = context.read<ShopBloc>();
    final current = bloc.state is ShopLoaded
        ? (bloc.state as ShopLoaded).shop
        : Shop(footerText: tr('Thank you for shopping with us!'));
    final shop = current.copyWith(
      name: _name.text.trim(),
      phoneNumber: _phone.text.trim(),
      addressLine1: _area.text.trim(),
      businessType: _business,
      paymentMethods: _payments.paymentMethods,
      lipaNumbers: _payments.lipaNumbers,
      vatRegistered: _vat ?? false,
      tin: _vat == true ? _tin.text.trim() : '',
      vrn: _vat == true ? _vrn.text.trim() : '',
    );
    bloc.add(UpdateShopEvent(shop));
    for (final c
        in BusinessTypes.byName(_business)?.localCategories ?? const []) {
      await ProductCatalogPrefs.addCategory(c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final titles = [
      '',
      tr('About your shop'),
      tr('What do you sell?'),
      tr('How do customers pay?'),
      tr('Are you registered for VAT?'),
      tr('Create your free account'),
    ];
    final last = _step == _steps - 1;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) _go(_step - 1);
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: SafeArea(
          child: Column(
            children: [
              if (_step > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: tr('Back'),
                        onPressed: () => _go(_step - 1),
                        icon: Icon(AppIcons.back,
                            size: 26, color: colors.textPrimary),
                      ),
                      Expanded(
                        child: Text(
                          titles[_step],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 24,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    const _Welcome(),
                    _ShopStep(name: _name, phone: _phone, area: _area),
                    _SellStep(
                      selected: _business,
                      onSelect: (t) => setState(() => _business = t),
                    ),
                    _PayStep(
                      choices: _payments,
                      onChanged: () => setState(() {}),
                    ),
                    _VatStep(
                      registered: _vat,
                      tin: _tin,
                      vrn: _vrn,
                      onChanged: (v) => setState(() => _vat = v),
                    ),
                    _AccountStep(
                      server: _server,
                      onServer: (v) => setState(() => _server = v),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page, 8, AppSpacing.page, 16),
                child: Column(
                  children: [
                    if (_step > 0) ...[
                      _Dots(count: _steps - 1, index: _step - 1),
                      const SizedBox(height: 14),
                    ],
                    if (last && _accountError != null) ...[
                      Text(
                        _accountError!,
                        key: const ValueKey('onboarding-account-error'),
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colors.danger),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (last && !GoogleAuth.available)
                      AppButton(
                        label: tr('Create account with email'),
                        onPressed: _saving ? null : _finish,
                      )
                    else if (last)
                      GoogleButton(onPressed: _finish, busy: _saving)
                    else
                      AppButton(
                        label: _step == 0 ? tr('Get started') : tr('Continue'),
                        onPressed:
                            !_canContinue ? null : () => _go(_step + 1),
                      ),
                    if (_step == 0) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () =>
                            context.push('/account?mode=signin&from=welcome'),
                        child: Text(
                          tr('I already have an account'),
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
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

class _Dots extends StatelessWidget {
  final int count;
  final int index;

  const _Dots({required this.count, required this.index});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      label: tr('Step {index} of {count}', {'index': index + 1, 'count': count}),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 26 : 7,
              height: 7,
              decoration: BoxDecoration(
                color: i == index ? AppTheme.primaryColor : colors.border,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget floating(IconData icon, Color color, Color background) => Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(AppRadius.tile),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: IconChip(icon: icon, color: color, background: background),
        );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(height: 12),
              const Align(
                alignment: Alignment.centerRight,
                child: LanguageSwitch(),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: 260,
                height: 220,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 200,
                      height: 200,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.accentSoft,
                      ),
                    ),
                    Container(
                      width: 116,
                      height: 116,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF6C63FF), Color(0xFF3B34B8)],
                        ),
                        borderRadius: BorderRadius.circular(32),
                      ),
                      child: const Icon(Icons.storefront_rounded,
                          size: 60, color: Colors.white),
                    ),
                    Positioned(
                      left: 0,
                      top: 18,
                      child: floating(Icons.receipt_long_rounded,
                          colors.success, colors.successSoft),
                    ),
                    Positioned(
                      right: 0,
                      top: 48,
                      child: floating(Icons.inventory_2_outlined,
                          colors.warning, colors.warningSoft),
                    ),
                    Positioned(
                      left: 22,
                      bottom: 0,
                      child: floating(Icons.phone_android_rounded,
                          colors.accent, colors.accentSoft),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Text(
                'Trezora',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Sell, track your stock and know your profit, '
                'right from your phone.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.4,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (icon, label) in [
                    (Icons.point_of_sale_rounded, tr('Sales')),
                    (Icons.inventory_2_outlined, tr('Stock')),
                    (Icons.handshake_outlined, tr('Credit')),
                  ])
                    StatusTag(
                      label: label,
                      icon: icon,
                      color: colors.accent,
                      background: colors.accentSoft,
                    ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepNote extends StatelessWidget {
  final String text;

  const _StepNote(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          height: 1.4,
          color: PosColors.of(context).textSecondary,
        ),
      ),
    );
  }
}

class _ShopStep extends StatelessWidget {
  final TextEditingController name;
  final TextEditingController phone;
  final TextEditingController area;

  const _ShopStep({
    required this.name,
    required this.phone,
    required this.area,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.page, 4, AppSpacing.page, AppSpacing.lg),
      children: [
        _StepNote(tr('This goes at the top of your receipts. '
            'You can change it later in Shop details.')),
        TextField(
          controller: name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: shopField(context, tr('Shop name'), tr('e.g. Mama Neema Shop'),
              icon: Icons.storefront_outlined),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          decoration: shopField(
              context, tr('Phone (optional)'), 'e.g. 0712 345 678',
              icon: Icons.call_outlined),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: area,
          textCapitalization: TextCapitalization.words,
          decoration: shopField(
              context, tr('Area (optional)'), tr('e.g. Kariakoo, Dar es Salaam'),
              icon: Icons.place_outlined),
        ),
      ],
    );
  }
}

class _SellStep extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onSelect;

  const _SellStep({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.page, 4, AppSpacing.page, 0),
          sliver: SliverToBoxAdapter(
            child: _StepNote(tr('We\'ll set up product categories to match.')),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.page, 0, AppSpacing.page, AppSpacing.lg),
          sliver: SliverGrid.builder(
            itemCount: BusinessTypes.all.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 60 + 44 * scale.clamp(1.0, 1.4),
            ),
            itemBuilder: (context, i) {
              final t = BusinessTypes.all[i];
              final on = t.name == selected;
              return Material(
                color: on ? colors.accentSoft : colors.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                  side: BorderSide(
                    color: on ? colors.accent : colors.border,
                    width: on ? 1.6 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelect(t.name),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconChip(
                              icon: t.icon,
                              size: 36,
                              iconSize: 20,
                              color: on ? Colors.white : null,
                              background: on ? AppTheme.primaryColor : null,
                            ),
                            const Spacer(),
                            if (on)
                              Icon(Icons.check_circle_rounded,
                                  size: 22, color: colors.accent),
                          ],
                        ),
                        const Spacer(),
                        Text(
                          t.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: on ? colors.accent : colors.textPrimary,
                          ),
                        ),
                        Text(
                          t.otherLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PayStep extends StatelessWidget {
  final PaymentChoices choices;
  final VoidCallback onChanged;

  const _PayStep({required this.choices, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.page, 4, AppSpacing.page, AppSpacing.lg),
      children: [
        _StepNote(tr('Checkout will only show these. '
            'Lipa numbers are printed on receipts.')),
        PaymentOptions(choices: choices, onChanged: onChanged),
      ],
    );
  }
}

/// Last step: the online account. Google sign-in starts the free trial.
class _AccountStep extends StatelessWidget {
  final String server;
  final ValueChanged<String> onServer;

  const _AccountStep({required this.server, required this.onServer});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.page, 4, AppSpacing.page, AppSpacing.lg),
      children: [
        _StepNote(GoogleAuth.available
            ? tr('Your shop is kept safe in an online account. Sign in '
                'with Google to start your free trial.')
            : tr('Your shop is kept safe in an online account. Create one '
                'to start your free trial.')),
        const AccountBenefits(),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: ServerAddressRow(value: server, onChanged: onServer),
        ),
      ],
    );
  }
}

class _VatStep extends StatelessWidget {
  final bool? registered;
  final TextEditingController tin;
  final TextEditingController vrn;
  final ValueChanged<bool> onChanged;

  const _VatStep({
    required this.registered,
    required this.tin,
    required this.vrn,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.page, 4, AppSpacing.page, AppSpacing.lg),
      children: [
        _StepNote(tr('Most small shops are not. You can change this '
            'later in Shop details.')),
        VatOptions(
          registered: registered,
          tin: tin,
          vrn: vrn,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
