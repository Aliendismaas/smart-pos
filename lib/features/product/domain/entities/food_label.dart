import 'package:equatable/equatable.dart';

/// What goes on the label of a packed food, besides the name and price.
class FoodLabel extends Equatable {
  /// True for vegetarian, false for not, null when not said.
  final bool? veg;

  /// As printed: "250 g", "1 L".
  final String netQuantity;

  /// How long it keeps after packing.
  final int? shelfLifeDays;
  final String ingredients;
  final String allergens;
  final String storage;

  /// Per 100 g, by [nutrients] key. Only what was filled in.
  final Map<String, double> nutrition;

  const FoodLabel({
    this.veg,
    this.netQuantity = '',
    this.shelfLifeDays,
    this.ingredients = '',
    this.allergens = '',
    this.storage = '',
    this.nutrition = const {},
  });

  /// In the order they are printed, with their English names.
  static const nutrients = {
    'energy': 'Energy (kcal)',
    'protein': 'Protein (g)',
    'carbohydrate': 'Carbohydrate (g)',
    'sugars': 'Total sugars (g)',
    'added_sugars': 'Added sugars (g)',
    'fat': 'Total fat (g)',
    'saturated_fat': 'Saturated fat (g)',
    'trans_fat': 'Trans fat (g)',
    'sodium': 'Sodium (mg)',
  };

  bool get isEmpty => this == const FoodLabel();

  /// Last day it is good, when packed on [packed].
  DateTime? bestBefore(DateTime packed) => shelfLifeDays == null
      ? null
      : DateTime(packed.year, packed.month, packed.day + shelfLifeDays!);

  Map<String, dynamic> toMap() => {
        if (veg != null) 'veg': veg,
        if (netQuantity.isNotEmpty) 'net_quantity': netQuantity,
        if (shelfLifeDays != null) 'shelf_life_days': shelfLifeDays,
        if (ingredients.isNotEmpty) 'ingredients': ingredients,
        if (allergens.isNotEmpty) 'allergens': allergens,
        if (storage.isNotEmpty) 'storage': storage,
        if (nutrition.isNotEmpty) 'nutrition': {...nutrition},
      };

  /// Null when there is nothing in it.
  static FoodLabel? fromMap(Object? map) {
    if (map is! Map) return null;
    final nutrition = map['nutrition'];
    final label = FoodLabel(
      veg: map['veg'] is bool ? map['veg'] as bool : null,
      netQuantity: '${map['net_quantity'] ?? ''}',
      shelfLifeDays: (map['shelf_life_days'] as num?)?.toInt(),
      ingredients: '${map['ingredients'] ?? ''}',
      allergens: '${map['allergens'] ?? ''}',
      storage: '${map['storage'] ?? ''}',
      nutrition: {
        if (nutrition is Map)
          for (final key in nutrients.keys)
            if (nutrition[key] is num) key: (nutrition[key] as num).toDouble(),
      },
    );
    return label.isEmpty ? null : label;
  }

  @override
  List<Object?> get props => [
        veg,
        netQuantity,
        shelfLifeDays,
        ingredients,
        allergens,
        storage,
        nutrition,
      ];
}
