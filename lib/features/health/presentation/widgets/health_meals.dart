import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/models/meal_log_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../data/models/nutrients.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../../domain/quick_add_ranker.dart';
import '../health_format.dart';
import '../screens/meal_draft_review_screen.dart';
import '../screens/meal_package_form_screen.dart';
import 'health_ui.dart';

var _opening = false;

/// Creates or loads a draft and opens it for review.
/// [fresh] marks a draft made just for this visit.
Future<bool> reviewFrom(BuildContext context, WidgetRef ref, Future<MealDraft> Function() load,
    {bool fresh = true}) async {
  if (_opening) return false;
  _opening = true;
  final MealDraft draft;
  try {
    draft = await load();
  } catch (e) {
    if (context.mounted) hToast(context, healthError(e));
    return false;
  } finally {
    _opening = false;
  }
  if (!context.mounted) return false;
  return openReview(context, ref, draft, fresh: fresh);
}

final _adding = <String>{};

Future<void> quickAddWithUndo(BuildContext context, WidgetRef ref, QuickAddItem item,
        {DateTime? at, String? mealType}) =>
    _addWithUndo(context, ref, item.id, item.name, (a) => a.quickAdd(item, eatenAt: at, mealType: mealType));

Future<void> repeatWithUndo(BuildContext context, WidgetRef ref, MealLog meal, {DateTime? at}) =>
    _addWithUndo(context, ref, meal.id, meal.name, (a) => a.repeatMeal(meal.id, eatenAt: at));

Future<void> _addWithUndo(BuildContext context, WidgetRef ref, String key, String name,
    Future<String> Function(HealthActions) add) async {
  if (!_adding.add(key)) return;
  final actions = ref.read(healthActionsProvider);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final id = await add(actions);
    showSavedToast(messenger, actions, id, '$name נוסף ליומן');
  } catch (e) {
    hToastOn(messenger, healthError(e));
  } finally {
    _adding.remove(key);
  }
}

class MealTile extends ConsumerWidget {
  const MealTile(this.meal, {super.key, this.showDate = false});
  final MealLog meal;
  final bool showDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = meal.items.map((i) => i.name).join(', ');
    return InkWell(
      onTap: () => showMealDetails(context, ref, meal),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          SizedBox(
            width: 46,
            child: Text(showDate ? healthShortDate(meal.eatenOn) : healthTime(meal.eatenAt), style: hMuted),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(meal.name, style: hBold, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                names.isNotEmpty && names != meal.name && !meal.name.startsWith(meal.items.first.name) && !showDate
                    ? names
                    : 'חלבון ${healthG(meal.totalProteinG)} · סיבים ${healthG(meal.totalFiberG)}',
                style: hMuted,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          const SizedBox(width: 8),
          if (meal.hasEstimate)
            const Tooltip(message: 'כולל ערכים משוערים', child: Icon(Icons.auto_awesome, size: 14, color: HealthColors.amberInk)),
          const SizedBox(width: 4),
          Text(healthKcalLabel(meal.totalCalories), style: hNum),
        ]),
      ),
    );
  }
}

/// A day's meals grouped by meal type.
class MealGroups extends StatelessWidget {
  const MealGroups(this.meals, {super.key, this.onAdd, this.showEmpty = true});
  final List<MealLog> meals;
  final ValueChanged<String>? onAdd;
  final bool showEmpty;

  @override
  Widget build(BuildContext context) {
    final types = [
      for (final type in mealOrder)
        if (meals.any((m) => m.mealType == type) || (showEmpty && onAdd != null && type != 'other')) type,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final type in types) ...[
        if (type != types.first) const Divider(height: 12),
        _group(type, meals.where((m) => m.mealType == type).toList()),
      ],
    ]);
  }

  Widget _group(String type, List<MealLog> group) {
    final total = group.fold(0.0, (s, m) => s + m.totalCalories);
    return Padding(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(children: [
          Icon(mealIcon(type), size: 18, color: group.isEmpty ? HealthColors.muted : HealthColors.green),
          const SizedBox(width: 8),
          Expanded(
              child: Text(healthMealTypeLabel(type),
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: group.isEmpty ? HealthColors.muted : HealthColors.green))),
          if (group.length > 1) Text(healthKcalLabel(total), style: hMuted),
          if (onAdd != null)
            IconButton(
                tooltip: 'הוספה לארוחת ${healthMealTypeLabel(type)}',
                color: HealthColors.green,
                onPressed: () => onAdd!(type),
                icon: const Icon(Icons.add, size: 20)),
          ]),
        ),
        for (final m in group) MealTile(m),
      ]),
    );
  }
}

class NutrientStrip extends StatelessWidget {
  const NutrientStrip(this.n, {super.key});
  final Nutrients n;
  @override
  Widget build(BuildContext context) => Row(children: [
        for (final m in Metric.values)
          Expanded(
            child: Column(children: [
              FittedBox(
                  child: Text(healthNumber(m, n[m]),
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: HealthColors.of(m)))),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${m.label} (${healthUnit(m)})', style: const TextStyle(fontSize: 12, color: HealthColors.muted))),
            ]),
          ),
      ]);
}

