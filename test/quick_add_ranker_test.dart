import 'package:flutter_test/flutter_test.dart';
import 'package:life_app/features/health/data/models/food_item_model.dart';
import 'package:life_app/features/health/data/models/meal_package_model.dart';
import 'package:life_app/features/health/domain/quick_add_ranker.dart';

FoodItem food({
  required String id,
  required String name,
  bool favorite = false,
  int usage = 0,
  DateTime? lastUsedAt,
  bool archived = false,
}) {
  return FoodItem(
    id: id,
    name: name,
    servingAmount: 1,
    servingUnit: 'unit',
    calories: 10,
    proteinG: 1,
    carbsG: 1,
    fatG: 1,
    fiberG: 1,
    isFavorite: favorite,
    usageCount: usage,
    lastUsedAt: lastUsedAt,
    archived: archived,
  );
}

void main() {
  test('ranks favorites, then recent, then most used, and skips archived', () {
    final ranked = rankQuickAddItems(
      foods: [
        food(id: 'used', name: 'אורז', usage: 9),
        food(id: 'recent', name: 'קפה', lastUsedAt: DateTime.utc(2026, 12, 19)),
        food(id: 'fav', name: 'בננה', favorite: true, usage: 1),
        food(id: 'old', name: 'ישן', archived: true, favorite: true),
      ],
      packages: [
        const MealPackage(
          id: 'pkg',
          name: 'ארוחת בוקר',
          isFavorite: false,
          usageCount: 3,
          totalCalories: 200,
          totalProteinG: 20,
          archived: false,
        ),
      ],
      limit: 8,
    );

    expect(ranked.map((item) => item.id).toList(), [
      'fav',
      'recent',
      'used',
      'pkg',
    ]);
  });
}
