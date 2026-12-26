import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/layout/app_layout.dart';
import '../../../../core/layout/breakpoints.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/repositories/health_repository.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import 'meal_package_form_screen.dart';

class MealDraftReviewScreen extends ConsumerStatefulWidget {
  const MealDraftReviewScreen({super.key, required this.draft});

  final MealDraft draft;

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
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _applyDraft(widget.draft);
    _name = TextEditingController(text: _draft.name);
  }

  @override
  void dispose() {
    _name.dispose();
    for (final controller in _quantityControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _applyDraft(MealDraft draft) {
    _draft = draft;
    _mealType = draft.mealType ?? 'snack';
    _mealTypeChanged = false;
    _eatenAt = draft.eatenAt;
    _items = [...draft.items];
    for (final controller in _quantityControllers) {
      controller.dispose();
    }
    _quantityControllers
      ..clear()
      ..addAll([
        for (final item in _items)
          TextEditingController(text: healthGrams(item.quantity)),
      ]);
  }

  List<MealDraftItem> _itemsWithEditedQuantities() {
    return [
      for (var i = 0; i < _items.length; i++)
        _items[i].copyWith(
          quantity: double.tryParse(_quantityControllers[i].text.trim()) ??
              _items[i].quantity,
        ),
    ];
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
            items: _itemsWithEditedQuantities(),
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

  Future<void> _commit() async {
    await _saveEdits();
    if (!mounted || !_draft.canCommit) return;
    setState(() => _busy = true);
    try {
      final result =
          await ref.read(healthActionsProvider).commitDraft(_draft.id);
      if (!mounted) return;
      if (result.packageSuggestion != null) {
        await _handleSuggestion(result.packageSuggestion!);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on HealthFunctionException catch (error) {
      if (error.code == 'draft_changed' && error.draft != null) {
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
              if (item.foodItemId != null)
                (
                  foodItemId: item.foodItemId!,
                  quantity: item.quantity,
                  servingAmount: item.servingAmount,
                  servingUnit: item.servingUnit,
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
          calories: 0,
          proteinG: 0,
          carbsG: 0,
          fatG: 0,
          fiberG: 0,
          resolved: true,
        ),
      );
      _quantityControllers.add(TextEditingController(text: '1'));
    });
    await _saveEdits();
  }

  Future<void> _removeItem(int index) async {
    setState(() {
      _items.removeAt(index);
      _quantityControllers.removeAt(index).dispose();
    });
    await _saveEdits();
  }

  @override
  Widget build(BuildContext context) {
    final wall = jerusalemDateTime(_eatenAt);
    final timeLabel = DateFormat('HH:mm').format(wall);
    final totals = _items.fold<_DraftTotals>(
      const _DraftTotals(),
      (sum, item) => sum.add(item),
    );

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('אישור ארוחה')),
      body: AppLayout.constrain(
        context: context,
        child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          Text(
            _draft.rawText ?? _draft.name,
            key: const Key('health-draft-raw'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
          ),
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
                    'סיכום: ${healthKcalLabel(totals.calories)} · ${healthGrams(totals.proteinG)}g חלבון · ${healthGrams(totals.carbsG)}g פחמימות · ${healthGrams(totals.fatG)}g שומן · ${healthGrams(totals.fiberG)}g סיבים',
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
                        onPressed: _busy || !_draft.canCommit ? null : _commit,
                        child: Text(_busy ? 'שומר...' : 'אשר ארוחה'),
                      ),
                    ),
                  ),
                  TextButton(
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
                if (!item.resolved)
                  const Icon(Icons.help_outline, color: AppColors.warning),
              ],
            ),
            if (!item.resolved)
              Text(
                item.reason == 'ambiguous_match' ? 'לא ודאי' : 'לא זוהה',
                style: const TextStyle(color: AppColors.warning),
              ),
            const SizedBox(height: 8),
            TextField(
              key: Key('health-draft-qty-$index'),
              controller: _quantityControllers[index],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText:
                    'כמות · ${healthGrams(item.servingAmount)} ${healthServingUnitLabel(item.servingUnit)}',
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.resolved
                  ? '${healthKcalLabel(item.calories)} · ${healthGrams(item.proteinG)}g חלבון · ${healthGrams(item.carbsG)}g פחמימות · ${healthGrams(item.fatG)}g שומן · ${healthGrams(item.fiberG)}g סיבים'
                  : 'אין ערכים תזונתיים עד לבחירת מזון',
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
    this.calories = 0,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
    this.fiberG = 0,
  });

  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;

  _DraftTotals add(MealDraftItem item) {
    return _DraftTotals(
      calories: calories + item.calories,
      proteinG: proteinG + item.proteinG,
      carbsG: carbsG + item.carbsG,
      fatG: fatG + item.fatG,
      fiberG: fiberG + item.fiberG,
    );
  }
}
