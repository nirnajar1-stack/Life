import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/models/nutrients.dart';
import '../../data/repositories/health_repository.dart';
import '../../domain/draft_editing.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../widgets/health_pickers.dart';
import '../widgets/health_ui.dart';

String? geminiNotice(String? error) => switch (error) {
      null => null,
      'gemini_disabled' || 'gemini_unconfigured' => 'השלמת מזונות חדשים כבויה. אפשר להשלים ידנית.',
      'gemini_rate_limited' => 'הגעת למגבלת הניתוח. אפשר להשלים ידנית.',
      _ => 'לא הצלחנו להעריך את המזון החסר. אפשר להשלים ידנית.',
    };

/// Opens the review screen and offers undo after a new meal is saved.
/// Returns true when the meal was saved.
Future<bool> openReview(BuildContext context, WidgetRef ref, MealDraft draft, {String? notice}) async {
  final messenger = ScaffoldMessenger.of(context);
  final actions = ref.read(healthActionsProvider);
  final result = await hPush<MealCommitResult>(
      context, MealDraftReviewScreen(draft: draft, geminiNotice: notice));
  actions.reloadHealth().catchError((_) {});
  if (result == null) return false;
  if (draft.isEdit) {
    hToastOn(messenger, 'הארוחה עודכנה');
  } else {
    showSavedToast(messenger, actions, result.mealLogId, 'הארוחה נשמרה');
  }
  return true;
}

void showSavedToast(ScaffoldMessengerState messenger, HealthActions actions, String mealId, String text) {
  hToastOn(messenger, text, action: 'ביטול', onAction: () async {
    try {
      await actions.deleteMeal(mealId);
      hToastOn(messenger, 'השמירה בוטלה');
    } catch (e) {
      hToastOn(messenger, healthError(e));
    }
  });
}

class MealDraftReviewScreen extends ConsumerStatefulWidget {
  const MealDraftReviewScreen({super.key, required this.draft, this.geminiNotice});

  final MealDraft draft;
  final String? geminiNotice;

  @override
  ConsumerState<MealDraftReviewScreen> createState() => _MealDraftReviewScreenState();
}

class _MealDraftReviewScreenState extends ConsumerState<MealDraftReviewScreen> {
  late MealDraft _draft = widget.draft;
  late final _name = TextEditingController(text: widget.draft.name);
  late String _type = widget.draft.mealType ?? healthMealTypeAt(widget.draft.eatenAt);
  late DateTime _at = widget.draft.eatenAt;
  late List<MealDraftItem> _items = [...widget.draft.items];
  var _typeChosen = false;
  var _dirty = false;
  var _busy = false;
  var _asPackage = false;
  var _gapsHidden = false;
  String? _error;

  HealthActions get _actions => ref.read(healthActionsProvider);
  bool get _ready => _items.isNotEmpty && _items.every((i) => i.ready);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _apply(MealDraft d) {
    _draft = d;
    _type = d.mealType ?? _type;
    _at = d.eatenAt;
    _items = [...d.items];
    _typeChosen = false;
    _dirty = false;
  }

