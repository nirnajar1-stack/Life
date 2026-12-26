import 'health_parse.dart';

class MealPackageItem {
  const MealPackageItem({
    this.foodItemId,
    this.name,
    this.brand,
    required this.quantity,
    required this.servingAmount,
    required this.servingUnit,
    required this.sortOrder,
    this.baseServingAmount,
    this.baseServingUnit,
    this.baseCalories,
    this.baseProteinG,
    this.baseCarbsG,
    this.baseFatG,
    this.baseFiberG,
    this.assumptions = const [],
    this.estimatedWeightG,
    this.valuesVerified = false,
  });

  final String? foodItemId;
  final String? name;
  final String? brand;
  final double quantity;
  final double servingAmount;
  final String servingUnit;
  final int sortOrder;
  final double? baseServingAmount;
  final String? baseServingUnit;
  final double? baseCalories;
  final double? baseProteinG;
  final double? baseCarbsG;
  final double? baseFatG;
  final double? baseFiberG;
  final List<String> assumptions;
  final double? estimatedWeightG;
  final bool valuesVerified;

  bool get needsFoodCreation => foodItemId == null || foodItemId!.isEmpty;

  factory MealPackageItem.fromJson(Map<String, dynamic> json) {
    return MealPackageItem(
      foodItemId: json['food_item_id'] as String?,
      name: json['name'] as String?,
      brand: json['brand'] as String?,
      quantity: healthDouble(json['quantity']),
      servingAmount: healthDouble(json['serving_amount']),
      servingUnit: json['serving_unit'] as String,
      sortOrder: healthInt(json['sort_order']),
    );
  }

  Map<String, dynamic> toRpcJson() {
    return {
      'food_item_id': foodItemId,
      'name': name,
      'brand': brand,
      'quantity': quantity,
      'serving_amount': servingAmount,
      'serving_unit': servingUnit,
      'base_serving_amount': baseServingAmount,
      'base_serving_unit': baseServingUnit,
      'base_calories': baseCalories,
      'base_protein_g': baseProteinG,
      'base_carbs_g': baseCarbsG,
      'base_fat_g': baseFatG,
      'base_fiber_g': baseFiberG,
      'assumptions': assumptions,
      'estimated_weight_g': estimatedWeightG,
      'values_verified': valuesVerified,
    };
  }
}

class MealPackageSuggestionItem {
  const MealPackageSuggestionItem({
    this.foodItemId,
    required this.name,
    this.brand,
    required this.quantity,
    required this.servingAmount,
    required this.servingUnit,
    this.baseServingAmount,
    this.baseServingUnit,
    this.baseCalories,
    this.baseProteinG,
    this.baseCarbsG,
    this.baseFatG,
    this.baseFiberG,
    this.assumptions = const [],
    this.estimatedWeightG,
    this.valuesVerified = false,
  });

  final String? foodItemId;
  final String name;
  final String? brand;
  final double quantity;
  final double servingAmount;
  final String servingUnit;
  final double? baseServingAmount;
  final String? baseServingUnit;
  final double? baseCalories;
  final double? baseProteinG;
  final double? baseCarbsG;
  final double? baseFatG;
  final double? baseFiberG;
  final List<String> assumptions;
  final double? estimatedWeightG;
  final bool valuesVerified;
}

class MealPackage {
  const MealPackage({
    required this.id,
    required this.name,
    this.mealType,
    this.description,
    required this.isFavorite,
    required this.usageCount,
    this.lastUsedAt,
    required this.totalCalories,
    required this.totalProteinG,
    required this.archived,
    this.items = const [],
  });

  final String id;
  final String name;
  final String? mealType;
  final String? description;
  final bool isFavorite;
  final int usageCount;
  final DateTime? lastUsedAt;
  final double totalCalories;
  final double totalProteinG;
  final bool archived;
  final List<MealPackageItem> items;

  factory MealPackage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return MealPackage(
      id: json['id'] as String,
      name: json['name'] as String,
      mealType: json['meal_type'] as String?,
      description: json['description'] as String?,
      isFavorite: json['is_favorite'] as bool? ?? false,
      usageCount: healthInt(json['usage_count']),
      lastUsedAt: healthDateTime(json['last_used_at']),
      totalCalories: healthDouble(json['total_calories']),
      totalProteinG: healthDouble(json['total_protein_g']),
      archived: json['archived'] as bool? ?? false,
      items: rawItems is List
          ? rawItems
              .map((item) => MealPackageItem.fromJson(
                    Map<String, dynamic>.from(item as Map),
                  ))
              .toList()
          : const [],
    );
  }

  MealPackage copyWith({List<MealPackageItem>? items}) {
    return MealPackage(
      id: id,
      name: name,
      mealType: mealType,
      description: description,
      isFavorite: isFavorite,
      usageCount: usageCount,
      lastUsedAt: lastUsedAt,
      totalCalories: totalCalories,
      totalProteinG: totalProteinG,
      archived: archived,
      items: items ?? this.items,
    );
  }
}
