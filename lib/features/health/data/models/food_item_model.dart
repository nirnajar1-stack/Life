import 'health_parse.dart';
import 'nutrients.dart';

/// One [fromUnit] equals [factor] of [toUnit].
class FoodConversion {
  const FoodConversion(this.fromUnit, this.toUnit, this.factor);
  final String fromUnit;
  final String toUnit;
  final double factor;

  factory FoodConversion.fromJson(Map<String, dynamic> json) => FoodConversion(
      json['from_unit'] as String, json['to_unit'] as String, healthDouble(json['factor']));

  Map<String, dynamic> toJson() =>
      {'from_unit': fromUnit, 'to_unit': toUnit, 'factor': factor};
}


class FoodItem {
  const FoodItem({
    required this.id,
    required this.name,
    this.brand,
    required this.servingAmount,
    required this.servingUnit,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.fiberG,
    required this.isFavorite,
    required this.usageCount,
    this.lastUsedAt,
    required this.archived,
    this.source = 'manual',
    this.isVerified = false,
    this.assumptions = const [],
    this.estimatedWeightG,
    this.category,
    this.barcode,
    this.imageUrl,
    this.defaultAmount,
    this.conversions = const [],
  });

  final String id;
  final String name;
  final String? brand;
  final double servingAmount;
  final String servingUnit;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;
  final bool isFavorite;
  final int usageCount;
  final DateTime? lastUsedAt;
  final bool archived;
  final String source;
  final bool isVerified;
  final List<String> assumptions;
  final double? estimatedWeightG;

  final String? category;
  final String? barcode;
  final String? imageUrl;

  /// Usual amount in [servingUnit]; null means one base serving.
  final double? defaultAmount;
  final List<FoodConversion> conversions;

  bool get estimated => source == 'ai_estimate' && !isVerified;
  double get usualAmount => defaultAmount ?? servingAmount;
  Nutrients get nutrients => Nutrients(
      calories: calories, protein: proteinG, fiber: fiberG, carbs: carbsG, fat: fatG);

  /// How many [to] units one [from] unit is worth.
  double? unitFactor(String from, String to) {
    if (from == to) return 1;
    for (final c in conversions) {
      if (c.fromUnit == from && c.toUnit == to) return c.factor;
      if (c.fromUnit == to && c.toUnit == from) return 1 / c.factor;
    }
    return null;
  }

  List<String> get units => {
        servingUnit,
        for (final c in conversions) ...[c.fromUnit, c.toUnit],
      }.where((u) => unitFactor(u, servingUnit) != null).toList();

  factory FoodItem.fromJson(Map<String, dynamic> json) {
    return FoodItem(
      id: json['id'] as String,
      name: json['name'] as String,
      brand: json['brand'] as String?,
      servingAmount: healthDouble(json['serving_amount']),
      servingUnit: json['serving_unit'] as String,
      calories: healthDouble(json['calories']),
      proteinG: healthDouble(json['protein_g']),
      carbsG: healthDouble(json['carbs_g']),
      fatG: healthDouble(json['fat_g']),
      fiberG: healthDouble(json['fiber_g']),
      isFavorite: json['is_favorite'] as bool? ?? false,
      usageCount: healthInt(json['usage_count']),
      lastUsedAt: healthDateTime(json['last_used_at']),
      archived: json['archived'] as bool? ?? false,
      source: json['source'] as String? ?? 'manual',
      isVerified: json['is_verified'] as bool? ?? false,
      assumptions: json['assumptions'] is List
          ? (json['assumptions'] as List).map((item) => item.toString()).toList()
          : const [],
      estimatedWeightG: healthNullableDouble(json['estimated_weight_g']),
      category: json['category'] as String?,
      barcode: json['barcode'] as String?,
      imageUrl: json['image_url'] as String?,
      defaultAmount: healthNullableDouble(json['default_amount']),
      conversions: [
        for (final c in (json['food_item_conversions'] as List?) ?? const [])
          FoodConversion.fromJson(Map<String, dynamic>.from(c as Map)),
      ],
    );
  }

  Map<String, dynamic> toWriteJson() {
    return {
      'name': name,
      'brand': brand,
      'serving_amount': servingAmount,
      'serving_unit': servingUnit,
      'calories': calories,
      'protein_g': proteinG,
      'carbs_g': carbsG,
      'fat_g': fatG,
      'fiber_g': fiberG,
      'is_favorite': isFavorite,
      'category': category,
      'barcode': barcode,
      'image_url': imageUrl,
      'default_amount': defaultAmount,
    };
  }
}
