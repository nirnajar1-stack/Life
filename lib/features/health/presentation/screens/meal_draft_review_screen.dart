import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/repositories/health_repository.dart';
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
  late List<MealDraftItem> _items;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
    _name = TextEditingController(text: _draft.name);
    _mealType = _draft.mealType ?? 'snack';
    _items = [..._draft.items];
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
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
            mealType: _mealType,
            items: _items,
          );
      if (!mounted) return;
      setState(() {
        _draft = updated;
        _items = [...updated.items];
        _mealType = updated.mealType ?? _mealType;
      });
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
          _draft = error.draft!;
          _items = [...error.draft!.items];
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('אישור ארוחה')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _draft.rawText ?? _draft.name,
            key: const Key('health-draft-raw'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
          ),
          const SizedBox(height: 8),
          Text(
            'מקור סוג הארוחה: ${healthMealTypeSourceLabel(_draft.mealTypeSource)}',
            key: const Key('health-draft-meal-source'),
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          const Text('שם'),
          const SizedBox(height: 6),
          TextField(
            key: const Key('health-draft-name'),
            controller: _name,
          ),
          const SizedBox(height: 12),
          const Text('סוג ארוחה'),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            key: const Key('health-draft-meal-type'),
            initialValue: _mealType,
            items: [
              for (final type in healthMealTypes)
                DropdownMenuItem(
                  value: type,
                  child: Text(healthMealTypeLabel(type)),
                ),
            ],
            onChanged: (value) => setState(() => _mealType = value ?? _mealType),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < _items.length; i++)
            Card(
              child: ListTile(
                title: Text(_items[i].name),
                subtitle: Text(
                  _items[i].resolved
                      ? '${healthGrams(_items[i].quantity)} × ${healthGrams(_items[i].servingAmount)} ${healthServingUnitLabel(_items[i].servingUnit)} · ${healthKcal(_items[i].calories)} קלוריות'
                      : (_items[i].reason ?? 'לא זוהה'),
                ),
                trailing: _items[i].resolved
                    ? null
                    : const Icon(Icons.help_outline, color: AppColors.warning),
              ),
            ),
          if (_draft.blockReason != null)
            Text(
              'לא ניתן לאשר: ${_draft.blockReason}',
              key: const Key('health-draft-block'),
              style: const TextStyle(color: AppColors.danger),
            ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          const SizedBox(height: 16),
          Semantics(
            identifier: 'health-draft-commit',
            button: true,
            child: FilledButton(
              key: const Key('health-draft-commit'),
              onPressed: _busy || !_draft.canCommit ? null : _commit,
              child: Text(_busy ? 'שומר...' : 'אשר ארוחה'),
            ),
          ),
          TextButton(
            onPressed: _busy ? null : _discard,
            child: const Text('בטל טיוטה'),
          ),
        ],
      ),
    );
  }
}
