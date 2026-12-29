import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    if (_name.text.trim().isEmpty || _items.isEmpty) {
      setState(() => _error = 'חבילה צריכה שם ולפחות פריט אחד');
      return;
    }
    final unsaved = _items.where((item) => item.needsFoodCreation).toList();
    if (unsaved.isNotEmpty && !_createFoods) {
      setState(() => _error = 'יש לאשר יצירת מזונות חדשים לפני שמירת החבילה');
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
          setState(() => _error = 'החבילה נשמרה, אבל הקישור לדפוס נכשל');
          return;
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      setState(() => _error = 'שמירת החבילה נכשלה');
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

    return HFormPage(
      title: widget.mealPackage == null ? 'ארוחה קבועה חדשה' : 'עריכת ארוחה קבועה',
        children: [
          TextField(
            key: const Key('health-package-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'שם'),
          ),
          DropdownButtonFormField<String>(
            initialValue: _mealType,
            items: [
              for (final type in healthMealTypes)
                DropdownMenuItem(
                  value: type,
                  child: Text(healthMealTypeLabel(type)),
                ),
            ],
            onChanged: (value) => setState(() => _mealType = value ?? 'other'),
            decoration: const InputDecoration(labelText: 'סוג ארוחה'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('מועדף'),
            value: _favorite,
            onChanged: (value) => setState(() => _favorite = value),
          ),
          const Text('פריטים', style: TextStyle(fontWeight: FontWeight.w700)),
          for (var i = 0; i < _items.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                foodsById[_items[i].foodItemId]?.name ??
                    _items[i].name ??
                    'מזון',
              ),
              onTap: () => _editAmount(i),
              subtitle: Text(
                '${healthAmount(_items[i].quantity * _items[i].servingAmount, _items[i].servingUnit)} · הקישו לשינוי',
              ),
              trailing: IconButton(
                tooltip: 'הסרה',
                onPressed: () => setState(() => _items.removeAt(i)),
                icon: const Icon(Icons.close),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final food in foods)
                ActionChip(
                  label: Text(food.name),
                  onPressed: () => _addFood(food),
                ),
            ],
          ),
          if (_items.any((item) => item.needsFoodCreation))
            CheckboxListTile(
              key: const Key('health-package-create-foods'),
              contentPadding: EdgeInsets.zero,
              title: const Text('צור את המזונות החדשים יחד עם החבילה'),
              value: _createFoods,
              onChanged: (value) => setState(() => _createFoods = value ?? false),
            ),
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: HealthColors.over)),
          ],
          Semantics(
            identifier: 'health-package-save',
            button: true,
            child: FilledButton(
              key: const Key('health-package-save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'שומר...' : 'שמירה'),
            ),
          ),
        ],
    );
  }
}
