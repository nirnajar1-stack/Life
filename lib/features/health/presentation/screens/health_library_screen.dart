import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/app_feedback.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../domain/draft_editing.dart';
import '../../domain/health_analytics.dart';
import '../../domain/providers/health_providers.dart';
import '../../domain/quick_add_ranker.dart';
import '../health_format.dart';
import '../widgets/health_meals.dart';
import '../widgets/health_pickers.dart';
import '../widgets/health_ui.dart';
import 'food_item_form_screen.dart';
import 'meal_package_form_screen.dart';

enum _Filter {
  all('הכול'),
  favorites('מועדפים'),
  recent('אחרונים'),
  frequent('נפוצים'),
  unverified('דורשים אימות'),
  duplicates('כפילויות');

  const _Filter(this.label);
  final String label;
}

class HealthLibraryScreen extends ConsumerStatefulWidget {
  const HealthLibraryScreen({super.key});
  @override
  ConsumerState<HealthLibraryScreen> createState() => _HealthLibraryScreenState();
}

class _HealthLibraryScreenState extends ConsumerState<HealthLibraryScreen> {
  var _packages = false;
  var _query = '';
  var _filter = _Filter.all;
  String? _category;

  HealthActions get _actions => ref.read(healthActionsProvider);

  Future<void> _do(Future<void> Function() task, [String? done]) async {
    try {
      await task();
      if (done != null && mounted) hToast(context, done);
    } catch (e) {
      if (mounted) hToast(context, healthError(e));
    }
  }

  Future<void> _archive(String name, Future<void> Function() task) async {
    if (await hConfirm(context, 'להעביר לארכיון?', '"$name" יוסר מהספרייה. ארוחות שכבר תועדו יישמרו.', 'לארכיון')) {
      await _do(task, 'הועבר לארכיון');
    }
  }

  QuickAddItem _quick(FoodItem f) => rankQuickAddItems(foods: [f], packages: const []).first;
  QuickAddItem _quickP(MealPackage p) => rankQuickAddItems(foods: const [], packages: [p]).first;

