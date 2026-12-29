import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/auth_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../health_routes.dart';
import '../screens/health_sign_in_screen.dart';
import 'health_free_text_bar.dart';
import 'health_ui.dart';

class HealthSummaryCard extends ConsumerWidget {
  const HealthSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(currentAuthSessionProvider);
    if (session == null) {
      return Semantics(
        identifier: 'health-session-signed-out',
        button: true,
        child: SoftCard(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const HealthSignInScreen()),
            );
          },
          padding: const EdgeInsets.all(16),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'בריאות',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              SizedBox(height: 8),
              Text('התחברות חד־פעמית'),
            ],
          ),
        ),
      );
    }

    final todayAsync = ref.watch(healthTodayProvider);
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: todayAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => Text(
          'לא ניתן לטעון את נתוני הבריאות. ${healthError(error)}',
          style: const TextStyle(color: AppColors.danger),
        ),
        data: (today) {
          if (today == null) return const SizedBox.shrink();
          final target = today.target;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                identifier: 'health-summary-card',
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      Navigator.of(context).pushNamed(HealthRoutes.today),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'בריאות',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (today.meals.isEmpty)
                        const Text('עוד לא תועדו ארוחות היום', style: TextStyle(color: AppColors.muted))
                      else ...[
                      Row(
                        children: [
                          Expanded(
                            child: _Metric(
                              label: 'קלוריות',
                              value: healthKcal(today.calories),
                              target: target == null ? null : healthKcal(target.caloriesTarget),
                            ),
                          ),
                          Expanded(
                            child: _Metric(
                              label: 'חלבון',
                              value: healthG(today.proteinG),
                              target: target == null ? null : healthG(target.proteinTargetG),
                            ),
                          ),
                        ],
                      ),
                      if (target != null) ...[
                        const SizedBox(height: 12),
                        _Progress(label: 'קלוריות', value: today.calories, target: target.caloriesTarget),
                        const SizedBox(height: 8),
                        _Progress(label: 'חלבון', value: today.proteinG, target: target.proteinTargetG),
                      ],
                      ],
                    ],
                  ),
                ),
              ),
              if (target == null) ...[
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).pushNamed(HealthRoutes.targets),
                  child: const Text('הגדרת יעדים'),
                ),
              ],
              const SizedBox(height: 12),
              const HealthTheme(
                child: HealthFreeTextBar(
                  fieldKey: Key('health-home-free-text'),
                  submitKey: Key('health-home-free-text-submit'),
                  submitIdentifier: 'health-home-free-text-submit',
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  identifier: 'health-add-food',
                  button: true,
                  child: HealthTheme(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).pushNamed(HealthRoutes.log),
                      icon: const Icon(Icons.add),
                      label: const Text('תיעוד ארוחה'),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.target,
  });

  final String label;
  final String value;
  final String? target;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.muted)),
        Text(
          value,
          key: Key('health-home-$label'),
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
        ),
        if (target != null)
          Text('יעד $target', style: const TextStyle(color: AppColors.muted)),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.label,
    required this.value,
    required this.target,
  });

  final String label;
  final double value;
  final double target;

  @override
  Widget build(BuildContext context) {
    final ratio = target <= 0 ? 0.0 : (value / target).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: ratio,
          minHeight: 8,
          borderRadius: BorderRadius.circular(99),
        ),
      ],
    );
  }
}
