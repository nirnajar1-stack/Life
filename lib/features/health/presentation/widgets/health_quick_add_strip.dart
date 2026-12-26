import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import 'health_add_food_sheet.dart';

class HealthQuickAddStrip extends ConsumerWidget {
  const HealthQuickAddStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(healthQuickAddItemsProvider);
    return itemsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => AppErrorState(
        title: 'לא ניתן לטעון הוספה מהירה',
        error: error,
        onRetry: () => ref.read(healthActionsProvider).reloadHealth(),
      ),
      data: (items) {
        if (items.isEmpty) {
          return const Text(
            'אין עדיין מזונות או חבילות להוספה מהירה',
            style: TextStyle(color: AppColors.muted),
          );
        }
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in items)
              Semantics(
                identifier: 'health-quick-add-${item.id}',
                button: true,
                child: ActionChip(
                  key: Key('health-quick-add-${item.id}'),
                  label: Text(
                    '${item.name} · ${healthKcalLabel(item.calories)}',
                  ),
                  onPressed: () => runHealthQuickAdd(context, ref, item),
                ),
              ),
          ],
        );
      },
    );
  }
}
