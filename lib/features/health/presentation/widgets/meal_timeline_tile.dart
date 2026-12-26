import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/meal_log_model.dart';
import '../../domain/health_day.dart';
import '../health_format.dart';

class MealTimelineTile extends StatelessWidget {
  const MealTimelineTile({super.key, required this.meal});

  final MealLog meal;

  @override
  Widget build(BuildContext context) {
    final time =
        DateFormat('HH:mm').format(jerusalemDateTime(meal.eatenAt.toUtc()));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              time,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meal.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  healthLtr(
                    '${healthKcal(meal.totalCalories)} kcal · ${healthGrams(meal.totalProteinG)}g חלבון · ${healthMealTypeLabel(meal.mealType)}',
                  ),
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
