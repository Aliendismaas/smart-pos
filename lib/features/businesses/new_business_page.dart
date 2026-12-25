import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/data/businesses.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../inventory/presentation/widgets/inventory_widgets.dart';
import '../onboarding/onboarding.dart';
import '../product/presentation/product_catalog.dart';
import '../shop/data/repositories/shop_repository_impl.dart';
import '../shop/domain/entities/shop.dart';
import '../shop/presentation/bloc/shop_bloc.dart';
import '../shop/presentation/widgets/shop_fields.dart';
import 'business_choice.dart';
import '../../core/utils/go_back.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/window_parts.dart';

part 'new_business_desktop.dart';

/// Registers one more business for the same owner. It opens right away, next
/// to the ones already on this phone. Route: /businesses/new.
class NewBusinessPage extends StatefulWidget implements DesktopLayout {
  const NewBusinessPage({super.key});

  @override
  State<NewBusinessPage> createState() => _NewBusinessPageState();
}

class _NewBusinessPageState extends State<NewBusinessPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _area = TextEditingController();
  String _type = '';
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Most owners answer the same phone for all their shops.
    final shop = context.read<ShopBloc>().state;
    if (shop is ShopLoaded) _phone.text = shop.shop.phoneNumber;
    _name.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _area]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickType() async {
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('What do you sell?'),
      selected: _type,
      searchHint: tr('Search'),
      options: [
        for (final t in BusinessTypes.all)
          PickerOption(t.name, t.label, icon: t.icon),
      ],
    );
    if (picked != null && mounted) setState(() => _type = picked);
  }

  Future<void> _add() async {
    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    if (Businesses.all.any((b) => b.name.toLowerCase() == name.toLowerCase())) {
      setState(() => _error =
          tr('You already have a business with this name. Use another name.'));
      return;
    }
    if (!await leaveCart(context) || !mounted) return;
    setState(() {
      _working = true;
      _error = null;
    });
    final shop = Shop(
      name: name,
      phoneNumber: _phone.text.trim(),
      addressLine1: _area.text.trim(),
      businessType: _type,
      footerText: tr('Thank you for shopping with us!'),
    );
    final categories = BusinessTypes.byName(_type)?.localCategories ?? const [];
    final result = await SyncService.addBusiness(
      name: name,
      phone: shop.phoneNumber,
      // Saved in the new business before its first sync, which sends it.
      prepare: () async {
        await ShopRepositoryImpl().updateShop(shop);
        for (final c in categories) {
          await ProductCatalogPrefs.addCategory(c);
        }
      },
    );
    if (!mounted) return; // The new business is open.
    setState(() {
      _working = false;
      if (!result.success) _error = result.message;
    });
  }

  void _set(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopNewBusiness(this);
    final colors = PosColors.of(context);
    final type = BusinessTypes.byName(_type);
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // By the button, so it's seen however far the form is
              // scrolled.
              Reveal(
                visible: _error != null,
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.dangerSoft,
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                  ),
                  child: Text(
                    _error ?? '',
                    style: TextStyle(
                        fontSize: 14, height: 1.4, color: colors.textPrimary),
                  ),
                ),
              ),
              AppButton(
                key: const ValueKey('create-business'),
                label: _working ? tr('Please wait…') : tr('Add and open'),
                icon: Icons.add_business_outlined,
                onPressed: _working || _name.text.trim().isEmpty ? null : _add,
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Add a business')),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  const _TrialCard(),
                  const SizedBox(height: AppSpacing.lg),
                  TextField(
                    key: const ValueKey('business-name'),
                    controller: _name,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.words,
                    decoration: shopField(
                            context, tr('Business name'), tr('e.g. Asha Salon'),
                            icon: Icons.storefront_outlined)
                        .copyWith(counterText: ''),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    key: const ValueKey('business-phone'),
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: shopField(context, tr('Phone (optional)'), '',
                        icon: Icons.phone_outlined),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    key: const ValueKey('business-area'),
                    controller: _area,
                    textCapitalization: TextCapitalization.words,
                    decoration: shopField(context, tr('Area (optional)'),
                        tr('e.g. Kariakoo, Dar es Salaam'),
                        icon: Icons.place_outlined),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  MenuGroup(children: [
                    MenuTile(
                      key: const ValueKey('business-type'),
                      icon: type?.icon ?? Icons.category_outlined,
                      title: tr('What do you sell?'),
                      subtitle: type?.label ??
                          tr('Choose to start with product categories'),
                      onTap: _pickType,
                    ),
                  ]),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    tr('Set up its payment numbers, staff and PINs after it '
                        'opens. Staff of your other businesses are not added.'),
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrialCard extends StatelessWidget {
  const _TrialCard();

  @override
  Widget build(BuildContext context) {
    return HeroCard(
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.celebration_outlined,
                color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Starts with a free trial'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('After that it has its own subscription. Your other '
                      'businesses stay as they are.'),
                  style: const TextStyle(
                      color: Colors.white, fontSize: 14, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