Future<void> showMealDetails(BuildContext context, WidgetRef ref, MealLog meal) async {
  final actions = ref.read(healthActionsProvider);
  final choice = await hSheet<String>(
    context,
    meal.name,
    (ctx) => HGap(children: [
      Text('${healthDayTitle(meal.eatenOn)} · ${healthTime(meal.eatenAt)} · ${healthMealTypeLabel(meal.mealType)}', style: hMuted),
      if (meal.photoUrl?.startsWith('https://') == true)
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(meal.photoUrl!, height: 160, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
        ),
      HCard(child: NutrientStrip(meal.nutrients)),
      for (final i in meal.items)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${i.name} · ${healthAmount(i.amount, i.servingUnit)}', style: hBold)),
            Text(healthKcalLabel(i.nutrients.calories)),
          ]),
          Text(healthMacros(i.nutrients), style: hMuted),
          const SizedBox(height: 4),
          HChips([
            i.estimated ? const HTag.estimated() : const HTag.verified(),
            HTag(healthSourceLabel(i.nutritionSource)),
          ]),
        ]),
      Text('נרשם דרך: ${healthChannelLabel(meal.source)}', style: hMuted),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: () => Navigator.pop(ctx, 'edit'), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('עריכה'))),
        const SizedBox(width: 8),
        Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'again'), icon: const Icon(Icons.replay, size: 18), label: const Text('שוב היום'))),
      ]),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'copy'), icon: const Icon(Icons.copy_outlined, size: 18), label: const Text('שכפול ליום אחר')),
        if (meal.items.isNotEmpty)
          OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'package'), icon: const Icon(Icons.bookmark_add_outlined, size: 18), label: const Text('לארוחה קבועה')),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: HealthColors.over),
          onPressed: () => Navigator.pop(ctx, 'delete'),
          icon: const Icon(Icons.delete_outline, size: 18),
          label: const Text('מחיקה'),
        ),
      ]),
    ]),
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'edit':
      final pending = (ref.read(healthOpenDraftsProvider).valueOrNull ?? const <MealDraft>[])
          .any((d) => d.replacesMealLogId == meal.id);
      await reviewFrom(context, ref, () => actions.repo.draftFromMeal(meal.id, edit: true), fresh: !pending);
    case 'again':
      await repeatWithUndo(context, ref, meal);
    case 'copy':
      final day = await hPickDay(context, healthTodayIso(), help: 'לאיזה יום לשכפל?');
      if (day == null || !context.mounted) return;
      final w = jerusalemDateTime(meal.eatenAt);
      await reviewFrom(context, ref,
          () => actions.repo.draftFromMeal(meal.id, edit: false, eatenAt: healthInstant(day, w.hour, w.minute)));
    case 'package':
      await hPush(
          context,
          MealPackageFormScreen(
            suggestedName: meal.name,
            suggestedMealType: meal.mealType,
            suggestedItems: [
              for (final i in meal.items)
                MealPackageSuggestionItem(
                  foodItemId: i.foodItemId,
                  name: i.name,
                  brand: i.brand,
                  quantity: i.quantity,
                  servingAmount: i.servingAmount,
                  servingUnit: i.servingUnit,
                  baseServingAmount: i.amount,
                  baseServingUnit: i.servingUnit,
                  baseCalories: i.nutrients.calories,
                  baseProteinG: i.nutrients.protein,
                  baseCarbsG: i.nutrients.carbs,
                  baseFatG: i.nutrients.fat,
                  baseFiberG: i.nutrients.fiber,
                  assumptions: i.assumptions,
                  valuesVerified: !i.estimated,
                ),
            ],
          ));
    case 'delete':
      if (!await hConfirm(context, 'למחוק את הארוחה?', '"${meal.name}" תימחק מהיומן לצמיתות.', 'מחיקה')) return;
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      try {
        await actions.deleteMeal(meal.id);
        hToastOn(messenger, 'הארוחה נמחקה');
      } catch (e) {
        hToastOn(messenger, healthError(e));
      }
  }
}

class DraftsCard extends ConsumerStatefulWidget {
  const DraftsCard({super.key});
  @override
  ConsumerState<DraftsCard> createState() => _DraftsCardState();
}

class _DraftsCardState extends ConsumerState<DraftsCard> {
  var _all = false;
  @override
  Widget build(BuildContext context) {
    final drafts = ref.watch(healthOpenDraftsProvider).valueOrNull ?? const <MealDraft>[];
    if (drafts.isEmpty) return const SizedBox.shrink();
    return HCard(
      color: HealthColors.amberBg,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(drafts.length == 1 ? 'טיוטה ממתינה לאישור' : '${drafts.length} טיוטות ממתינות לאישור',
                style: const TextStyle(fontWeight: FontWeight.w700, color: HealthColors.amberInk)),
          ),
          if (drafts.length > 2)
            InkWell(
              onTap: () => setState(() => _all = !_all),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Text(_all ? 'הצגת פחות' : 'הצגת הכול',
                    style: const TextStyle(color: HealthColors.amberInk, decoration: TextDecoration.underline)),
              ),
            ),
        ]),
        for (final d in _all ? drafts : drafts.take(2))
          InkWell(
            key: Key('health-open-draft-${d.id}'),
            onTap: () => reviewFrom(context, ref, () => ref.read(healthActionsProvider).readDraft(d.id), fresh: false),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Icon(d.source.startsWith('telegram') ? Icons.send_outlined : Icons.pending_actions,
                    size: 18, color: HealthColors.amberInk),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(d.isEdit ? 'עריכה: ${d.name}' : d.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.ink))),
                Text('${d.source.startsWith('telegram') ? 'Telegram · ' : ''}${healthShortDate(healthTodayIso(d.eatenAt))}', style: hMuted),
                const Icon(Icons.chevron_right, color: HealthColors.amberInk),
              ]),
            ),
          ),
      ]),
    );
  }
}
