import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/health_pickers.dart';
import '../widgets/health_ui.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';

class MealPackageFormScreen extends ConsumerStatefulWidget {
  const MealPackageFormScreen({
    super.key,
    this.mealPackage,
    this.suggestedName,
    this.suggestedMealType,
    this.suggestedItems = const [],
    this.patternKey,
  });

  final MealPackage? mealPackage;
  final String? suggestedName;
  final String? suggestedMealType;
  final List<MealPackageSuggestionItem> suggestedItems;
  final String? patternKey;

  @override
  ConsumerState<MealPackageFormScreen> createState() =>
      _MealPackageFormScreenState();
}

class _MealPackageFormScreenState extends ConsumerState<MealPackageFormScreen> {
  final _name = TextEditingController();
  var _mealType = 'other';
  var _favorite = false;
  var _saving = false;
  String? _error;
  String? _savedPackageId;
  final _items = <MealPackageItem>[];
  var _createFoods = false;

  @override
  void initState() {
    super.initState();
    final mealPackage = widget.mealPackage;
    if (mealPackage != null) {
      _name.text = mealPackage.name;
      _mealType = mealPackage.mealType ?? 'other';
      _favorite = mealPackage.isFavorite;
      _items.addAll(mealPackage.items);
      return;
    }
    if (widget.suggestedName != null) _name.text = widget.suggestedName!;
    if (widget.suggestedMealType != null) _mealType = widget.suggestedMealType!;
    for (var i = 0; i < widget.suggestedItems.length; i++) {
      final item = widget.suggestedItems[i];
      _items.add(
        MealPackageItem(
          foodItemId: item.foodItemId,
          name: item.name,
          brand: item.brand,
          quantity: item.quantity,
          servingAmount: item.servingAmount,
          servingUnit: item.servingUnit,
          sortOrder: i + 1,
          baseServingAmount: item.baseServingAmount,
          baseServingUnit: item.baseServingUnit,
          baseCalories: item.baseCalories,
          baseProteinG: item.baseProteinG,
          baseCarbsG: item.baseCarbsG,
          baseFatG: item.baseFatG,
          baseFiberG: item.baseFiberG,
          assumptions: item.assumptions,
          estimatedWeightG: item.estimatedWeightG,
          valuesVerified: item.valuesVerified,
        ),
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty || _items.isEmpty) {
      setState(() => _error = 'יש להזין שם ולהוסיף לפחות רכיב אחד');
      return;
    }
    final unsaved = _items.where((item) => item.needsFoodCreation).toList();
    if (unsaved.isNotEmpty && !_createFoods) {
      setState(() => _error = 'יש לאשר יצירת מזונות חדשים לפני השמירה');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref.read(healthActionsProvider).savePackage(
            packageId: widget.mealPackage?.id ?? _savedPackageId,
            name: _name.text.trim(),
            mealType: _mealType,
            description: widget.mealPackage?.description,
            isFavorite: _favorite,
            items: _items,
            createFoods: _createFoods,
          );
      _savedPackageId = saved.id;
      final patternKey = widget.patternKey;
      if (patternKey != null) {
        try {
          await ref.read(healthActionsProvider).linkSavedPackage(
                patternKey: patternKey,
                packageId: saved.id,
              );
        } catch (_) {
          if (!mounted) return;
          setState(() => _error = 'הארוחה הקבועה נשמרה, אבל הקישור נכשל');
          return;
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = healthError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editAmount(int i) async {
    final item = _items[i];
    final c = TextEditingController(text: fieldText(item.quantity * item.servingAmount));
    final amount = await hSheet<double>(
      context,
      'שינוי כמות',
      (ctx) => HGap(children: [
        HField(c, 'כמות', suffix: healthServingUnitLabel(item.servingUnit)),
        FilledButton(onPressed: () => Navigator.pop(ctx, parseNumber(c.text)), child: const Text('עדכון')),
      ]),
    );
    if (amount == null || amount <= 0 || !mounted) return;
    setState(() => _items[i] = MealPackageItem(
          foodItemId: item.foodItemId,
          name: item.name,
          brand: item.brand,
          quantity: amount / item.servingAmount,
          servingAmount: item.servingAmount,
          servingUnit: item.servingUnit,
          sortOrder: item.sortOrder,
          baseServingAmount: item.baseServingAmount,
          baseServingUnit: item.baseServingUnit,
          baseCalories: item.baseCalories,
          baseProteinG: item.baseProteinG,
          baseCarbsG: item.baseCarbsG,
          baseFatG: item.baseFatG,
          baseFiberG: item.baseFiberG,
          assumptions: item.assumptions,
          estimatedWeightG: item.estimatedWeightG,
          valuesVerified: item.valuesVerified,
        ));
  }

  void _addFood(FoodItem food) {
    setState(() {
      _items.add(
        MealPackageItem(
          foodItemId: food.id,
          quantity: food.usualAmount / food.servingAmount,
          servingAmount: food.servingAmount,
          servingUnit: food.servingUnit,
          sortOrder: _items.length + 1,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final foods =
        ref.watch(healthFoodsProvider).valueOrNull ?? const <FoodItem>[];
    final foodsById = {for (final food in foods) food.id: food};

    double? kcal(MealPackageItem i) {
      final food = foodsById[i.foodItemId];
      if (food == null) return null;
      final conv = food.unitFactor(i.servingUnit, food.servingUnit);
      return conv == null ? null : food.calories * i.quantity * i.servingAmount * conv / food.servingAmount;
    }

    final total = _items.fold(0.0, (s, i) => s + (kcal(i) ?? 0));
    return HFormPage(
      title: widget.mealPackage == null ? 'ארוחה קבועה חדשה' : 'עריכת ארוחה קבועה',
      error: _error,
      action: Semantics(
        identifier: 'health-package-save',
        button: true,
        child: FilledButton(
          key: const Key('health-package-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'שומר…' : 'שמירה'),
        ),
      ),
      children: [
        HCard(title: 'פרטי הארוחה', child: HGap(children: [
          HField(_name, 'שם', number: false, key: const Key('health-package-name')),
          HChips([
            for (final t in mealOrder)
              HChip(healthMealTypeLabel(t), selected: _mealType == t, onTap: () => setState(() => _mealType = t)),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('מועדף'),
            value: _favorite,
            onChanged: (value) => setState(() => _favorite = value),
          ),
        ])),
        HCard(
          title: 'רכיבים',
          trailing: total > 0 ? Text(healthKcalLabel(total), style: hNum) : null,
          child: HGap(gap: 8, children: [
            if (_items.isEmpty) const Text('הוסיפו את המזונות שמרכיבים את הארוחה.', style: hMuted),
            for (var i = 0; i < _items.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(foodsById[_items[i].foodItemId]?.name ?? _items[i].name ?? 'מזון בארכיון', style: hBold),
                onTap: () => _editAmount(i),
                subtitle: Text(
                    '${healthAmount(_items[i].quantity * _items[i].servingAmount, _items[i].servingUnit)}${kcal(_items[i]) == null ? '' : ' · ${healthKcalLabel(kcal(_items[i])!)}'} · הקישו לשינוי'),
                trailing: IconButton(
                  tooltip: 'הסרה',
                  onPressed: () => setState(() => _items.removeAt(i)),
                  icon: const Icon(Icons.close),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await pickFoods(context);
                picked?.forEach(_addFood);
              },
              icon: const Icon(Icons.add),
              label: const Text('הוספת רכיבים'),
            ),
            if (_items.any((item) => item.needsFoodCreation))
              CheckboxListTile(
                key: const Key('health-package-create-foods'),
                contentPadding: EdgeInsets.zero,
                title: const Text('יצירת המזונות החדשים בספרייה'),
                value: _createFoods,
                onChanged: (value) => setState(() => _createFoods = value ?? false),
              ),
          ]),
        ),
      ],
    );
  }
}
