import 'health_parse.dart';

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

  bool get estimated => source == 'ai_estimate' && !isVerified;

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
    };
  }
}
