import '../data/models/food_item_model.dart';
import '../data/models/meal_package_model.dart';

enum QuickAddKind { food, package }

class QuickAddItem {
  const QuickAddItem({
    required this.id,
    required this.name,
    required this.kind,
    required this.isFavorite,
    required this.usageCount,
    this.lastUsedAt,
    required this.calories,
    required this.proteinG,
  });

  final String id;
  final String name;
  final QuickAddKind kind;
  final bool isFavorite;
  final int usageCount;
  final DateTime? lastUsedAt;
  final double calories;
  final double proteinG;
}

List<QuickAddItem> rankQuickAddItems({
  required List<FoodItem> foods,
  required List<MealPackage> packages,
  int limit = 8,
}) {
  final items = <QuickAddItem>[
    for (final food in foods.where((item) => !item.archived))
      QuickAddItem(
        id: food.id,
        name: food.name,
        kind: QuickAddKind.food,
        isFavorite: food.isFavorite,
        usageCount: food.usageCount,
        lastUsedAt: food.lastUsedAt,
        calories: food.calories * food.usualAmount / food.servingAmount,
        proteinG: food.proteinG * food.usualAmount / food.servingAmount,
      ),
    for (final mealPackage in packages.where((item) => !item.archived))
      QuickAddItem(
        id: mealPackage.id,
        name: mealPackage.name,
        kind: QuickAddKind.package,
        isFavorite: mealPackage.isFavorite,
        usageCount: mealPackage.usageCount,
        lastUsedAt: mealPackage.lastUsedAt,
        calories: mealPackage.totalCalories,
        proteinG: mealPackage.totalProteinG,
      ),
  ];

  items.sort((a, b) {
    if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
    final aUsed = a.lastUsedAt;
    final bUsed = b.lastUsedAt;
    if (aUsed != null || bUsed != null) {
      if (aUsed == null) return 1;
      if (bUsed == null) return -1;
      final recent = bUsed.compareTo(aUsed);
      if (recent != 0) return recent;
    }
    final used = b.usageCount.compareTo(a.usageCount);
    if (used != 0) return used;
    return a.name.compareTo(b.name);
  });

  if (items.length <= limit) return items;
  return items.take(limit).toList();
}
