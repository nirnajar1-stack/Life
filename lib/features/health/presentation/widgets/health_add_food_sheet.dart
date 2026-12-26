import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../domain/providers/health_providers.dart';
import '../../domain/quick_add_ranker.dart';
import '../health_format.dart';

Future<void> showHealthAddFoodSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const HealthAddFoodSheet(),
  );
}

class HealthAddFoodSheet extends ConsumerWidget {
  const HealthAddFoodSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foods =
        ref.watch(healthFoodsProvider).valueOrNull ?? const <FoodItem>[];
    final packages =
        ref.watch(healthPackagesProvider).valueOrNull ?? const <MealPackage>[];
    final recentFoods = [...foods]..sort((a, b) =>
        (b.lastUsedAt ?? DateTime(1970))
            .compareTo(a.lastUsedAt ?? DateTime(1970)));
    final favoriteFoods = foods.where((item) => item.isFavorite).toList();
    final favoritePackages = packages.where((item) => item.isFavorite).toList();

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const Text(
              'הוסף אוכל',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
            ),
            const SizedBox(height: 12),
            _Section(
              title: 'חבילות',
              children: [
                for (final item in packages) _PackageTile(mealPackage: item),
              ],
            ),
            _Section(
              title: 'מזונות',
              children: [
                for (final item in foods) _FoodTile(food: item),
              ],
            ),
            _Section(
              title: 'אחרונים',
              children: [
                for (final item in recentFoods.take(8)) _FoodTile(food: item),
              ],
            ),
            _Section(
              title: 'מועדפים',
              children: [
                for (final item in favoritePackages)
                  _PackageTile(mealPackage: item),
                for (final item in favoriteFoods) _FoodTile(food: item),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (children.isEmpty)
            const Text('אין פריטים', style: TextStyle(color: AppColors.muted))
          else
            ...children,
        ],
      ),
    );
  }
}

class _FoodTile extends ConsumerWidget {
  const _FoodTile({required this.food});

  final FoodItem food;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(food.name),
      subtitle: Text(
        '${healthKcal(food.calories)} kcal · ${healthGrams(food.proteinG)}g חלבון',
      ),
      onTap: () => _add(
        context,
        ref,
        QuickAddItem(
          id: food.id,
          name: food.name,
          kind: QuickAddKind.food,
          isFavorite: food.isFavorite,
          usageCount: food.usageCount,
          lastUsedAt: food.lastUsedAt,
          calories: food.calories,
          proteinG: food.proteinG,
        ),
        closeSheet: true,
      ),
    );
  }
}

class _PackageTile extends ConsumerWidget {
  const _PackageTile({required this.mealPackage});

  final MealPackage mealPackage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(mealPackage.name),
      subtitle: Text(
        '${healthKcal(mealPackage.totalCalories)} kcal · ${healthGrams(mealPackage.totalProteinG)}g חלבון',
      ),
      onTap: () => _add(
        context,
        ref,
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
        closeSheet: true,
      ),
    );
  }
}

Future<void> runHealthQuickAdd(
  BuildContext context,
  WidgetRef ref,
  QuickAddItem item,
) {
  return _add(context, ref, item, closeSheet: false);
}

Future<void> _add(
  BuildContext context,
  WidgetRef ref,
  QuickAddItem item, {
  required bool closeSheet,
}) async {
  try {
    await ref.read(healthActionsProvider).quickAdd(item);
    if (!context.mounted) return;
    if (closeSheet) Navigator.of(context).pop();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('נוסף להיום')));
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('הוספה נכשלה: $error')),
    );
  }
}
