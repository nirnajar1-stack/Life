import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/layout/app_layout.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../health_routes.dart';
import '../widgets/health_add_food_sheet.dart';
import '../widgets/health_auth_gate.dart';
import '../widgets/health_free_text_bar.dart';
import '../widgets/health_quick_add_strip.dart';
import '../widgets/meal_timeline.dart';
import 'meal_draft_review_screen.dart';

class HealthTodayScreen extends ConsumerWidget {
  const HealthTodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return HealthAuthGate(
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          title: const Text('היום'),
          actions: [
            Semantics(
              identifier: 'health-open-library',
              button: true,
              child: TextButton(
                onPressed: () =>
                    Navigator.of(context).pushNamed(HealthRoutes.library),
                child: const Text('ספרייה'),
              ),
            ),
            Semantics(
              identifier: 'health-open-telegram',
              button: true,
              child: TextButton(
                onPressed: () =>
                    Navigator.of(context).pushNamed(HealthRoutes.telegram),
                child: const Text('Telegram'),
              ),
            ),
            Semantics(
              identifier: 'health-open-targets',
              button: true,
              child: TextButton(
                onPressed: () =>
                    Navigator.of(context).pushNamed(HealthRoutes.targets),
                child: const Text('יעדים'),
              ),
            ),
          ],
        ),
        body: const _HealthTodayBody(),
      ),
    );
  }
}

class _HealthTodayBody extends ConsumerWidget {
  const _HealthTodayBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todayAsync = ref.watch(healthTodayProvider);
    return todayAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => AppErrorState(
        title: 'לא ניתן לטעון את היום',
        error: error,
        onRetry: () => ref.read(healthActionsProvider).reloadHealth(),
      ),
      data: (today) {
        if (today == null) return const SizedBox.shrink();
        final date = DateTime.parse(today.day);
        final header = DateFormat('EEEE, d בMMMM', 'he').format(date);
        final target = today.target;
        final openDrafts =
            ref.watch(healthOpenDraftsProvider).valueOrNull ?? const [];
        return AppLayout.constrain(
          context: context,
          child: ListView(
            padding: AppLayout.pagePadding,
            children: [
              Text(
                header,
                key: const Key('health-day-header'),
                style:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _Kpi(
                      label: 'קלוריות',
                      value: healthKcal(today.calories),
                      target: target == null
                          ? null
                          : healthKcal(target.caloriesTarget),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Kpi(
                      label: 'חלבון',
                      value: '${healthGrams(today.proteinG)}g',
                      target: target == null
                          ? null
                          : '${healthGrams(target.proteinTargetG)}g',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SoftCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('סיבים ${healthLtr('${healthGrams(today.fiberG)}g')}'),
                    const SizedBox(height: 4),
                    Text(
                      'פחמימות ${healthLtr('${healthGrams(today.carbsG)}g')} · שומן ${healthLtr('${healthGrams(today.fatG)}g')}',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SoftCard(
                padding: const EdgeInsets.all(16),
                child: target == null
                    ? TextButton(
                        onPressed: () => Navigator.of(context)
                            .pushNamed(HealthRoutes.targets),
                        child: const Text('הגדרת יעדים'),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'נשאר להיום',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            healthLtr(
                              '${healthKcalLabel(today.remainingCalories ?? 0)} · ${healthGrams(today.remainingProteinG ?? 0)}g חלבון',
                            ),
                            key: const Key('health-remaining'),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              const HealthFreeTextBar(),
              if (openDrafts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Semantics(
                  identifier: 'health-open-draft',
                  button: true,
                  child: OutlinedButton(
                    key: const Key('health-open-draft'),
                    onPressed: () async {
                      final draft = await ref
                          .read(healthActionsProvider)
                          .readDraft(openDrafts.first.id);
                      if (!context.mounted) return;
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MealDraftReviewScreen(draft: draft),
                        ),
                      );
                      await ref.read(healthActionsProvider).reloadHealth();
                    },
                    child: Text('יש טיוטה פתוחה: ${openDrafts.first.name}'),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'הוספה מהירה',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 8),
              const HealthQuickAddStrip(),
              const SizedBox(height: 16),
              const Text(
                'ארוחות היום',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              MealTimeline(meals: today.meals),
              const SizedBox(height: 16),
              Semantics(
                identifier: 'health-add-food',
                button: true,
                child: FilledButton(
                  onPressed: () => showHealthAddFoodSheet(context),
                  child: const Text('+ הוסף אוכל'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.label,
    required this.value,
    this.target,
  });

  final String label;
  final String value;
  final String? target;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.muted)),
          Text(
            value,
            key: Key('health-kpi-$label'),
            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
          ),
          if (target != null)
            Text('יעד $target', style: const TextStyle(color: AppColors.muted)),
        ],
      ),
    );
  }
}