  void _change(VoidCallback f) => setState(() {
        f();
        _dirty = true;
        _error = null;
      });

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } catch (e) {
      if (mounted) setState(() => _error = healthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_dirty) return;
    final updated = await _actions.updateDraft(
      draftId: _draft.id,
      name: _name.text.trim(),
      mealType: _typeChosen ? _type : null,
      items: _items,
      eatenAt: _at,
    );
    if (mounted) setState(() => _apply(updated));
  }

  Future<void> _saveDraft() => _run(() async {
        await _save();
        if (!mounted) return;
        hToast(context, 'הטיוטה נשמרה');
        Navigator.pop(context);
      });

  Future<void> _discard() async {
    if (!await hConfirm(context, 'למחוק את הטיוטה?', 'הטיוטה תימחק ולא תישמר ביומן.', 'מחיקה')) return;
    await _run(() async {
      await _actions.discardDraft(_draft.id);
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> _commit() => _run(() async {
        await _save();
        if (!_draft.canCommit) {
          setState(() => _error = healthBlockReasonLabel(_draft.blockReason ?? ''));
          return;
        }
        var links = const <Map<String, String>>[];
        MealCommitResult result;
        while (true) {
          try {
            result = await _actions.commitDraft(_draft.id,
                saveItemIds: [for (final i in _items) if (i.saveToLibrary && i.id.isNotEmpty) i.id],
                acceptLinks: links);
            break;
          } on HealthFunctionException catch (e) {
            if (!mounted) return;
            if (e.code == 'food_match_conflict' && e.conflicts.isNotEmpty && links.isEmpty) {
              final text = e.conflicts
                  .map((c) => '${c.name}: ${healthKcalLabel(c.calories)} ל-${healthAmount(c.servingAmount, c.servingUnit)}')
                  .join('\n');
              final ok = await hConfirm(context, 'נמצא מזון קיים עם ערכים אחרים',
                  '$text\n\nהערכים שבארוחה יישמרו, והמזון בספרייה לא ישתנה.', 'קישור למזון הקיים');
              if (!ok) return;
              links = [for (final c in e.conflicts) {'draft_item_id': c.draftItemId, 'food_item_id': c.foodItemId}];
              continue;
            }
            if (e.draft != null) {
              setState(() {
                _apply(e.draft!);
                _error = e.code == 'draft_changed'
                    ? 'הערכים בספרייה השתנו. בדקו ואשרו שוב.'
                    : healthBlockReasonLabel(e.draft!.blockReason ?? '');
              });
              return;
            }
            rethrow;
          }
        }
        await _afterCommit(result);
        if (mounted) Navigator.pop(context, result);
      });

  Future<void> _afterCommit(MealCommitResult result) async {
    final suggestion = result.packageSuggestion;
    var save = _asPackage;
    if (!save && suggestion != null && suggestion.occurrenceCount > 1 && mounted) {
      save = await hConfirm(context, 'לשמור כארוחה קבועה?',
          'הארוחה הזו חזרה ${suggestion.occurrenceCount} פעמים.', 'שמירה');
    }
    try {
      if (save) {
        final saved = await _actions.savePackage(
          name: _draft.name,
          mealType: _type,
          isFavorite: false,
          createFoods: true,
          items: [
            for (final i in _items)
              i.toPackageItem(),
          ],
        );
        if (suggestion != null) {
          await _actions.linkSavedPackage(patternKey: suggestion.patternKey, packageId: saved.id);
        }
      } else if (suggestion != null && suggestion.occurrenceCount > 1) {
        await _actions.dismissPackageSuggestion(suggestion.patternKey);
      }
    } catch (_) {
      if (mounted) hToast(context, 'הארוחה נשמרה, אבל שמירת החבילה נכשלה');
    }
  }

  void _setTime(DateTime at) => _change(() {
        _at = at;
        if (!_typeChosen && _draft.mealTypeSource == 'time_suggestion') _type = healthMealTypeAt(at);
      });

  Future<void> _pickDate() async {
    final day = await hPickDay(context, healthTodayIso(_at));
    if (day == null) return;
    final w = jerusalemDateTime(_at);
    _setTime(healthInstant(day, w.hour, w.minute));
  }

  Future<void> _pickTime() async {
    final w = jerusalemDateTime(_at);
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: w.hour, minute: w.minute));
    if (t != null) _setTime(healthInstant(healthTodayIso(_at), t.hour, t.minute));
  }

  Future<void> _edit(int i, FoodItem? food) async {
    final next = await editDraftItem(context, item: _items[i], food: food);
    if (next != null) _change(() => _items[i] = next);
  }

  Future<void> _replace(int i) async {
    final food = await pickFood(context, title: 'החלפת ${_items[i].name}');
    if (food != null) _change(() => _items[i] = _replacement(_items[i], food));
  }

  MealDraftItem _replacement(MealDraftItem old, FoodItem food) {
    final keep = old.servingUnit == food.servingUnit && (old.nutrientsComplete || old.amount != 1);
    return draftItemFromFood(food, amount: keep ? old.amount : null);
  }

  Future<void> _add() async {
    final choice = await hSheet<String>(
        context,
        'הוספת רכיב',
        (ctx) => Column(children: [
              ListTile(leading: const Icon(Icons.menu_book_outlined), title: const Text('מהספרייה'), onTap: () => Navigator.pop(ctx, 'lib')),
              ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('הזנה ידנית'), onTap: () => Navigator.pop(ctx, 'manual')),
            ]));
    if (choice == null || !mounted) return;
    if (choice == 'lib') {
      final foods = await pickFoods(context);
      if (foods != null) _change(() => _items.addAll(foods.map(draftItemFromFood)));
    } else {
      final item = await editDraftItem(context);
      if (item != null) _change(() => _items.add(item));
    }
  }

  Future<void> _leave() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('לשמור את השינויים בטיוטה?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'drop'), child: const Text('יציאה בלי לשמור')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('שמירה')),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'save') return _saveDraft();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final foods = {for (final f in ref.watch(healthFoodsProvider).valueOrNull ?? const <FoodItem>[]) f.id: f};
    final gaps = _gapsHidden || _draft.matchedPackageId != null ? const <String>[] : descriptionGaps(_draft.rawText, _items);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final header = HCard(
      child: HGap(gap: 10, children: [
        HField(_name, 'שם הארוחה', number: false, onChanged: (_) {
          if (!_dirty) _change(() {});
        }),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(healthTodayIso(_at) == healthTodayIso() ? 'היום' : healthShortDate(healthTodayIso(_at)))),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
                onPressed: _pickTime, icon: const Icon(Icons.schedule, size: 18), label: Text(healthTime(_at))),
          ),
        ]),
        HChips([
          for (final t in mealOrder)
            HChip(healthMealTypeLabel(t), selected: _type == t, onTap: () => _change(() {
                  _type = t;
                  _typeChosen = true;
                })),
        ]),
        if (!_typeChosen && _draft.mealTypeSource != 'user')
          Text('סוג הארוחה זוהה לפי ${_draft.mealTypeSource == 'package' ? 'החבילה' : 'השעה'}', style: hMuted),
      ]),
    );

    final items = <Widget>[
      if (widget.geminiNotice != null) HNotice(widget.geminiNotice!, warn: true),
      if (gaps.isNotEmpty)
        HNotice('לא ברור אם נכלל: ${gaps.join(', ')}',
            warn: true,
            icon: Icons.manage_search,
            action: IconButton(tooltip: 'הסתרה', onPressed: () => setState(() => _gapsHidden = true), icon: const Icon(Icons.close, size: 18))),
      for (var i = 0; i < _items.length; i++)
        _ItemCard(
          key: ValueKey('item-$i-${_items[i].name}'),
          item: _items[i],
          onAmount: (a) => _change(() => _items[i] = _items[i].withAmount(a, food: foods[_items[i].foodItemId])),
          onEdit: () => _edit(i, foods[_items[i].foodItemId]),
          onReplace: () => _replace(i),
          onRemove: () {
            final removed = _items[i];
            _change(() => _items.removeAt(i));
            hToast(context, '${removed.name} הוסר', action: 'החזרה', onAction: () {
              if (mounted) _change(() => _items.insert(i.clamp(0, _items.length), removed));
            });
          },
          onCandidate: (c) {
            final food = foods[c.id];
            if (food != null) _change(() => _items[i] = _replacement(_items[i], food));
          },
        ),
      if (_items.isEmpty) const HNotice('אין רכיבים בארוחה. הוסיפו לפחות רכיב אחד.'),
      OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('הוספת רכיב')),
    ];

    final extras = <Widget>[
      if (_draft.matchedPackageId == null)
        HCard(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: SwitchListTile(
            title: const Text('שמירה כארוחה קבועה'),
            subtitle: _items.any((i) => i.foodItemId == null)
                ? const Text('רכיבים חדשים יתווספו לספרייה')
                : const Text('לשימוש חוזר בלחיצה אחת'),
            value: _asPackage,
            onChanged: (v) => setState(() => _asPackage = v),
          ),
        ),
      TextButton.icon(
        onPressed: _busy ? null : _discard,
        style: TextButton.styleFrom(foregroundColor: HealthColors.over),
        icon: const Icon(Icons.delete_outline),
        label: Text(_draft.isEdit ? 'ביטול העריכה' : 'מחיקת הטיוטה'),
      ),
    ];

    final actions = _actionsBar(wide);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_draft.isEdit ? 'עריכת ארוחה' : 'אישור ארוחה')),
        bottomNavigationBar: wide
            ? null
            : Material(
                color: Colors.white,
                elevation: 8,
                child: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 10), child: actions)),
              ),
        body: AbsorbPointer(
          absorbing: _busy,
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: HGap(children: items)),
                    ),
                  ),
                  SizedBox(
                    width: 400,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: HGap(children: [header, HCard(title: 'סיכום הארוחה', child: actions), ...extras]),
                    ),
                  ),
                ])
              : HColumns(main: [header, ...items, ...extras], side: const []),
        ),
      ),
    );
  }

  Widget _actionsBar(bool wide) {
    final blocked = _ready ? null : (_items.isEmpty ? 'אין רכיבים בארוחה' : 'יש להשלים או להסיר רכיבים חסרים');
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final m in Metric.values)
          Expanded(
            child: Column(children: [
              Text(draftTotal(_items, m) == null ? '—' : healthNumber(m, draftTotal(_items, m)!),
                  key: Key('health-total-${m.name}'),
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: wide ? 18 : 16, color: HealthColors.of(m))),
              Text(m.label, style: const TextStyle(fontSize: 12, color: HealthColors.muted)),
            ]),
          ),
      ]),
      if ((_error ?? blocked) != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_error ?? blocked!, textAlign: TextAlign.center, style: const TextStyle(color: HealthColors.over)),
        ),
      const SizedBox(height: 10),
      Row(children: [
        OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(44, 48)),
            onPressed: _busy ? null : _saveDraft,
            child: const Text('שמירת טיוטה')),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            identifier: 'health-draft-commit',
            button: true,
            child: FilledButton(
              key: const Key('health-draft-commit'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _busy || !_ready ? null : _commit,
              child: Text(_busy ? 'שומר…' : (_draft.isEdit ? 'שמירת שינויים' : 'אישור ארוחה')),
            ),
          ),
        ),
      ]),
    ]);
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    super.key,
    required this.item,
    required this.onAmount,
    required this.onEdit,
    required this.onReplace,
    required this.onRemove,
    required this.onCandidate,
  });
  final MealDraftItem item;
  final ValueChanged<double> onAmount;
  final VoidCallback onEdit, onReplace, onRemove;
  final ValueChanged<MealDraftCandidate> onCandidate;

  double get _step {
    if (item.servingUnit == 'gram' || item.servingUnit == 'ml') {
      return item.amount >= 200 ? 25 : (item.amount >= 50 ? 10 : 5);
    }
    return 0.5;
  }

  @override
  Widget build(BuildContext context) {
    final complete = item.nutrientsComplete;
    return HCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(item.name, style: hBold)),
          Text(complete ? healthKcalLabel(item.calories!) : 'חסרים ערכים',
              style: TextStyle(fontWeight: FontWeight.w700, color: complete ? AppColors.ink : HealthColors.over)),
        ]),
        const SizedBox(height: 4),
        HChips([
          if (complete) item.estimated ? const HTag.estimated() : const HTag.verified(),
          if (complete) HTag(healthSourceLabel(item.nutritionSource)),
          if (item.needsReview && complete) const HTag('דורש בדיקה', fg: HealthColors.over, bg: AppColors.badgeDangerBg),
          if (!complete && item.reason != null)
            HTag(healthBlockReasonLabel(item.reason!), fg: HealthColors.over, bg: AppColors.badgeDangerBg),
        ]),
        if (complete) ...[
          const SizedBox(height: 6),
          Text(healthMacros(Nutrients.of((m) => item.value(m)!)), style: hMuted),
        ],
        if (item.candidates.isNotEmpty && !complete)
          HChips([for (final c in item.candidates) ActionChip(label: Text(c.name), onPressed: () => onCandidate(c))]),
        Row(children: [
          if (complete) ...[
            IconButton(
                tooltip: 'הפחתת ${item.name}',
                visualDensity: VisualDensity.compact,
                onPressed: item.amount - _step > 0.001 ? () => onAmount(item.amount - _step) : null,
                icon: const Icon(Icons.remove_circle_outline)),
            Flexible(
              child: InkWell(
                onTap: onEdit,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                  child: Text(healthAmount(item.amount, item.servingUnit),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ),
            IconButton(
                tooltip: 'הוספת ${item.name}',
                visualDensity: VisualDensity.compact,
                onPressed: () => onAmount(item.amount + _step),
                icon: const Icon(Icons.add_circle_outline)),
          ] else
            TextButton(onPressed: onEdit, child: const Text('השלמת ערכים')),
          const Spacer(),
          IconButton(tooltip: 'עריכה', visualDensity: VisualDensity.compact, onPressed: onEdit, icon: const Icon(Icons.edit_outlined, size: 20)),
          IconButton(tooltip: 'החלפה', visualDensity: VisualDensity.compact, onPressed: onReplace, icon: const Icon(Icons.swap_horiz, size: 22)),
          IconButton(tooltip: 'הסרה', visualDensity: VisualDensity.compact, onPressed: onRemove, icon: const Icon(Icons.delete_outline, size: 20)),
        ]),
      ]),
    );
  }
}
