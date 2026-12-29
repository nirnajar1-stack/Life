import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/app_feedback.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/models/meal_log_model.dart';
import '../../data/models/nutrients.dart';
import '../../domain/draft_editing.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import 'health_ui.dart';

List<FoodItem> searchFoods(List<FoodItem> foods, String query) {
  final q = query.trim().toLowerCase();
  return foods
      .where((f) => q.isEmpty || '${f.name} ${f.brand ?? ''} ${f.barcode ?? ''}'.toLowerCase().contains(q))
      .toList()
    ..sort((a, b) {
      if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
      final used = b.usageCount.compareTo(a.usageCount);
      return used != 0 ? used : a.name.compareTo(b.name);
    });
}

String foodLine(FoodItem f) =>
    '${healthAmount(f.servingAmount, f.servingUnit)} · ${healthKcalLabel(f.calories)} · חלבון ${healthG(f.proteinG)}';

Future<FoodItem?> pickFood(BuildContext context, {String title = 'בחירת מזון'}) =>
    hSheet<FoodItem>(context, title, (ctx) => _FoodPicker(onPick: (f) => Navigator.pop(ctx, f)));

Future<List<FoodItem>?> pickFoods(BuildContext context) => hSheet<List<FoodItem>>(
    context, 'בחירה מהספרייה', (ctx) => _FoodPicker(onDone: (f) => Navigator.pop(ctx, f)));

class _FoodPicker extends ConsumerStatefulWidget {
  const _FoodPicker({this.onPick, this.onDone});
  final ValueChanged<FoodItem>? onPick;
  final ValueChanged<List<FoodItem>>? onDone;
  @override
  ConsumerState<_FoodPicker> createState() => _FoodPickerState();
}

class _FoodPickerState extends ConsumerState<_FoodPicker> {
  var _query = '';
  final _picked = <FoodItem>[];

  @override
  Widget build(BuildContext context) {
    final foods = searchFoods(ref.watch(healthFoodsProvider).valueOrNull ?? const [], _query);
    return HGap(gap: 8, children: [
      TextField(
        onChanged: (v) => setState(() => _query = v),
        decoration: const InputDecoration(hintText: 'חיפוש מזון', prefixIcon: Icon(Icons.search)),
      ),
      if (foods.isEmpty)
        const AppEmptyState(compact: true, icon: Icons.search_off, title: 'לא נמצאו מזונות'),
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: foods.length,
          itemBuilder: (_, i) => _tile(foods[i]),
        ),
      ),
      if (widget.onDone != null)
        FilledButton(
          onPressed: _picked.isEmpty ? null : () => widget.onDone!(_picked),
          child: Text(_picked.isEmpty ? 'בחרו מזונות' : 'המשך עם ${_picked.length}'),
        ),
    ]);
  }

  Widget _tile(FoodItem f) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.name),
          subtitle: Text(foodLine(f)),
          trailing: widget.onDone == null
              ? (f.estimated ? const HTag.estimated() : null)
              : Icon(_picked.contains(f) ? Icons.check_circle : Icons.add_circle_outline,
                  color: HealthColors.green),
          onTap: () {
            if (widget.onPick != null) return widget.onPick!(f);
            setState(() => _picked.contains(f) ? _picked.remove(f) : _picked.add(f));
          },
        );
}

Future<MealLog?> pickRecentMeal(BuildContext context) {
  final today = healthTodayIso();
  final range = (from: healthShift(today, -29), to: today);
  return hSheet<MealLog>(
    context,
    'שכפול ארוחה קודמת',
    (ctx) => Consumer(
      builder: (_, ref, __) => HAsync<List<MealLog>>(
        ref.watch(healthMealsProvider(range)),
        onRetry: () => ref.invalidate(healthMealsProvider(range)),
        builder: (meals) {
          final seen = <String>{};
          // Yesterday's meals all stay available; older ones appear once per name.
          final yesterday = healthShift(today, -1);
          final recent = meals.reversed.toList();
          final unique = [
            ...recent.where((m) => m.eatenOn == yesterday && seen.add(m.name)),
            ...recent.where((m) => m.eatenOn != yesterday && seen.add(m.name)),
          ].take(25).toList();
          if (unique.isEmpty) {
            return const AppEmptyState(
                compact: true, icon: Icons.history, title: 'אין ארוחות ב-30 הימים האחרונים');
          }
          return Column(children: [
            for (final m in unique)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(mealIcon(m.mealType)),
                title: Text(m.name),
                subtitle: Text('${m.eatenOn == yesterday ? 'אתמול' : m.eatenOn == today ? 'היום' : healthShortDate(m.eatenOn)} · ${healthMealTypeLabel(m.mealType)} · ${healthKcalLabel(m.totalCalories)}'),
                onTap: () => Navigator.pop(ctx, m),
              ),
          ]);
        },
      ),
    ),
  );
}

