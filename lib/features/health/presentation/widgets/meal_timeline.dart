import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/meal_log_model.dart';
import 'meal_timeline_tile.dart';

class MealTimeline extends StatelessWidget {
  const MealTimeline({super.key, required this.meals});

  final List<MealLog> meals;

  @override
  Widget build(BuildContext context) {
    if (meals.isEmpty) {
      return const Text(
        'עדיין לא נרשמו ארוחות היום',
        style: TextStyle(color: AppColors.muted),
      );
    }
    return Column(
      children: [
        for (final meal in meals) MealTimelineTile(meal: meal),
      ],
    );
  }
}
