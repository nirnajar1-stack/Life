import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/layout/app_layout.dart';
import '../../../../core/layout/breakpoints.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../data/repositories/health_repository.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import 'meal_package_form_screen.dart';

class MealDraftReviewScreen extends ConsumerStatefulWidget {
  const MealDraftReviewScreen({
    super.key,
    required this.draft,
    this.geminiNotice,
  });

  final MealDraft draft;
  final String? geminiNotice;

  @override
  ConsumerState<MealDraftReviewScreen> createState() =>
      _MealDraftReviewScreenState();
}

class _MealDraftReviewScreenState extends ConsumerState<MealDraftReviewScreen> {
  late MealDraft _draft;
  late final TextEditingController _name;
  late String _mealType;
  var _mealTypeChanged = false;
  late DateTime _eatenAt;
  late List<MealDraftItem> _items;
  final _quantityControllers = <TextEditingController>[];
  final _calorieControllers = <TextEditingController>[];
  final _proteinControllers = <TextEditingController>[];
  final _carbControllers = <TextEditingController>[];
  final _fatControllers = <TextEditingController>[];
  final _fiberControllers = <TextEditingController>[];
  var _busy = false;
  String? _error;
  String? _geminiNotice;

  @override
  void initState() {
    super.initState();
    _geminiNotice = widget.geminiNotice;
    _applyDraft(widget.draft);
    _name = TextEditingController(text: _draft.name);
  }

  @override
  void dispose() {
    _name.dispose();
    _disposeItemControllers();
    super.dispose();
  }

  void _disposeItemControllers() {
    for (final controller in [
      ..._quantityControllers,
      ..._calorieControllers,
      ..._proteinControllers,
      ..._carbControllers,
      ..._fatControllers,
      ..._fiberControllers,
    ]) {
      controller.dispose();
    }
    _quantityControllers.clear();
    _calorieControllers.clear();
    _proteinControllers.clear();
    _carbControllers.clear();
    _fatControllers.clear();
    _fiberControllers.clear();
  }

  String _nutrientText(double? value) => value == null ? '' : healthGrams(value);