  @override
  Widget build(BuildContext context) {
    final controls = HGap(gap: 10, children: [
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: false, label: Text('מזונות')),
          ButtonSegment(value: true, label: Text('ארוחות קבועות')),
        ],
        selected: {_packages},
        onSelectionChanged: (s) => setState(() => _packages = s.first),
      ),
      Row(children: [
        Expanded(
          child: TextField(
            key: const Key('health-library-search'),
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(hintText: 'חיפוש', prefixIcon: Icon(Icons.search)),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          key: const Key('health-library-new'),
          onPressed: () => hPush(context, _packages ? const MealPackageFormScreen() : const FoodItemFormScreen()),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('חדש'),
        ),
      ]),
    ]);
    final retry = _actions.retry;
    return _packages
        ? HAsync<List<MealPackage>>(ref.watch(healthPackagesProvider), onRetry: retry, builder: (p) => _packageList(controls, p))
        : HAsync<List<FoodItem>>(ref.watch(healthFoodsProvider), onRetry: retry, builder: (f) => _foodList(controls, f));
  }

  Widget _grid(List<Widget> tiles) => LayoutBuilder(builder: (_, c) {
        if (c.maxWidth < 820) return HGap(gap: 8, children: tiles);
        final w = (c.maxWidth - 12) / 2;
        return Wrap(spacing: 12, runSpacing: 10, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
      });

  Widget _page(List<Widget> children) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
        child: Center(
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: HGap(children: children))),
      );

  Widget _packageList(Widget controls, List<MealPackage> all) {
    final list = all.where((p) => p.name.contains(_query.trim())).toList()
      ..sort((a, b) => a.isFavorite != b.isFavorite ? (a.isFavorite ? -1 : 1) : b.usageCount.compareTo(a.usageCount));
    return _page([
      controls,
      if (list.isEmpty)
        AppEmptyState(
          icon: Icons.lunch_dining_outlined,
          title: all.isEmpty ? 'עוד אין ארוחות קבועות' : 'לא נמצאו ארוחות',
          message: all.isEmpty ? 'שמרו ארוחה שחוזרת על עצמה ותעדו אותה בלחיצה.' : null,
        ),
      _grid([
        for (final p in list)
          HCard(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 4, 8),
            onTap: () => _packageSheet(p),
            child: Row(children: [
              Icon(mealIcon(p.mealType ?? 'other'), color: HealthColors.green),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p.isFavorite ? '★ ' : ''}${p.name}', style: hBold),
                  Text('${healthKcalLabel(p.totalCalories)} · חלבון ${healthG(p.totalProteinG)} · ${p.items.length} רכיבים', style: hMuted),
                ]),
              ),
              IconButton(
                  tooltip: 'הוספת ${p.name} ליומן',
                  color: HealthColors.green,
                  onPressed: () => quickAddWithUndo(context, ref, _quickP(p)),
                  icon: const Icon(Icons.add_circle_outline)),
            ]),
          ),
      ]),
    ]);
  }

  Future<void> _packageSheet(MealPackage p) async {
    final c = await hSheet<String>(
      context,
      p.name,
      (ctx) => HGap(children: [
        Text('${healthKcalLabel(p.totalCalories)} · חלבון ${healthG(p.totalProteinG)}', style: hMuted),
        for (final i in p.items) Text('${i.name ?? 'מזון'} · ${healthAmount(i.quantity * i.servingAmount, i.servingUnit)}'),
        _buttons(ctx, const [
          ('log', Icons.playlist_add, 'תיעוד עם התאמות'),
          ('edit', Icons.edit_outlined, 'עריכה'),
          ('archive', Icons.archive_outlined, 'ארכיון'),
        ]),
      ]),
    );
    if (!mounted) return;
    switch (c) {
      case 'log':
        await reviewFrom(context, ref, () => _actions.createDraft(packageId: p.id));
      case 'edit':
        await hPush(context, MealPackageFormScreen(mealPackage: p));
      case 'archive':
        await _archive(p.name, () => _actions.archivePackage(p.id));
    }
  }

  Widget _buttons(BuildContext ctx, List<(String, IconData, String)> list) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < list.length; i++)
          (i == 0 ? FilledButton.icon : OutlinedButton.icon)(
            onPressed: () => Navigator.pop(ctx, list[i].$1),
            icon: Icon(list[i].$2, size: 18),
            label: Text(list[i].$3),
          ),
      ]);

  Widget _foodList(Widget controls, List<FoodItem> all) {
    final dupes = findDuplicates(all);
    final unverified = all.where((f) => f.estimated).length;
    final cats = {for (final f in all) foodCategory(f)}.toList()..sort();
    var list = searchFoods(all, _query).where((f) => _category == null || foodCategory(f) == _category).toList();
    switch (_filter) {
      case _Filter.favorites:
        list = list.where((f) => f.isFavorite).toList();
      case _Filter.recent:
        list = (list.where((f) => f.lastUsedAt != null).toList()..sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!)))
            .take(20)
            .toList();
      case _Filter.frequent:
        list = (list.where((f) => f.usageCount > 0).toList()..sort((a, b) => b.usageCount.compareTo(a.usageCount)))
            .take(20)
            .toList();
      case _Filter.unverified:
        list = list.where((f) => f.estimated).toList();
      case _Filter.all || _Filter.duplicates:
        break;
    }
    String label(_Filter f) => switch (f) {
          _Filter.unverified when unverified > 0 => '${f.label} ($unverified)',
          _Filter.duplicates when dupes.isNotEmpty => '${f.label} (${dupes.length})',
          _ => f.label,
        };
    return _page([
      controls,
      HChips([for (final f in _Filter.values) HChip(label(f), selected: f == _filter, onTap: () => setState(() => _filter = f))]),
      if (_filter == _Filter.duplicates) ...[
        if (dupes.isEmpty) const AppEmptyState(icon: Icons.done_all, title: 'לא נמצאו כפילויות'),
        for (final d in dupes)
          HCard(
            title: 'ייתכן שזה אותו מזון',
            child: HGap(gap: 8, children: [
              for (final f in [d.$1, d.$2])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(f.name),
                  subtitle: Text('${foodLine(f)} · ${f.usageCount} שימושים'),
                  onTap: () => _foodSheet(f),
                  trailing: TextButton(onPressed: () => _archive(f.name, () => _actions.archiveFood(f.id)), child: const Text('לארכיון')),
                ),
            ]),
          ),
      ] else ...[
        if (cats.length > 1)
          DropdownButtonFormField<String?>(
            initialValue: cats.contains(_category) ? _category : null,
            decoration: const InputDecoration(labelText: 'קטגוריה'),
            items: [
              const DropdownMenuItem(value: null, child: Text('כל הקטגוריות')),
              for (final c in cats) DropdownMenuItem(value: c, child: Text(c)),
            ],
            onChanged: (c) => setState(() => _category = c),
          ),
        if (list.isEmpty)
          AppEmptyState(
            icon: Icons.no_food_outlined,
            title: all.isEmpty ? 'הספרייה ריקה' : 'לא נמצאו מזונות',
            message: all.isEmpty ? 'הוסיפו מזון ראשון או תעדו ארוחה.' : null,
          ),
        _grid([for (final f in list) _foodTile(f)]),
      ],
    ]);
  }

  Widget _image(FoodItem f, double size) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(f.imageUrl!,
            width: size,
            height: size,
            fit: BoxFit.cover,
            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
            errorBuilder: (_, __, ___) => const SizedBox()),
      );

  Widget _foodTile(FoodItem f) => HCard(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 2, 8),
        onTap: () => _foodSheet(f),
        child: Row(children: [
          if (f.imageUrl != null) ...[_image(f, 44), const SizedBox(width: 10)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.brand == null ? f.name : '${f.name} · ${f.brand}', style: hBold, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(foodLine(f), style: hMuted),
              const SizedBox(height: 4),
              HChips([
                f.estimated ? const HTag.estimated() : const HTag.verified(),
                HTag(foodCategory(f)),
                if (_filter == _Filter.frequent) HTag('${f.usageCount} שימושים'),
              ]),
            ]),
          ),
          IconButton(
            tooltip: f.isFavorite ? 'הסרה ממועדפים' : 'הוספה למועדפים',
            onPressed: () => _do(() => _actions.setFoodFavorite(f)),
            icon: Icon(f.isFavorite ? Icons.star : Icons.star_border, color: f.isFavorite ? HealthColors.amberInk : HealthColors.muted),
          ),
          IconButton(
            tooltip: 'הוספת ${f.name} ליומן',
            color: HealthColors.green,
            onPressed: () => quickAddWithUndo(context, ref, _quick(f)),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ]),
      );

  Future<void> _foodSheet(FoodItem f) async {
    final c = await hSheet<String>(
      context,
      f.name,
      (ctx) => HGap(children: [
        if (f.imageUrl != null) Center(child: _image(f, 120)),
        HChips([
          f.estimated ? const HTag.estimated() : const HTag.verified(),
          HTag('מקור: ${healthSourceLabel(f.source)}'),
          HTag(foodCategory(f)),
        ]),
        Text('ערכים ל-${healthAmount(f.servingAmount, f.servingUnit)}', style: hBold),
        HCard(child: NutrientStrip(f.nutrients)),
        if (f.defaultAmount != null) ...[
          Text('במנה הרגילה שלי: ${healthAmount(f.usualAmount, f.servingUnit)}', style: hBold),
          HCard(child: NutrientStrip(f.nutrients * (f.usualAmount / f.servingAmount))),
        ],
        for (final x in f.conversions)
          Text('1 ${healthServingUnitLabel(x.fromUnit)} = ${healthAmount(x.factor, x.toUnit)}', style: hMuted),
        if (f.assumptions.isNotEmpty) Text('הנחות: ${f.assumptions.join(' · ')}', style: hMuted),
        if (f.barcode != null) Text('ברקוד ${f.barcode}', style: hMuted),
        _buttons(ctx, [
          ('log', Icons.playlist_add, 'תיעוד עם כמות'),
          if (f.estimated) ('verify', Icons.verified_outlined, 'אימות ערכים'),
          ('edit', Icons.edit_outlined, 'עריכה'),
          ('archive', Icons.archive_outlined, 'ארכיון'),
        ]),
      ]),
    );
    if (!mounted) return;
    switch (c) {
      case 'log':
        await reviewFrom(context, ref, () => _actions.createDraft(name: f.name, items: [draftItemFromFood(f)]));
      case 'verify':
        await _do(() => _actions.verifyFood(f.id), 'הערכים סומנו כמאומתים');
      case 'edit':
        await hPush(context, FoodItemFormScreen(food: f));
      case 'archive':
        await _archive(f.name, () => _actions.archiveFood(f.id));
    }
  }
}
