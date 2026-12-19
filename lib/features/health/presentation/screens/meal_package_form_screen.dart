import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';

class MealPackageFormScreen extends ConsumerStatefulWidget {
  const MealPackageFormScreen({super.key, this.mealPackage});

  final MealPackage? mealPackage;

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
  final _items = <MealPackageItem>[];

  @override
  void initState() {
    super.initState();
    final mealPackage = widget.mealPackage;
    if (mealPackage == null) return;
    _name.text = mealPackage.name;
    _mealType = mealPackage.mealType ?? 'other';
    _favorite = mealPackage.isFavorite;
    _items.addAll(mealPackage.items);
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
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(healthActionsProvider).savePackage(
            packageId: widget.mealPackage?.id,
            name: _name.text.trim(),
            mealType: _mealType,
            isFavorite: _favorite,
            items: _items,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      setState(() => _error = 'שמירת החבילה נכשלה');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _addFood(FoodItem food) {
    setState(() {
      _items.add(
        MealPackageItem(
          foodItemId: food.id,
          quantity: 1,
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

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Text(widget.mealPackage == null ? 'חבילה חדשה' : 'עריכת חבילה'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('health-package-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'שם'),
          ),
          const SizedBox(height: 12),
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
              title: Text(foodsById[_items[i].foodItemId]?.name ?? 'מזון'),
              subtitle: Text(
                '${_items[i].quantity} × ${_items[i].servingAmount} ${_items[i].servingUnit}',
              ),
              trailing: IconButton(
                onPressed: () => setState(() => _items.removeAt(i)),
                icon: const Icon(Icons.close),
              ),
            ),
          const SizedBox(height: 8),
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
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          ],
          const SizedBox(height: 16),
          Semantics(
            identifier: 'health-package-save',
            button: true,
            child: FilledButton(
              key: const Key('health-package-save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'שומר...' : 'שמור חבילה'),
            ),
          ),
        ],
      ),
    );
  }
}