  double? _parsedNutrient(String text, double? fallback) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed) ?? fallback;
  }

  void _applyDraft(MealDraft draft) {
    _draft = draft;
    _mealType = draft.mealType ?? 'snack';
    _mealTypeChanged = false;
    _eatenAt = draft.eatenAt;
    _items = [...draft.items];
    _disposeItemControllers();
    _quantityControllers.addAll([
      for (final item in _items)
        TextEditingController(text: healthGrams(item.quantity)),
    ]);
    _calorieControllers.addAll([
      for (final item in _items)
        TextEditingController(text: _nutrientText(item.calories)),
    ]);
    _proteinControllers.addAll([
      for (final item in _items)
        TextEditingController(text: _nutrientText(item.proteinG)),
    ]);
    _carbControllers.addAll([
      for (final item in _items)
        TextEditingController(text: _nutrientText(item.carbsG)),
    ]);
    _fatControllers.addAll([
      for (final item in _items)
        TextEditingController(text: _nutrientText(item.fatG)),
    ]);
    _fiberControllers.addAll([
      for (final item in _items)
        TextEditingController(text: _nutrientText(item.fiberG)),
    ]);
  }

  List<MealDraftItem> _itemsWithEdits() {
    return [
      for (var i = 0; i < _items.length; i++)
        _editedItem(i),
    ];
  }

  MealDraftItem _editedItem(int index) {
    final item = _items[index];
    final quantity =
        double.tryParse(_quantityControllers[index].text.trim()) ?? item.quantity;
    final calories = _parsedNutrient(_calorieControllers[index].text, item.calories);
    final protein = _parsedNutrient(_proteinControllers[index].text, item.proteinG);
    final carbs = _parsedNutrient(_carbControllers[index].text, item.carbsG);
    final fat = _parsedNutrient(_fatControllers[index].text, item.fatG);
    final fiber = _parsedNutrient(_fiberControllers[index].text, item.fiberG);
    final nutrientsChanged = calories != item.calories ||
        protein != item.proteinG ||
        carbs != item.carbsG ||
        fat != item.fatG ||
        fiber != item.fiberG;
    return item.copyWith(
      quantity: quantity,
      calories: nutrientsChanged ? calories : item.calories,
      proteinG: nutrientsChanged ? protein : item.proteinG,
      carbsG: nutrientsChanged ? carbs : item.carbsG,
      fatG: nutrientsChanged ? fat : item.fatG,
      fiberG: nutrientsChanged ? fiber : item.fiberG,
      replaceNutrients: nutrientsChanged,
      manualEdit: nutrientsChanged || item.manualEdit,
      valuesVerified: item.valuesVerified,
    );
  }

  Future<void> _saveEdits() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref.read(healthActionsProvider).updateDraft(
            draftId: _draft.id,
            name: _name.text.trim(),
            mealType: _mealTypeChanged ? _mealType : null,
            items: _itemsWithEdits(),
            eatenAt: _eatenAt,
          );
      if (!mounted) return;
      setState(() => _applyDraft(updated));
    } catch (error) {
      setState(() => _error = 'עדכון הטיוטה נכשל: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commit({List<Map<String, String>> acceptLinks = const []}) async {
    await _saveEdits();
    if (!mounted || !_draft.canCommit) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(healthActionsProvider).commitDraft(
            _draft.id,
            saveItemIds: [
              for (final item in _items)
                if (item.saveToLibrary && item.id.isNotEmpty) item.id,
            ],
            acceptLinks: acceptLinks,
          );
      if (!mounted) return;
      if (result.packageSuggestion != null) {
        await _handleSuggestion(result.packageSuggestion!);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on HealthFunctionException catch (error) {
      if (error.code == 'food_match_conflict' && error.conflicts.isNotEmpty) {
        final accepted = await _confirmConflicts(error.conflicts);
        if (accepted == true && mounted) {
          await _commit(acceptLinks: [
            for (final conflict in error.conflicts)
              {
                'draft_item_id': conflict.draftItemId,
                'food_item_id': conflict.foodItemId,
              },
          ]);
        } else if (mounted) {
          setState(() => _error = 'הארוחה לא אושרה. אפשר לשנות את שם המזון או לאשר את ההתאמה.');
        }
      } else if (error.code == 'draft_changed' && error.draft != null) {
        setState(() {
          _applyDraft(error.draft!);
          _error = 'הערכים השתנו. צריך לאשר שוב.';
        });
      } else {
        setState(() => _error = 'אישור הארוחה נכשל: ${error.code}');
      }
    } catch (error) {
      setState(() => _error = 'אישור הארוחה נכשל: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirmConflicts(List<FoodMatchConflict> conflicts) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('נמצא מזון קיים עם ערכים אחרים'),
        content: Text(
          conflicts
              .map((conflict) =>
                  '${conflict.name}: ${healthKcalLabel(conflict.calories)} למנה של ${healthGrams(conflict.servingAmount)} ${healthServingUnitLabel(conflict.servingUnit)}')
              .join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('חזרה לעריכה'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('קשר למזון הקיים'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSuggestion(PackageSuggestion suggestion) async {
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('לשמור כחבילה?'),
        content: const Text('הארוחה הזו חזרה על עצמה. אפשר לשמור אותה כחבילה.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('לא עכשיו'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('שמור כחבילה'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (save != true) {
      await ref
          .read(healthActionsProvider)
          .dismissPackageSuggestion(suggestion.patternKey);
      return;
    }
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MealPackageFormScreen(
          suggestedName: _draft.name,
          suggestedMealType: _mealType,
          suggestedItems: [
            for (final item in _items)
              MealPackageSuggestionItem(
                foodItemId: item.foodItemId,
                name: item.name,
                brand: item.brand,
                quantity: item.quantity,
                servingAmount: item.servingAmount,
                servingUnit: item.servingUnit,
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
          ],
          patternKey: suggestion.patternKey,
        ),
      ),
    );
    if (saved != true && mounted) {
      await ref
          .read(healthActionsProvider)
          .dismissPackageSuggestion(suggestion.patternKey);
    }
  }

  Future<void> _discard() async {
    setState(() => _busy = true);
    try {
      await ref.read(healthActionsProvider).discardDraft(_draft.id);
      if (!mounted) return;
      Navigator.of(context).pop(false);
    } catch (error) {
      setState(() => _error = 'מחיקת הטיוטה נכשלה: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime() async {
    final wall = jerusalemDateTime(_eatenAt);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: wall.hour, minute: wall.minute),
    );
    if (picked == null) return;
    final offset = wall.difference(_eatenAt.toUtc());
    final nextWall = DateTime.utc(
      wall.year,
      wall.month,
      wall.day,
      picked.hour,
      picked.minute,
    );
    setState(() => _eatenAt = nextWall.subtract(offset));
    await _saveEdits();
  }

  Future<FoodItem?> _pickFood() async {
    final foods = ref.read(healthFoodsProvider).valueOrNull ?? const <FoodItem>[];
    return showModalBottomSheet<FoodItem>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          children: [
            const ListTile(title: Text('בחירת מזון')),
            for (final food in foods)
              ListTile(
                title: Text(food.name),
                subtitle: food.estimated ? const Text('משוער') : null,
                onTap: () => Navigator.pop(context, food),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _replaceItem(int index) async {
    final food = await _pickFood();
    if (food == null) return;
    setState(() {
      _items[index] = _items[index].copyWith(
        name: food.name,
        foodItemId: food.id,
        servingAmount: food.servingAmount,
        servingUnit: food.servingUnit,
      );
    });
    await _saveEdits();
  }

  Future<void> _chooseCandidate(int index, MealDraftCandidate candidate) async {
    setState(() {
      _items[index] = _items[index].copyWith(
        name: candidate.name,
        foodItemId: candidate.id,
      );
    });
    await _saveEdits();
  }

  Future<void> _addItem() async {
    final food = await _pickFood();
    if (food == null) return;
    setState(() {
      _items.add(
        MealDraftItem(
          id: '',
          name: food.name,
          foodItemId: food.id,
          quantity: 1,
          servingAmount: food.servingAmount,
          servingUnit: food.servingUnit,
          calories: food.calories,
          proteinG: food.proteinG,
          carbsG: food.carbsG,
          fatG: food.fatG,
          fiberG: food.fiberG,
          resolved: true,
          estimated: food.estimated,
          nutritionSource: food.estimated ? 'ai_estimate' : 'catalog',
          assumptions: food.assumptions,
          estimatedWeightG: food.estimatedWeightG,
          valuesVerified: food.isVerified,
        ),
      );
      _quantityControllers.add(TextEditingController(text: '1'));
      _calorieControllers.add(TextEditingController(text: healthGrams(food.calories)));
      _proteinControllers.add(TextEditingController(text: healthGrams(food.proteinG)));
      _carbControllers.add(TextEditingController(text: healthGrams(food.carbsG)));
      _fatControllers.add(TextEditingController(text: healthGrams(food.fatG)));
      _fiberControllers.add(TextEditingController(text: healthGrams(food.fiberG)));
    });
    await _saveEdits();
  }

  Future<void> _removeItem(int index) async {
    setState(() {
      _items.removeAt(index);
      _quantityControllers.removeAt(index).dispose();
      _calorieControllers.removeAt(index).dispose();
      _proteinControllers.removeAt(index).dispose();
      _carbControllers.removeAt(index).dispose();
      _fatControllers.removeAt(index).dispose();
      _fiberControllers.removeAt(index).dispose();
    });
    await _saveEdits();
  }

  @override
  Widget build(BuildContext context) {
    final wall = jerusalemDateTime(_eatenAt);
    final timeLabel = DateFormat('HH:mm').format(wall);
    final totals = _DraftTotals.fromItems(_items);

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('אישור ארוחה')),
      body: AppLayout.constrain(
        context: context,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Text(
              _draft.rawText ?? _draft.name,
              key: const Key('health-draft-raw'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
            ),
            if (_geminiNotice != null) ...[
              const SizedBox(height: 8),
              Text(
                _geminiNotice!,
                key: const Key('health-draft-gemini'),
                style: const TextStyle(color: AppColors.warning),
              ),
            ],
            const SizedBox(height: 12),
            const Text('שם'),
            const SizedBox(height: 6),
            TextField(
              key: const Key('health-draft-name'),
              controller: _name,
            ),
            const SizedBox(height: 12),
            const Text('שעת אכילה'),
            const SizedBox(height: 6),
            OutlinedButton(
              key: const Key('health-draft-time'),
              onPressed: _busy ? null : _pickTime,
              child: Text(timeLabel),
            ),
            const SizedBox(height: 12),
            const Text('סוג ארוחה'),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              key: ValueKey('health-draft-meal-type-$_mealType'),
              initialValue: _mealType,
              items: [
                for (final type in healthMealTypes)
                  DropdownMenuItem(
                    value: type,
                    child: Text(healthMealTypeLabel(type)),
                  ),
              ],
              onChanged: (value) => setState(() {
                _mealType = value ?? _mealType;
                _mealTypeChanged = true;
              }),
            ),
            const SizedBox(height: 8),
            Text(
              'מקור סוג הארוחה: ${healthMealTypeSourceLabel(_draft.mealTypeSource)}',
              key: const Key('health-draft-meal-source'),
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < _items.length; i++) _itemCard(i),
            TextButton(
              key: const Key('health-draft-add-item'),
              onPressed: _busy ? null : _addItem,
              child: const Text('הוסף פריט'),
            ),
            OutlinedButton(
              key: const Key('health-draft-update'),
              onPressed: _busy ? null : _saveEdits,
              child: const Text('עדכן טיוטה'),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: contentMaxWidthFor(MediaQuery.sizeOf(context).width),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    totals.complete
                        ? 'סיכום: ${healthKcalLabel(totals.calories!)} · ${healthGrams(totals.proteinG!)}g חלבון · ${healthGrams(totals.carbsG!)}g פחמימות · ${healthGrams(totals.fatG!)}g שומן · ${healthGrams(totals.fiberG!)}g סיבים'
                        : 'סיכום חלקי: חסרים ערכים, אין להציג אותו כסיכום מלא',
                    key: const Key('health-draft-summary'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (_draft.blockReason != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'לא ניתן לאשר: ${healthBlockReasonLabel(_draft.blockReason!)}',
                      key: const Key('health-draft-block'),
                      style: const TextStyle(color: AppColors.danger),
                    ),
                  ],
                  if (_error != null)
                    Text(_error!, style: const TextStyle(color: AppColors.danger)),
                  const SizedBox(height: 8),
                  Semantics(
                    identifier: 'health-draft-commit',
                    button: true,
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('health-draft-commit'),
                        onPressed: _busy || !_draft.canCommit ? null : () => _commit(),
                        child: Text(_busy ? 'שומר...' : 'אשר ארוחה'),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('health-draft-discard'),
                    onPressed: _busy ? null : _discard,
                    child: const Text('בטל טיוטה'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemCard(int index) {
    final item = _items[index];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (!item.resolved || item.needsReview)
                  const Icon(Icons.help_outline, color: AppColors.warning),
              ],
            ),
            if (item.estimated)
              const Text(
                'משוער',
                key: Key('health-draft-estimated'),
                style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700),
              ),
            if (item.estimated || item.valuesVerified)
              CheckboxListTile(
                key: Key('health-draft-verify-$index'),
                contentPadding: EdgeInsets.zero,
                title: const Text('אימתתי את הערכים'),
                value: item.valuesVerified,
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                          _items[index] = item.copyWith(
                            valuesVerified: value ?? false,
                          );
                        }),
              ),
            if (!item.resolved)
              Text(
                item.reason == 'ambiguous_match' ? 'לא ודאי' : 'לא זוהה',
                style: const TextStyle(color: AppColors.warning),
              ),
            if (item.estimatedWeightG != null)
              Text('משקל משוער: ${healthGrams(item.estimatedWeightG!)} גרם'),
            if (item.assumptions.isNotEmpty)
              Text('הנחות: ${item.assumptions.join(' · ')}'),
            const SizedBox(height: 8),
            TextField(
              key: Key('health-draft-qty-$index'),
              controller: _quantityControllers[index],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText:
                    'כמות × ${healthGrams(item.servingAmount)} ${healthServingUnitLabel(item.servingUnit)}',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: Key('health-draft-calories-$index'),
              controller: _calorieControllers[index],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'קלוריות'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: Key('health-draft-protein-$index'),
              controller: _proteinControllers[index],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'חלבון'),
            ),
            const SizedBox(height: 8),
            ExpansionTile(
              key: Key('health-draft-extra-$index'),
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: item.carbsG == null || item.fatG == null || item.fiberG == null,
              title: const Text('ערכים נוספים'),
              children: [
                TextField(
                  key: Key('health-draft-carbs-$index'),
                  controller: _carbControllers[index],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'פחמימות'),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: Key('health-draft-fat-$index'),
                  controller: _fatControllers[index],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'שומן'),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: Key('health-draft-fiber-$index'),
                  controller: _fiberControllers[index],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'סיבים'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              item.nutrientsComplete
                  ? '${healthOptionalKcal(item.calories)} · ${healthOptionalGrams(item.proteinG)} חלבון · ${healthOptionalGrams(item.carbsG)} פחמימות · ${healthOptionalGrams(item.fatG)} שומן · ${healthOptionalGrams(item.fiberG)} סיבים'
                  : 'חסרים ערכים תזונתיים',
            ),
            if (item.foodItemId == null)
              CheckboxListTile(
                key: Key('health-draft-save-$index'),
                contentPadding: EdgeInsets.zero,
                title: const Text('שמור מזון זה לשימוש חוזר'),
                value: item.saveToLibrary,
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                          _items[index] = item.copyWith(saveToLibrary: value ?? false);
                        }),
              ),
            if (item.candidates.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  for (final candidate in item.candidates)
                    ActionChip(
                      label: Text(candidate.name),
                      onPressed:
                          _busy ? null : () => _chooseCandidate(index, candidate),
                    ),
                ],
              ),
            Row(
              children: [
                TextButton(
                  onPressed: _busy ? null : () => _replaceItem(index),
                  child: const Text('החלף'),
                ),
                TextButton(
                  onPressed: _busy || _items.length == 1
                      ? null
                      : () => _removeItem(index),
                  child: const Text('הסר'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DraftTotals {
  const _DraftTotals({
    required this.complete,
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.fiberG,
  });

  final bool complete;
  final double? calories;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final double? fiberG;

  factory _DraftTotals.fromItems(List<MealDraftItem> items) {
    if (items.isEmpty || items.any((item) => !item.nutrientsComplete)) {
      return const _DraftTotals(complete: false);
    }
    return _DraftTotals(
      complete: true,
      calories: items.fold<double>(0, (sum, item) => sum + item.calories!),
      proteinG: items.fold<double>(0, (sum, item) => sum + item.proteinG!),
      carbsG: items.fold<double>(0, (sum, item) => sum + item.carbsG!),
      fatG: items.fold<double>(0, (sum, item) => sum + item.fatG!),
      fiberG: items.fold<double>(0, (sum, item) => sum + item.fiberG!),
    );
  }
}
