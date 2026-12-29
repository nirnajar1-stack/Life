import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/widgets/app_feedback.dart';
import '../../data/device/health_device.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/health_extras.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/models/meal_log_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../domain/draft_editing.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../../domain/quick_add_ranker.dart';
import '../health_format.dart';
import '../widgets/health_meals.dart';
import '../widgets/health_pickers.dart';
import '../widgets/health_ui.dart';
import 'food_item_form_screen.dart';
import 'meal_draft_review_screen.dart';
import 'meal_package_form_screen.dart';

class HealthLog extends ConsumerStatefulWidget {
  const HealthLog({super.key, required this.day, this.mealType, required this.onSaved});
  final String day;
  final String? mealType;
  final ValueChanged<String> onSaved;
  @override
  ConsumerState<HealthLog> createState() => _HealthLogState();
}

class _HealthLogState extends ConsumerState<HealthLog> {
  final _text = TextEditingController();
  late var _day = widget.day;
  late String? _type = widget.mealType;
  String? _busy;
  String? _error;
  var _listening = false;
  late var _whenOpen = widget.day != healthTodayIso() || widget.mealType != null;

  HealthActions get _actions => ref.read(healthActionsProvider);
  DateTime? get _at => _day == healthTodayIso() ? null : healthLogTime(_day, _type);

  @override
  void dispose() {
    if (_listening) HealthDevice.stopListening();
    _text.dispose();
    super.dispose();
  }

