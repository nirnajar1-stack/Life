import 'health_parse.dart';
import 'nutrition_target_model.dart';

enum Metric {
  calories('קלוריות', 'calories', 'calories_target'),
  protein('חלבון', 'protein_g', 'protein_target_g'),
  fiber('סיבים', 'fiber_g', 'fiber_target_g'),
  carbs('פחמימות', 'carbs_g', 'carbs_target_g'),
  fat('שומן', 'fat_g', 'fat_target_g');

  const Metric(this.label, this.column, this.targetColumn);
  final String label;
  final String column;
  final String targetColumn;

  /// Protein and fiber are minimums; the others are met within 10%.
  bool get isMinimum => this == protein || this == fiber;

  bool met(double value, double target) =>
      isMinimum ? value >= target : (value - target).abs() <= target * 0.1;
}

class Nutrients {
  const Nutrients({
    this.calories = 0,
    this.protein = 0,
    this.fiber = 0,
    this.carbs = 0,
    this.fat = 0,
  });

  factory Nutrients.fromJson(Map<String, dynamic> json, [String prefix = '']) =>
      Nutrients.of((m) => healthDouble(json['$prefix${m.column}']));

  factory Nutrients.of(double Function(Metric) value) => Nutrients(
        calories: value(Metric.calories),
        protein: value(Metric.protein),
        fiber: value(Metric.fiber),
        carbs: value(Metric.carbs),
        fat: value(Metric.fat),
      );

  final double calories, protein, fiber, carbs, fat;

  double operator [](Metric m) => switch (m) {
        Metric.calories => calories,
        Metric.protein => protein,
        Metric.fiber => fiber,
        Metric.carbs => carbs,
        Metric.fat => fat,
      };

  Nutrients operator +(Nutrients o) => Nutrients.of((m) => this[m] + o[m]);
  Nutrients operator *(double f) => Nutrients.of((m) => this[m] * f);

  static Nutrients sum(Iterable<Nutrients> all) =>
      all.fold(const Nutrients(), (a, b) => a + b);
}

extension TargetMetrics on NutritionTarget {
  /// A zero target means the metric has no target.
  double? of(Metric m) {
    final v = switch (m) {
      Metric.calories => caloriesTarget,
      Metric.protein => proteinTargetG,
      Metric.fiber => fiberTargetG,
      Metric.carbs => carbsTargetG,
      Metric.fat => fatTargetG,
    };
    return v > 0 ? v : null;
  }
}

NutritionTarget? targetOn(List<NutritionTarget> targets, String day) {
  NutritionTarget? active;
  for (final t in targets) {
    if (t.effectiveFrom.compareTo(day) <= 0 &&
        (active == null || t.effectiveFrom.compareTo(active.effectiveFrom) > 0)) {
      active = t;
    }
  }
  return active;
}
