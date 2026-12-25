import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../help/tips.dart';

/// A kind of shop, with categories to start its product list with.
class BusinessType {
  final String name;

  /// Swahili name, shown under [name].
  final String swahili;
  final IconData icon;
  final List<String> categories;

  const BusinessType(this.name, this.swahili, this.icon, this.categories);

  /// The name in the app's language, and in the other one.
  String get label => L10n.isSwahili ? swahili : name;
  String get otherLabel => L10n.isSwahili ? name : swahili;

  /// Starter categories in the app's language.
  List<String> get localCategories => [for (final c in categories) tr(c)];
}

class BusinessTypes {
  static const all = [
    BusinessType(
        'Grocery', 'Duka la rejareja', Icons.local_grocery_store_outlined, [
      'Drinks',
      'Flour & grains',
      'Cooking oil',
      'Sugar & salt',
      'Snacks',
      'Soap & cleaning',
      'Toiletries',
      'Airtime',
    ]),
    BusinessType('Wholesale', 'Jumla', Icons.inventory_2_outlined, [
      'Drinks',
      'Food',
      'Soap & cleaning',
      'Toiletries',
    ]),
    BusinessType('Pharmacy', 'Duka la dawa', Icons.medication_outlined, [
      'Medicines',
      'Pain relief',
      'Vitamins',
      'First aid',
      'Baby care',
      'Personal care',
    ]),
    BusinessType('Hardware', 'Vifaa vya ujenzi', Icons.hardware_outlined, [
      'Cement',
      'Paint',
      'Plumbing',
      'Electrical',
      'Tools',
      'Nails & screws',
      'Roofing',
    ]),
    BusinessType('Clothing', 'Nguo na viatu', Icons.checkroom_outlined, [
      'Men',
      'Women',
      'Children',
      'Shoes',
      'Kitenge & kanga',
      'Accessories',
    ]),
    BusinessType('Electronics', 'Simu na vifaa', Icons.smartphone_outlined, [
      'Phones',
      'Chargers & cables',
      'Earphones',
      'Accessories',
      'Airtime & bundles',
    ]),
    BusinessType(
        'Cosmetics', 'Vipodozi', Icons.face_retouching_natural_outlined, [
      'Hair',
      'Skin care',
      'Make-up',
      'Perfume',
    ]),
    BusinessType('Stationery', 'Vifaa vya shule', Icons.edit_note_rounded, [
      'Books',
      'Pens & pencils',
      'Paper',
      'Printing & copies',
      'School supplies',
    ]),
    BusinessType('Restaurant', 'Mgahawa', Icons.restaurant_outlined, [
      'Breakfast',
      'Lunch',
      'Snacks',
      'Drinks',
    ]),
    BusinessType('Bar & drinks', 'Baa na vinywaji', Icons.local_bar_outlined, [
      'Beer',
      'Soft drinks',
      'Spirits',
      'Wine',
      'Water',
    ]),
    BusinessType('Bakery', 'Mikate', Icons.bakery_dining_outlined, [
      'Bread',
      'Cakes',
      'Pastries',
      'Drinks',
    ]),
    BusinessType('Fruits & veg', 'Matunda na mboga', Icons.eco_outlined, [
      'Fruits',
      'Vegetables',
      'Grains',
      'Spices',
    ]),
    BusinessType('Butcher', 'Bucha', Icons.set_meal_outlined, [
      'Beef',
      'Goat',
      'Chicken',
      'Fish',
    ]),
    BusinessType('Salon', 'Saluni na kinyozi', Icons.content_cut_rounded, [
      'Services',
      'Hair products',
      'Nails',
    ]),
    BusinessType('Spare parts', 'Vipuri', Icons.two_wheeler_outlined, [
      'Motorcycle parts',
      'Car parts',
      'Oil & lubricants',
      'Tyres',
      'Batteries',
    ]),
    BusinessType('Agrovet', 'Pembejeo za kilimo', Icons.agriculture_outlined, [
      'Seeds',
      'Fertiliser',
      'Pesticides',
      'Animal feed',
      'Vet medicines',
    ]),
    BusinessType('Other', 'Nyingine', Icons.storefront_outlined, []),
  ];

  static BusinessType? byName(String name) {
    for (final t in all) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// A mobile money network a shop can take payments on.
class MobileNetwork {
  final String name;
  final String hint;

  const MobileNetwork(this.name, this.hint);

  static const all = [
    MobileNetwork('M-Pesa', 'Vodacom'),
    MobileNetwork('Mixx by Yas', 'Tigo Pesa'),
    MobileNetwork('Airtel Money', 'Airtel'),
    MobileNetwork('HaloPesa', 'Halotel'),
  ];
}

/// Whether first-run setup is done, and the Home set-up checklist.
class Onboarding {
  static const doneKey = 'onboarding_done';
  static const checklistHiddenKey = 'setup_checklist_hidden';

  static Box? get _settings => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  /// True for a brand-new install. Shops that already have a saved shop or
  /// products or sales (from before onboarding existed) skip it.
  static bool get needed {
    final settings = _settings;
    if (settings == null || settings.get(doneKey) == true) return false;
    final hasShop = HiveDatabase.isOpen(HiveDatabase.shopBoxName) &&
        HiveDatabase.shopBox.isNotEmpty;
    final hasProducts = HiveDatabase.isOpen(HiveDatabase.productBoxName) &&
        HiveDatabase.productBox.isNotEmpty;
    final hasSales = HiveDatabase.isOpen(HiveDatabase.salesBoxName) &&
        HiveDatabase.salesBox.isNotEmpty;
    return !hasShop && !hasProducts && !hasSales;
  }

  /// Set-up is finished: from here on each screen explains itself once.
  static Future<void> markDone() async {
    await _settings?.put(doneKey, true);
    await Tips.start();
  }

  static bool get checklistHidden => _settings?.get(checklistHiddenKey) == true;

  static Future<void> hideChecklist() async =>
      _settings?.put(checklistHiddenKey, true);
}
