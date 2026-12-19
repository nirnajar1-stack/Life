import 'health_parse.dart';

class NutritionTarget {
  const NutritionTarget({
    required this.id,
    required this.effectiveFrom,
    required this.caloriesTarget,
    required this.proteinTargetG,
    required this.carbsTargetG,
    required this.fatTargetG,
    required this.fiberTargetG,
  });

  final String id;
  final String effectiveFrom;
  final double caloriesTarget;
  final double proteinTargetG;
  final double carbsTargetG;
  final double fatTargetG;
  final double fiberTargetG;

  factory NutritionTarget.fromJson(Map<String, dynamic> json) {
    return NutritionTarget(
      id: json['id'] as String,
      effectiveFrom: json['effective_from'].toString(),
      caloriesTarget: healthDouble(json['calories_target']),
      proteinTargetG: healthDouble(json['protein_target_g']),
      carbsTargetG: healthDouble(json['carbs_target_g']),
      fatTargetG: healthDouble(json['fat_target_g']),
      fiberTargetG: healthDouble(json['fiber_target_g']),
    );
  }
}