  Future<void> _run(String label, Future<void> Function() task) async {
    if (_busy != null) return;
    setState(() {
      _busy = label;
      _error = null;
    });
    try {
      await task();
    } catch (e) {
      if (mounted) setState(() => _error = healthError(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _review(MealDraft draft, {String? notice, bool fresh = true}) async {
    if (!mounted) return;
    setState(() => _busy = null);
    final day = _day;
    final saved = await openReview(context, ref, draft, notice: notice, fresh: fresh);
    if (saved && mounted) widget.onSaved(day);
  }

  void _create({String? name, List<MealDraftItem> items = const [], String? packageId}) =>
      _run('מכין את הארוחה…', () async => _review(await _actions.createDraft(
          name: name, items: items, packageId: packageId, eatenAt: _at, mealType: _type)));

  void _fromFoods(List<FoodItem> foods) => _create(
      name: foods.length == 1 ? foods.first.name : null,
      items: [for (final f in foods) draftItemFromFood(f)]);

  Future<void> _submit() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    await _run('מנתח את התיאור…', () async {
      final r = await _actions.intakeFreeText(text, eatenAt: _at, mealType: _type);
      if (!mounted) return;
      _text.clear();
      await _review(r.draft, notice: geminiNotice(r.geminiError), fresh: false);
    });
  }

  Future<void> _listen() async {
    if (_listening) return HealthDevice.stopListening();
    setState(() {
      _listening = true;
      _error = null;
    });
    final heard = await HealthDevice.listen();
    if (!mounted) return;
    setState(() {
      _listening = false;
      if (!heard.startsWith('!')) {
        _text.text = '${_text.text} $heard'.trim();
      } else if (heard.contains('not-allowed')) {
        _error = 'אין הרשאה למיקרופון. אפשר לאשר אותה בהגדרות הדפדפן.';
      } else if (heard != '!aborted') {
        _error = 'לא הצלחנו לשמוע. נסו שוב או הקלידו.';
      }
    });
  }

  Future<(Uint8List, String)?> _photo() async {
    final file = await ImagePicker()
        .pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final mime = bytes.length > 4 && bytes[0] == 0x89
        ? 'image/png'
        : bytes.length > 12 && bytes[8] == 0x57 && bytes[9] == 0x45
            ? 'image/webp'
            : file.mimeType ?? 'image/jpeg';
    return (bytes, mime);
  }

  Future<void> _mealPhoto() async {
    final p = await _photo();
    if (p == null || !mounted) return;
    await _run('מזהה את המזון בתמונה…',
        () async => _review(await _actions.repo.draftFromPhoto(p.$1, p.$2, eatenAt: _at, mealType: _type)));
  }

  Future<void> _label() async {
    final p = await _photo();
    if (p == null || !mounted) return;
    await _run('קורא את התווית…', () async => _product(await _actions.repo.scanLabel(p.$1, p.$2)));
  }

  Future<void> _product(ScannedProduct? p, {String? barcode}) async {
    if (!mounted) return;
    setState(() => _busy = null);
    FoodItem? food;
    if (p?.foodItemId != null) {
      final foods = await ref.read(healthFoodsProvider.future);
      food = foods.where((f) => f.id == p!.foodItemId).firstOrNull;
    } else {
      food = await hPush<FoodItem>(context, FoodItemFormScreen(scanned: p, barcode: barcode));
    }
    if (food != null && mounted) _fromFoods([food]);
  }

  Future<void> _barcode() async {
    final c = TextEditingController();
    final code = await hSheet<String>(
      context,
      'ברקוד',
      (ctx) => HGap(children: [
        if (HealthDevice.canScan)
          OutlinedButton.icon(
            onPressed: () async {
              final r = await HealthDevice.scan();
              if (!ctx.mounted || r.isEmpty) return;
              if (r.startsWith('!')) {
                hToast(ctx, 'אין גישה למצלמה. אפשר להקליד את הברקוד.');
              } else {
                Navigator.pop(ctx, r);
              }
            },
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('סריקה במצלמה'),
          ),
        HField(c, 'מספר ברקוד', key: const Key('health-barcode')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('חיפוש מוצר')),
      ]),
    );
    if (code == null || code.isEmpty || !mounted) return;
    await _run('מחפש את המוצר…', () async {
      try {
        await _product(await _actions.repo.lookupBarcode(code));
      } catch (e) {
        if (!e.toString().contains('product_not_found') || !mounted) rethrow;
        hToast(context, 'המוצר לא נמצא במאגר. אפשר להזין את הערכים ידנית.');
        await _product(null, barcode: code);
      }
    });
  }

  Future<void> _library() async {
    final foods = await pickFoods(context);
    if (foods != null && foods.isNotEmpty && mounted) _fromFoods(foods);
  }

  Future<void> _package() async {
    final packages = ref.read(healthPackagesProvider).valueOrNull ?? const <MealPackage>[];
    final picked = await hSheet<Object>(
      context,
      'ארוחות קבועות',
      (ctx) => packages.isEmpty
          ? AppEmptyState(
              compact: true,
              icon: Icons.lunch_dining_outlined,
              title: 'עוד אין ארוחות קבועות',
              actionLabel: 'יצירת ארוחה קבועה',
              onAction: () => Navigator.pop(ctx, 'new'))
          : Column(children: [
              for (final p in packages)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(mealIcon(p.mealType ?? 'other')),
                  title: Text(p.name),
                  subtitle: Text('${healthKcalLabel(p.totalCalories)} · חלבון ${healthG(p.totalProteinG)}'),
                  onTap: () => Navigator.pop(ctx, p),
                ),
            ]),
    );
    if (!mounted) return;
    if (picked is MealPackage) _create(packageId: picked.id);
    if (picked == 'new') hPush(context, const MealPackageFormScreen());
  }

  Future<void> _duplicate([MealLog? picked]) async {
    final meal = picked ?? await pickRecentMeal(context);
    if (meal == null || !mounted) return;
    await _run('מכין את הארוחה…', () async {
      var d = await _actions.repo.draftFromMeal(meal.id, edit: false, eatenAt: _at ?? DateTime.now());
      if (_type != null && d.mealType != _type) {
        d = await _actions.updateDraft(draftId: d.id, name: d.name, mealType: _type, items: d.items);
      }
      await _review(d);
    });
  }

  Future<void> _manual() async {
    final item = await editDraftItem(context);
    if (item != null && mounted) _create(name: item.name, items: [item]);
  }

  @override
  Widget build(BuildContext context) {
    final ai = ref.watch(healthAiAvailableProvider).valueOrNull ?? false;
    ref.watch(healthPackagesProvider);
    final hasDrafts = ref.watch(healthOpenDraftsProvider).valueOrNull?.isNotEmpty ?? false;
    final quick = ref.watch(healthQuickAddItemsProvider).valueOrNull ?? const <QuickAddItem>[];
    final yesterday = healthShift(_day, -1);
    final before = ref.watch(healthMealsProvider((from: yesterday, to: yesterday))).valueOrNull ?? const <MealLog>[];
    final idle = _busy == null;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final methods = [
      ('library', Icons.menu_book_outlined, 'מהספרייה', _library),
      ('package', Icons.lunch_dining_outlined, 'ארוחה קבועה', _package),
      ('duplicate', Icons.copy_outlined, 'שכפול', () => _duplicate()),
      ('manual', Icons.edit_note, 'הזנה ידנית', _manual),
      if (ai) ('photo', Icons.photo_camera_outlined, 'צילום', _mealPhoto),
      ('barcode', Icons.qr_code_scanner, 'ברקוד', _barcode),
      if (ai) ('label', Icons.receipt_long_outlined, 'תווית', _label),
    ];

    final dayLabel = _day == healthTodayIso() ? 'היום' : healthShortDate(_day);
    final when = HCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: HGap(gap: 8, children: [
        InkWell(
          onTap: () => setState(() => _whenOpen = !_whenOpen),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(children: [
              const Icon(Icons.event_outlined, size: 20, color: HealthColors.green),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('$dayLabel · ${_type == null ? 'סוג ארוחה אוטומטי' : healthMealTypeLabel(_type!)}', style: hBold)),
              Text(_whenOpen ? 'סגירה' : 'שינוי', style: const TextStyle(color: HealthColors.green, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
        if (_whenOpen) ...[
          HChipRow([
            HChip('היום', selected: _day == healthTodayIso(), onTap: () => setState(() => _day = healthTodayIso())),
            HChip('אתמול',
                selected: _day == healthShift(healthTodayIso(), -1),
                onTap: () => setState(() => _day = healthShift(healthTodayIso(), -1))),
            HChip(healthDaysBetween(_day, healthTodayIso()) > 1 ? healthShortDate(_day) : 'תאריך אחר',
                selected: healthDaysBetween(_day, healthTodayIso()) > 1, onTap: () async {
              final d = await hPickDay(context, _day);
              if (d != null && mounted) setState(() => _day = d);
            }),
          ]),
          HChipRow([
            HChip('אוטומטי', selected: _type == null, onTap: () => setState(() => _type = null)),
            for (final t in mealOrder)
              HChip(healthMealTypeLabel(t), selected: _type == t, onTap: () => setState(() => _type = t)),
          ]),
        ],
      ]),
    );

    final composer = HGap(gap: 8, children: [
      if (_busy != null)
        Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(child: Text(_busy!, style: hMuted)),
        ]),
      if (_error != null) HNotice(_error!, icon: Icons.error_outline, warn: true),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: TextField(
            key: const Key('health-free-text'),
            controller: _text,
            minLines: wide ? 2 : 1,
            maxLines: 4,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
                contentPadding: const EdgeInsets.all(14),
                hintText: _listening ? 'מקשיב… ספרו מה אכלתם' : (wide ? 'מה אכלתם? למשל: 150 גרם עוף ואורז' : 'מה אכלתם?')),
          ),
        ),
        if (HealthDevice.canListen) ...[
          const SizedBox(width: 6),
          IconButton.outlined(
            key: const Key('health-voice'),
            tooltip: _listening ? 'עצירת הקלטה' : 'הקלטה קולית',
            style: IconButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: HealthColors.green),
            onPressed: idle ? _listen : null,
            icon: Icon(_listening ? Icons.stop_circle_outlined : Icons.mic_none),
          ),
        ],
        if (!wide) ...[
          const SizedBox(width: 6),
          IconButton.filled(
            key: const Key('health-free-text-submit'),
            tooltip: 'המשך לבדיקה',
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: idle && !_listening ? _submit : null,
            icon: const Icon(Icons.arrow_upward),
          ),
        ],
      ]),
      if (wide)
        FilledButton(
          key: const Key('health-free-text-submit'),
          onPressed: idle && !_listening ? _submit : null,
          child: const Text('המשך לבדיקה'),
        ),
    ]);

    final grid = LayoutBuilder(builder: (context, c) {
      final per = c.maxWidth > 560 || methods.length > 6 ? 4 : 3;
      final last = methods.length % per;
      double width(int i) {
        final n = last > 0 && i >= methods.length - last ? last : per;
        return (c.maxWidth - 8 * (n - 1)) / n - 0.01;
      }
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (i, m) in methods.indexed)
          SizedBox(
            width: width(i),
            height: 80,
            child: HCard(
              key: Key('health-method-${m.$1}'),
              padding: const EdgeInsets.all(6),
              onTap: idle ? m.$4 : null,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(m.$2, color: HealthColors.green, size: 24),
                const SizedBox(height: 6),
                FittedBox(fit: BoxFit.scaleDown, child: Text(m.$3, style: hBold.copyWith(fontSize: 14))),
              ]),
            ),
          ),
      ]);
    });

    Widget row(IconData icon, String title, String sub, VoidCallback open, VoidCallback add) => InkWell(
          onTap: idle ? open : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              HIcon(icon),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: hBold, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(sub, style: hMuted),
                ]),
              ),
              IconButton(
                tooltip: 'הוספת $title',
                color: HealthColors.green,
                onPressed: idle ? add : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ]),
          ),
        );

    final foods = {for (final f in ref.watch(healthFoodsProvider).valueOrNull ?? const <FoodItem>[]) f.id: f};
    final shortcuts = <Widget>[
      if (before.isNotEmpty)
        HCard(
          title: _day == healthTodayIso() ? 'כמו אתמול' : 'כמו ביום הקודם',
          child: Column(children: [
            for (final m in before.where((m) => _type == null || m.mealType == _type).take(4))
              row(mealIcon(m.mealType), m.name, '${healthMealTypeLabel(m.mealType)} · ${healthKcalLabel(m.totalCalories)}',
                  () => _duplicate(m), () => repeatWithUndo(context, ref, m, at: _at)),
          ]),
        ),
      if (quick.isNotEmpty)
        HCard(
          title: 'נפוצים',
          trailing: const Text('+ מוסיף מיד', style: hMuted),
          child: Column(children: [
            for (final q in quick.take(6))
              row(
                q.kind == QuickAddKind.package ? Icons.lunch_dining_outlined : Icons.eco_outlined,
                q.name,
                '${foods[q.id] == null ? '' : '${healthAmount(foods[q.id]!.usualAmount, foods[q.id]!.servingUnit)} · '}${healthKcalLabel(q.calories)}',
                () => foods[q.id] == null ? _create(packageId: q.id) : _fromFoods([foods[q.id]!]),
                () => quickAddWithUndo(context, ref, q, at: _at, mealType: _type),
              ),
          ]),
        ),
    ];
    if (shortcuts.isNotEmpty && before.isNotEmpty && _type != null && !before.any((m) => m.mealType == _type)) {
      shortcuts.removeAt(0);
    }

    if (wide) {
      return HColumns(
        main: [HCard(title: 'מה אכלתם?', child: composer), grid, when],
        side: [if (hasDrafts) const DraftsCard(), ...shortcuts],
      );
    }
    return Column(children: [
      Expanded(child: HColumns(main: [when, grid, ...shortcuts, if (hasDrafts) const DraftsCard()], side: const [])),
      HBottomBar(inset: false, child: composer),
    ]);
  }
}