Future<MealDraftItem?> editDraftItem(BuildContext context, {MealDraftItem? item, FoodItem? food}) =>
    hSheet<MealDraftItem>(
        context, item == null ? 'הזנה ידנית' : 'עריכת רכיב', (_) => _ItemEditor(item: item, food: food));

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({this.item, this.food});
  final MealDraftItem? item;
  final FoodItem? food;
  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _amount = TextEditingController(text: fieldText(widget.item?.amount ?? 1));
  late var _unit = widget.item?.servingUnit ?? 'unit';
  late final _values = {
    for (final m in Metric.values) m: TextEditingController(text: fieldText(widget.item?.value(m))),
  };
  late var _verified = widget.item == null || widget.item!.valuesVerified;
  late var _save = widget.item?.saveToLibrary ?? false;
  String? _error;

  bool get _catalog => widget.item?.usesCatalog == true && widget.food != null && widget.item!.nutrientsComplete;

  List<String> get _units {
    final item = widget.item;
    if (item == null || !item.nutrientsComplete) return healthServingUnits;
    if (_catalog) return {...widget.food!.units, item.servingUnit}.toList();
    return [item.servingUnit];
  }

  @override
  void dispose() {
    for (final c in [_name, _amount, ..._values.values]) {
      c.dispose();
    }
    super.dispose();
  }

  MealDraftItem? get _scaled {
    final item = widget.item;
    final amount = parseNumber(_amount.text);
    if (item == null || amount == null || amount <= 0) return null;
    if (fieldText(item.amount) == _amount.text.trim() && _unit == item.servingUnit) return item;
    return item.withAmount(amount, unit: _unit, food: widget.food);
  }

  void _rescale() {
    final next = _scaled;
    if (next == null || !widget.item!.nutrientsComplete) return;
    setState(() {
      for (final m in Metric.values) {
        _values[m]!.text = fieldText(next.value(m));
      }
    });
  }

  void _submit() {
    final name = _name.text.trim();
    final amount = parseNumber(_amount.text);
    if (name.isEmpty) return setState(() => _error = 'יש להזין שם');
    if (amount == null || amount <= 0) return setState(() => _error = 'יש להזין כמות גדולה מאפס');
    final values = <Metric, double?>{};
    for (final m in Metric.values) {
      final text = _values[m]!.text.trim();
      values[m] = parseNumber(text);
      if (text.isNotEmpty && values[m] == null) {
        return setState(() => _error = '${m.label}: יש להזין מספר תקין');
      }
    }
    final complete = values.values.every((v) => v != null);
    if (widget.item == null && !complete) {
      return setState(() => _error = 'יש למלא את כל הערכים. אם ערך הוא אפס, הזינו 0.');
    }
    final scaled = _scaled;
    final unchanged = scaled != null &&
        scaled.nutrientsComplete &&
        name == scaled.name &&
        Metric.values.every((m) => _values[m]!.text.trim() == fieldText(scaled.value(m)));
    if (unchanged) {
      // Confirming an item that needed review accepts its current values.
      if (scaled.needsReview) {
        return Navigator.pop(context, _manual(name, amount, values));
      }
      return Navigator.pop(
          context,
          scaled.patch({
            'values_verified': _verified,
            'estimated': _verified ? false : (scaled.valuesVerified || scaled.estimated),
            'save_to_library': _save,
          }));
    }
    Navigator.pop(context, _manual(name, amount, values));
  }

  MealDraftItem _manual(String name, double amount, Map<Metric, double?> values) => manualDraftItem(
      from: widget.item,
      name: name,
      amount: amount,
      unit: _unit,
      values: values,
      verified: _verified,
      saveToLibrary: _save);

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final canVerify = item == null || item.estimated || (item.valuesVerified && widget.food?.isVerified != true);
    return HGap(children: [
      HField(_name, 'שם המזון', number: false, key: const Key('health-item-name')),
      Row(children: [
        Expanded(child: HField(_amount, 'כמות שנאכלה', key: const Key('health-item-amount'), onChanged: (_) => _rescale())),
        const SizedBox(width: 10),
        Expanded(
          child: HUnitPicker(
              value: _unit,
              units: _units,
              onChanged: (u) {
                _unit = u;
                _rescale();
              }),
        ),
      ]),
      if (item != null && item.nutrientsComplete)
        HChips([
          for (final (k, label) in const [(0.5, 'חצי'), (1.0, 'כרגיל'), (1.5, '×1.5'), (2.0, 'כפול')])
            HChip(label, selected: _unit == item.servingUnit && _amount.text == fieldText(item.amount * k), onTap: () {
              _unit = item.servingUnit;
              _amount.text = fieldText(item.amount * k);
              _rescale();
            }),
        ]),
      Text('ערכים לכמות שנאכלה', style: hBold),
      if (item?.baseServingAmount != null && item!.baseCalories != null)
        Text('בסיס החישוב: ${healthKcalLabel(item.baseCalories!)} ל-${healthAmount(item.baseServingAmount!, item.baseServingUnit ?? item.servingUnit)}',
            style: hMuted),
      HNutrientFields(_values),
      if (_catalog) const Text('שינוי הערכים חל על הארוחה הזו בלבד. המזון בספרייה לא ישתנה.', style: hMuted),
      if (item != null && item.assumptions.isNotEmpty) Text('הנחות: ${item.assumptions.join(' · ')}', style: hMuted),
      if (item?.estimatedWeightG != null) Text('משקל משוער: ${healthGrams(item!.estimatedWeightG!)} גרם', style: hMuted),
      if (canVerify)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('הערכים מאומתים'),
          subtitle: const Text('כבוי = הערכים יסומנו כמשוערים'),
          value: _verified,
          onChanged: (v) => setState(() => _verified = v),
        ),
      if (item?.foodItemId == null)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('שמירה בספרייה לשימוש חוזר'),
          value: _save,
          onChanged: (v) => setState(() => _save = v),
        ),
      if (_error != null) Text(_error!, style: const TextStyle(color: HealthColors.over)),
      FilledButton(key: const Key('health-item-save'), onPressed: _submit, child: const Text('עדכון')),
    ]);
  }
}
