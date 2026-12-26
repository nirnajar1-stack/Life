import 'meal_log_model.dart';
import 'nutrition_target_model.dart';

class HealthTodaySummary {
  const HealthTodaySummary({
    required this.day,
    required this.meals,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.fiberG,
    this.target,
  });

  final String day;
  final List<MealLog> meals;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;
  final NutritionTarget? target;

  double? get remainingCalories =>
      target == null ? null : target!.caloriesTarget - calories;

  double? get remainingProteinG =>
      target == null ? null : target!.proteinTargetG - proteinG;
}
