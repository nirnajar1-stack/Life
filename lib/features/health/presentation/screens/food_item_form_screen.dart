import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/food_item_model.dart';
import '../../data/models/health_extras.dart';
import '../../data/models/nutrients.dart';
import '../../domain/health_analytics.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../widgets/health_ui.dart';

/// Creates or edits a library food. Pops with the saved [FoodItem].
class FoodItemFormScreen extends ConsumerStatefulWidget {
  const FoodItemFormScreen({super.key, this.food, this.scanned, this.barcode});

  final FoodItem? food;
  final ScannedProduct? scanned;
  final String? barcode;

  @override
  ConsumerState<FoodItemFormScreen> createState() => _FoodItemFormScreenState();
}

class _FoodItemFormScreenState extends ConsumerState<FoodItemFormScreen> {
  late final f = widget.food;
  late final s = widget.scanned;
  late final _name = TextEditingController(text: f?.name ?? s?.name ?? '');
  late final _brand = TextEditingController(text: f?.brand ?? s?.brand ?? '');
  late final _serving = TextEditingController(text: fieldText(f?.servingAmount ?? s?.servingAmount ?? 100));
  late final _usual = TextEditingController(text: fieldText(f?.defaultAmount ?? s?.defaultAmount));
  late final _barcode = TextEditingController(text: f?.barcode ?? s?.barcode ?? widget.barcode ?? '');
  late final _image = TextEditingController(text: f?.imageUrl ?? s?.imageUrl ?? '');
  late final _values = {
    for (final m in Metric.values)
      m: TextEditingController(text: fieldText(f != null ? f!.nutrients[m] : s?.values[m])),
  };
  late var _unit = f?.servingUnit ?? s?.servingUnit ?? 'gram';
  late String? _category = f?.category;
  late var _favorite = f?.isFavorite ?? false;
  late var _verified = f?.isVerified ?? false;
  late final List<_Conv> _convs = [
    for (final u in f?.units ?? const <String>[])
      if (u != _unit) _Conv(u, TextEditingController(text: fieldText(f!.unitFactor(u, _unit)))),
  ];
  var _saving = false;
  String? _createdId;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _brand, _serving, _usual, _barcode, _image, ..._values.values, ..._convs.map((c) => c.factor)]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (_saving) return;
    final serving = parseNumber(_serving.text);
    final usual = parseNumber(_usual.text);
    final v = {for (final m in Metric.values) m: parseNumber(_values[m]!.text)};
    final barcode = _opt(_barcode), image = _opt(_image);
    String? error;
    if (_name.text.trim().isEmpty) {
      error = 'יש להזין שם';
    } else if (serving == null || serving <= 0) {
      error = 'כמות הבסיס צריכה להיות גדולה מאפס';
    } else if (v.values.contains(null)) {
      error = 'יש למלא את כל הערכים. אם ערך הוא אפס, הזינו 0.';
    } else if (_opt(_usual) != null && (usual == null || usual <= 0)) {
      error = 'הכמות הרגילה צריכה להיות גדולה מאפס';
    } else if (barcode != null && !RegExp(r'^[0-9]{6,14}$').hasMatch(barcode)) {
      error = healthError('invalid_barcode');
    } else if (image != null && !image.startsWith('https://')) {
      error = 'כתובת התמונה צריכה להתחיל ב-https://';
    } else if (_convs.any((c) => (parseNumber(c.factor.text) ?? 0) <= 0)) {
      error = 'יש להזין ערך חיובי לכל המרת יחידות';
    }
    if (error != null) return setState(() => _error = error);

    // Keep full precision for untouched values.
    double keep(Metric m) => f != null && _values[m]!.text == fieldText(f!.nutrients[m]) ? f!.nutrients[m] : v[m]!;
    final convs = [for (final c in _convs) FoodConversion(c.unit, _unit, parseNumber(c.factor.text)!)];
    final convsChanged = f == null
        ? convs.isNotEmpty || _createdId != null
        : convs.length != f!.conversions.length ||
            convs.any((c) => c.toUnit != f!.servingUnit || fieldText(f!.unitFactor(c.fromUnit, c.toUnit)) != fieldText(c.factor));
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final actions = ref.read(healthActionsProvider);
      final saved = await actions.saveFood(
        FoodItem(
          id: f?.id ?? _createdId ?? '',
          name: _name.text.trim(),
          brand: _opt(_brand),
          servingAmount: serving!,
          servingUnit: _unit,
          calories: keep(Metric.calories),
          proteinG: keep(Metric.protein),
          carbsG: keep(Metric.carbs),
          fatG: keep(Metric.fat),
          fiberG: keep(Metric.fiber),
          isFavorite: _favorite,
          usageCount: f?.usageCount ?? 0,
          archived: false,
          category: _category,
          barcode: barcode,
          imageUrl: image,
          defaultAmount: usual,
          conversions: convs,
        ),
        withConversions: false,
      );
      _createdId = saved.id;
      if (convsChanged) await actions.saveConversions(saved.id, convs);
      if (_verified && f?.estimated == true) await actions.verifyFood(saved.id);
      if (!mounted) return;
      final fresh = (ref.read(healthFoodsProvider).valueOrNull ?? const <FoodItem>[])
          .where((x) => x.id == saved.id)
          .firstOrNull;
      Navigator.pop(context, fresh ?? saved);
    } catch (e) {
      if (mounted) setState(() => _error = healthError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = healthServingUnitLabel(_unit);
    final free = healthServingUnits.where((u) => u != _unit && !_convs.any((c) => c.unit == u)).toList();
    return HFormPage(
        title: f == null ? 'מזון חדש' : 'עריכת מזון',
        error: _error,
        action: Semantics(
          identifier: 'health-food-save',
          button: true,
          child: FilledButton(
            key: const Key('health-food-save'),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'שומר…' : 'שמירה'),
          ),
        ),
        children: [
      if (s != null)
        HNotice(
          s!.origin == 'label'
              ? 'הערכים נקראו מהתווית. בדקו אותם מול האריזה לפני השמירה.'
              : 'הערכים נלקחו מ-Open Food Facts, מאגר קהילתי. בדקו אותם מול האריזה.',
          warn: true,
        ),
      if (f != null)
        HChips([
          f!.estimated ? const HTag.estimated() : const HTag.verified(),
          HTag('מקור: ${healthSourceLabel(f!.source)}'),
        ]),
      HCard(title: 'פרטי המזון', child: HGap(children: [
      HField(_name, 'שם', number: false, key: const Key('health-food-name')),
      Row(children: [
        Expanded(child: HField(_brand, 'מותג (לא חובה)', number: false)),
        const SizedBox(width: 10),
        Expanded(
          child: DropdownButtonFormField<String?>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'קטגוריה'),
            items: [
              const DropdownMenuItem(value: null, child: Text('אוטומטית')),
              for (final c in {...healthCategories, if (_category != null) _category!})
                DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (c) => setState(() => _category = c),
          ),
        ),
      ]),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('מועדף'),
        value: _favorite,
        onChanged: (v) => setState(() => _favorite = v),
      ),
      ])),
      HCard(title: 'ערכים תזונתיים לפי כמות בסיס', child: HGap(children: [
      Row(children: [
        Expanded(child: HField(_serving, 'כמות בסיס')),
        const SizedBox(width: 10),
        Expanded(
          child: HUnitPicker(
              value: _unit,
              onChanged: (u) => setState(() {
                    _unit = u;
                    _convs.clear();
                  })),
        ),
      ]),
      HNutrientFields(_values),
      if (f?.assumptions.isNotEmpty == true) Text('הנחות: ${f!.assumptions.join(' · ')}', style: hMuted),
      if (f?.estimatedWeightG != null) Text('משקל משוער: ${healthGrams(f!.estimatedWeightG!)} גרם', style: hMuted),
      if (f?.estimated == true)
        SwitchListTile(
          key: const Key('health-food-verify'),
          contentPadding: EdgeInsets.zero,
          title: const Text('אימתתי את הערכים'),
          value: _verified,
          onChanged: (v) => setState(() => _verified = v),
        ),
      ])),
      HCard(title: 'מנה ויחידות', child: HGap(children: [
      HField(_usual, 'הכמות שאני אוכל בדרך כלל (לא חובה)', suffix: unit),
      for (final c in _convs)
        Row(children: [
          SizedBox(width: 110, child: Text('1 ${healthServingUnitLabel(c.unit)} =')),
          Expanded(child: HField(c.factor, 'שווה ל', suffix: unit)),
          IconButton(tooltip: 'הסרת המרה', onPressed: () => setState(() => _convs.remove(c)), icon: const Icon(Icons.close)),
        ]),
      if (free.isNotEmpty)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PopupMenuButton<String>(
            tooltip: 'הוספת יחידת מידה',
            onSelected: (u) => setState(() => _convs.add(_Conv(u, TextEditingController()))),
            itemBuilder: (_) => [for (final u in free) PopupMenuItem(value: u, child: Text(healthServingUnitLabel(u)))],
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.add, color: HealthColors.green, size: 20),
                SizedBox(width: 6),
                Text('הוספת יחידת מידה', style: TextStyle(color: HealthColors.green, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ),
      ])),
      HCard(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ExpansionTile(
          initiallyExpanded: _barcode.text.isNotEmpty || _image.text.isNotEmpty,
          maintainState: true,
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          childrenPadding: const EdgeInsets.only(top: 6, bottom: 16),
          title: const Text('ברקוד ותמונה', style: hTitle),
          children: [HGap(children: [
      HField(_barcode, 'ברקוד (לא חובה)'),
      HField(_image, 'כתובת תמונה (לא חובה)', number: false, hint: 'https://'),
          ])],
        ),
      ),
    ]);
  }
}

class _Conv {
  _Conv(this.unit, this.factor);
  final String unit;
  final TextEditingController factor;
}
