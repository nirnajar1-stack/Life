import 'package:flutter_test/flutter_test.dart';
import 'package:life_app/features/health/data/models/food_item_model.dart';
import 'package:life_app/features/health/data/models/meal_log_model.dart';
import 'package:life_app/features/health/data/models/nutrients.dart';
import 'package:life_app/features/health/data/models/nutrition_target_model.dart';
import 'package:life_app/features/health/domain/draft_editing.dart';
import 'package:life_app/features/health/domain/health_analytics.dart';
import 'package:life_app/features/health/domain/health_day.dart';

NutritionTarget target(String from, double kcal, double protein, {double fiber = 0}) => NutritionTarget(
    id: from, effectiveFrom: from, caloriesTarget: kcal, proteinTargetG: protein, carbsTargetG: 0, fatTargetG: 0, fiberTargetG: fiber);

MealLog meal(String day, double kcal, double protein,
    {String food = 'אורז', String type = 'lunch', int hour = 13, bool estimated = false}) {
  final n = Nutrients(calories: kcal, protein: protein);
  return MealLog(
    id: '$day$food$hour',
    eatenAt: healthInstant(day, hour, 0),
    eatenOn: day,
    mealType: type,
    name: food,
    totalCalories: kcal,
    totalProteinG: protein,
    totalCarbsG: 0,
    totalFatG: 0,
    totalFiberG: 0,
    items: [MealLogItem(id: 'i', name: food, quantity: 1, servingAmount: 100, servingUnit: 'gram', nutrients: n, estimated: estimated)],
  );
}

FoodItem food(String name, {String id = 'f', double? usual, List<FoodConversion> conv = const []}) => FoodItem(
    id: id, name: name, servingAmount: 100, servingUnit: 'gram', calories: 130, proteinG: 3, carbsG: 28, fatG: 0.3,
    fiberG: 0.4, isFavorite: false, usageCount: 0, archived: false, defaultAmount: usual, conversions: conv);

void main() {
  final targets = [target('2026-12-03', 2000, 150), target('2026-12-01', 2000, 100)];

  test('each day uses the target in effect on that day', () {
    expect(targetOn(targets, '2026-11-30'), isNull);
    expect(targetOn(targets, '2026-12-02')!.proteinTargetG, 100);
    expect(targetOn(targets, '2026-12-09')!.proteinTargetG, 150);
    expect(targets.first.of(Metric.fiber), isNull);
  });

  test('averages and goal rates skip unlogged days', () {
    final meals = [meal('2026-12-02', 2000, 120), meal('2026-12-03', 1000, 120, food: 'עוף', estimated: true)];
    final a = HealthAnalytics(dayStats(meals, targets, '2026-12-01', '2026-12-07'));
    expect(a.logged.length, 2);
    expect(a.average.calories, 1500);
    expect(a.averageTarget(Metric.protein), 125);
    expect(a.goals(Metric.protein).met.single.day, '2026-12-02');
    expect(a.goals(Metric.calories).rate, 0.5);
    expect(a.goals(Metric.fiber).rate, isNull);
    expect(a.estimatedShare, 0.5);
    expect(a.partial, isTrue);
    expect(a.byHour()[2].meals.length, 2);
    expect(a.previousAverage, isNull);
  });

  test('diary filters combine', () {
    final meals = [meal('2026-12-02', 1, 1), meal('2026-12-02', 1, 1, food: 'עוף', type: 'dinner')];
    expect(filterMeals(meals, query: 'עוף').length, 1);
    expect(filterMeals(meals, mealType: 'lunch', foodKey: 'עוף'), isEmpty);
  });

  test('Jerusalem instants round-trip in winter and summer', () {
    for (final d in ['2026-01-15', '2026-07-15']) {
      final at = healthInstant(d, 0, 30);
      expect(healthTodayIso(at), d);
      expect(jerusalemDateTime(at).hour, 0);
    }
    expect(healthInstant('2026-07-15', 12, 0).hour, 9);
    expect(healthMealTypeAt(healthInstant('2026-12-01', 8, 0)), 'breakfast');
    expect(healthWeekStart('2026-12-29'), '2026-12-27');
  });

  test('draft amounts scale from the base serving', () {
    final f = food('אורז', usual: 150, conv: const [FoodConversion('cup', 'gram', 200)]);
    final item = draftItemFromFood(f);
    expect(item.value(Metric.calories), 195);
    expect(item.withAmount(200).value(Metric.calories), 260);
    expect(item.withAmount(1, unit: 'cup', food: f).value(Metric.calories), 260);
  });

  test('missing values stay missing', () {
    final item = manualDraftItem(name: 'x', amount: 1, unit: 'unit', values: {Metric.calories: 100}, verified: false);
    expect(draftTotal([item], Metric.fiber), isNull);
    expect(item.ready, isFalse);
  });

  test('gaps and duplicates', () {
    expect(descriptionGaps('אכלתי 200 גרם אורז וסלט', [draftItemFromFood(food('אורז'))]), ['סלט']);
    expect(findDuplicates([food('ביצה'), food('ביצים', id: 'g'), food('אורז', id: 'h')]).length, 1);
  });
}
