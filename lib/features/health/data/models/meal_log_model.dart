import 'health_parse.dart';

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
    );
  }
}
