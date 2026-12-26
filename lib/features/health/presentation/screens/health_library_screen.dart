import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/adaptive_form.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../widgets/health_auth_gate.dart';
import 'food_item_form_screen.dart';
import 'meal_package_form_screen.dart';

class HealthLibraryScreen extends ConsumerWidget {
  const HealthLibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foods = ref.watch(healthFoodsProvider);
    final packages = ref.watch(healthPackagesProvider);

    return HealthAuthGate(
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(title: const Text('ספרייה')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'מזונות',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                ),
                Semantics(
                  identifier: 'health-new-food',
                  button: true,
                  child: TextButton(
                    onPressed: () => showAdaptiveForm(
                      context: context,
                      form: const FoodItemFormScreen(),
                    ),
                    child: const Text('מזון חדש'),
                  ),
                ),
              ],
            ),
            ...foods.when(
              loading: () => [const LinearProgressIndicator()],
              error: (error, _) => [Text('שגיאה: $error')],
              data: (items) => [
                for (final food in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(food.name),
                    subtitle: Text(
                      [
                        '${healthKcalLabel(food.calories)} · ${healthGrams(food.proteinG)}g חלבון',
                        if (food.estimated) 'משוער',
                        if (food.estimatedWeightG != null)
                          'משקל משוער ${healthGrams(food.estimatedWeightG!)} גרם',
                        if (food.assumptions.isNotEmpty) food.assumptions.join(' · '),
                      ].join(' · '),
                    ),
                    onTap: () => showAdaptiveForm(
                      context: context,
                      form: FoodItemFormScreen(food: food),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (food.estimated)
                          IconButton(
                            tooltip: 'אימתתי את הערכים',
                            onPressed: () => ref
                                .read(healthActionsProvider)
                                .verifyFood(food.id),
                            icon: const Icon(Icons.verified_outlined),
                          ),
                        IconButton(
                          tooltip: 'ארכיון',
                          onPressed: () =>
                              ref.read(healthActionsProvider).archiveFood(food.id),
                          icon: const Icon(Icons.archive_outlined),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'חבילות',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                ),
                Semantics(
                  identifier: 'health-new-package',
                  button: true,
                  child: TextButton(
                    onPressed: () => showAdaptiveForm(
                      context: context,
                      form: const MealPackageFormScreen(),
                    ),
                    child: const Text('חבילה חדשה'),
                  ),
                ),
              ],
            ),
            ...packages.when(
              loading: () => [const LinearProgressIndicator()],
              error: (error, _) => [Text('שגיאה: $error')],
              data: (items) => [
                for (final mealPackage in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(mealPackage.name),
                    subtitle: Text(
                      '${healthKcalLabel(mealPackage.totalCalories)} · ${healthGrams(mealPackage.totalProteinG)}g חלבון',
                    ),
                    onTap: () => showAdaptiveForm(
                      context: context,
                      form: MealPackageFormScreen(mealPackage: mealPackage),
                    ),
                    trailing: IconButton(
                      tooltip: 'ארכיון',
                      onPressed: () => ref
                          .read(healthActionsProvider)
                          .archivePackage(mealPackage.id),
                      icon: const Icon(Icons.archive_outlined),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
