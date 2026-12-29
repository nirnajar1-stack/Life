import 'health_parse.dart';
import 'nutrients.dart';

class MealLogItem {
  const MealLogItem({
    required this.id,
    this.foodItemId,
    required this.name,
    this.brand,
    required this.quantity,
    required this.servingAmount,
    required this.servingUnit,
    required this.nutrients,
    this.estimated = false,
    this.nutritionSource,
    this.assumptions = const [],
  });

  final String id;
  final String? foodItemId;
  final String name;
  final String? brand;
  final double quantity;
  final double servingAmount;
  final String servingUnit;
  final Nutrients nutrients;
  final bool estimated;
  final String? nutritionSource;
  final List<String> assumptions;

  double get amount => quantity * servingAmount;
  String get foodKey => foodItemId ?? name.trim().toLowerCase();

  factory MealLogItem.fromJson(Map<String, dynamic> json) => MealLogItem(
        id: json['id'] as String,
        foodItemId: json['food_item_id'] as String?,
        name: json['name_snapshot'] as String,
        brand: json['brand_snapshot'] as String?,
        quantity: healthDouble(json['quantity']),
        servingAmount: healthDouble(json['serving_amount']),
        servingUnit: json['serving_unit'] as String,
        nutrients: Nutrients.fromJson(json),
        estimated: json['estimated'] as bool? ?? false,
        nutritionSource: json['nutrition_source'] as String?,
        assumptions: [
          for (final a in (json['assumptions'] as List?) ?? const []) '$a',
        ],
      );
}

class MealLog {
  const MealLog({
    required this.id,
    required this.eatenAt,
    required this.eatenOn,
    required this.mealType,
    required this.name,
    required this.totalCalories,
    required this.totalProteinG,
    required this.totalCarbsG,
    required this.totalFatG,
    required this.totalFiberG,
    this.source = 'manual',
    this.photoUrl,
    this.items = const [],
  });

  final String id;
  final DateTime eatenAt;
  final String eatenOn;
  final String mealType;
  final String name;
  final double totalCalories;
  final double totalProteinG;
  final double totalCarbsG;
  final double totalFatG;
  final double totalFiberG;
  final String source;
  final String? photoUrl;
  final List<MealLogItem> items;

  Nutrients get nutrients => Nutrients(
        calories: totalCalories,
        protein: totalProteinG,
        fiber: totalFiberG,
        carbs: totalCarbsG,
        fat: totalFatG,
      );

  bool get hasEstimate => items.any((i) => i.estimated);

  factory MealLog.fromJson(Map<String, dynamic> json) {
    return MealLog(
      id: json['id'] as String,
      eatenAt: DateTime.parse(json['eaten_at'] as String),
      eatenOn: json['eaten_on'].toString(),
      mealType: json['meal_type'] as String,
      name: json['name'] as String,
      totalCalories: healthDouble(json['total_calories']),
      totalProteinG: healthDouble(json['total_protein_g']),
      totalCarbsG: healthDouble(json['total_carbs_g']),
      totalFatG: healthDouble(json['total_fat_g']),
      totalFiberG: healthDouble(json['total_fiber_g']),
      source: json['source'] as String? ?? 'manual',
      photoUrl: json['photo_url'] as String?,
      items: [
        for (final i in (json['meal_log_items'] as List?) ?? const [])
          MealLogItem.fromJson(Map<String, dynamic>.from(i as Map)),
      ],
    );
  }
}
