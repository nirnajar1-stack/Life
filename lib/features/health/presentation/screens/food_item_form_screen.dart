import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/food_item_model.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';

class FoodItemFormScreen extends ConsumerStatefulWidget {
  const FoodItemFormScreen({super.key, this.food});

  final FoodItem? food;

  @override
  ConsumerState<FoodItemFormScreen> createState() => _FoodItemFormScreenState();
}

class _FoodItemFormScreenState extends ConsumerState<FoodItemFormScreen> {
  final _name = TextEditingController();
  final _serving = TextEditingController(text: '1');
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _fiber = TextEditingController();
  var _unit = 'unit';
  var _favorite = false;
  var _verified = false;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final food = widget.food;
    if (food == null) return;
    _name.text = food.name;
    _serving.text = food.servingAmount.toString();
    _calories.text = food.calories.toString();
    _protein.text = food.proteinG.toString();
    _carbs.text = food.carbsG.toString();
    _fat.text = food.fatG.toString();
    _fiber.text = food.fiberG.toString();
    _unit = food.servingUnit;
    _favorite = food.isFavorite;
    _verified = food.isVerified;
  }

  @override
  void dispose() {
    _name.dispose();
    _serving.dispose();
    _calories.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    _fiber.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'שם המזון חובה');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(healthActionsProvider).saveFood(
            FoodItem(
              id: widget.food?.id ?? '',
              name: _name.text.trim(),
              servingAmount: double.parse(_serving.text.trim()),
              servingUnit: _unit,
              calories: double.parse(_calories.text.trim()),
              proteinG: double.parse(_protein.text.trim()),
              carbsG: double.parse(_carbs.text.trim()),
              fatG: double.parse(_fat.text.trim()),
              fiberG: double.parse(_fiber.text.trim()),
              isFavorite: _favorite,
              usageCount: widget.food?.usageCount ?? 0,
              archived: false,
              source: widget.food?.source ?? 'manual',
              isVerified: widget.food?.isVerified ?? false,
              assumptions: widget.food?.assumptions ?? const [],
              estimatedWeightG: widget.food?.estimatedWeightG,
            ),
          );
      if (_verified && widget.food?.estimated == true) {
        await ref.read(healthActionsProvider).verifyFood(widget.food!.id);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      setState(() => _error = 'שמירת המזון נכשלה');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Text(widget.food == null ? 'מזון חדש' : 'עריכת מזון'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('health-food-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'שם'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _serving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'כמות מנה'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _unit,
            items: [
              for (final unit in healthServingUnits)
                DropdownMenuItem(value: unit, child: Text(unit)),
            ],
            onChanged: (value) => setState(() => _unit = value ?? 'unit'),
            decoration: const InputDecoration(labelText: 'יחידה'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('health-food-calories'),
            controller: _calories,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'קלוריות'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _protein,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'חלבון'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _carbs,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'פחמימות'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _fat,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'שומן'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _fiber,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'סיבים'),
          ),
          if (widget.food?.estimatedWeightG != null)
            Text('משקל משוער: ${healthGrams(widget.food!.estimatedWeightG!)} גרם'),
          if (widget.food?.assumptions.isNotEmpty == true)
            Text('הנחות: ${widget.food!.assumptions.join(' · ')}'),
          if (widget.food?.estimated == true || widget.food?.isVerified == true)
            CheckboxListTile(
              key: const Key('health-food-verify'),
              contentPadding: EdgeInsets.zero,
              title: const Text('אימתתי את הערכים'),
              value: _verified,
              onChanged: widget.food?.isVerified == true
                  ? null
                  : (value) => setState(() => _verified = value ?? false),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('מועדף'),
            value: _favorite,
            onChanged: (value) => setState(() => _favorite = value),
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          const SizedBox(height: 12),
          Semantics(
            identifier: 'health-food-save',
            button: true,
            child: FilledButton(
              key: const Key('health-food-save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'שומר...' : 'שמור'),
            ),
          ),
        ],
      ),
    );
  }
}
