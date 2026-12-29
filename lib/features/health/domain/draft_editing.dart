import '../data/models/food_item_model.dart';
import '../data/models/meal_draft_model.dart';
import '../data/models/meal_package_model.dart';
import '../data/models/nutrients.dart';
import 'health_analytics.dart';

double _round(double v) => (v * 10000).roundToDouble() / 10000;

extension DraftItemMath on MealDraftItem {
  double get amount => quantity * servingAmount;

  double? value(Metric m) => switch (m) {
        Metric.calories => calories,
        Metric.protein => proteinG,
        Metric.fiber => fiberG,
        Metric.carbs => carbsG,
        Metric.fat => fatG,
      };

  double? baseValue(Metric m) => switch (m) {
        Metric.calories => baseCalories,
        Metric.protein => baseProteinG,
        Metric.fiber => baseFiberG,
        Metric.carbs => baseCarbsG,
        Metric.fat => baseFatG,
      };

  bool get usesCatalog => foodItemId != null && nutritionSource != 'manual';
  bool get ready => nutrientsComplete && !needsReview && reason != 'ambiguous_match';

  MealDraftItem patch(Map<String, dynamic> changes) => MealDraftItem.fromJson({
        ...toUpdateJson(),
        for (final m in Metric.values) m.column: value(m),
        'resolved': resolved,
        'reason': reason,
        'candidates': [for (final c in candidates) {'id': c.id, 'name': c.name}],
        ...changes,
      });

  /// Mirrors private.health_apply_preview so the screen updates instantly.
  MealDraftItem withAmount(double next, {String? unit, FoodItem? food}) {
    final u = unit ?? servingUnit;
    final sameUnit = u == servingUnit;
    final serving = sameUnit ? servingAmount : 1.0;
    final baseUnit = baseServingUnit ?? servingUnit;
    final base = baseServingAmount;
    double? factor;
    if (base != null && base > 0) {
      final conv = u == baseUnit ? 1.0 : (usesCatalog ? food?.unitFactor(u, baseUnit) : null);
      if (conv != null) factor = next * conv / base;
    } else if (sameUnit && amount > 0) {
      factor = next / amount;
    }
    return patch({
      'quantity': _round(next / serving),
      'serving_amount': serving,
      'serving_unit': u,
      for (final m in Metric.values)
        m.column: () {
          final v = base != null ? baseValue(m) : value(m);
          return factor == null || v == null ? null : _round(v * factor);
        }(),
    });
  }
}

MealDraftItem draftItemFromFood(FoodItem food, {double? amount, String? unit}) {
  final u = unit ?? food.servingUnit;
  final a = amount ?? food.usualAmount;
  final conv = food.unitFactor(u, food.servingUnit) ?? 1;
  final n = food.nutrients * (a * conv / food.servingAmount);
  return MealDraftItem.fromJson({
    'name': food.name,
    'brand': food.brand,
    'food_item_id': food.id,
    'quantity': _round(a / food.servingAmount),
    'serving_amount': food.servingAmount,
    'serving_unit': u,
    'match_stage': 'user',
    'confidence': 1,
    'resolved': true,
    'nutrition_source': food.source == 'ai_estimate' ? 'ai_estimate' : 'catalog',
    'estimated': food.estimated,
    'values_verified': food.isVerified,
    'assumptions': food.assumptions,
    'estimated_weight_g': food.estimatedWeightG,
    'base_serving_amount': food.servingAmount,
    'base_serving_unit': food.servingUnit,
    for (final m in Metric.values) ...{
      m.column: _round(n[m]),
      'base_${m.column}': food.nutrients[m],
    },
  });
}

/// Hand-entered values for the eaten amount. Missing values stay missing.
MealDraftItem manualDraftItem({
  MealDraftItem? from,
  required String name,
  required double amount,
  required String unit,
  required Map<Metric, double?> values,
  required bool verified,
  bool saveToLibrary = false,
}) {
  final complete = Metric.values.every((m) => values[m] != null);
  return MealDraftItem.fromJson({
    'id': from?.id ?? '',
    'name': name,
    'brand': from?.brand,
    'food_item_id': from?.foodItemId,
    'quantity': 1,
    'serving_amount': amount,
    'serving_unit': unit,
    'resolved': complete,
    'nutrition_source': 'manual',
    'estimated': !verified,
    'values_verified': verified,
    'needs_review': !complete,
    'save_to_library': saveToLibrary,
    'assumptions': from?.assumptions ?? const <String>[],
    'estimated_weight_g': from?.estimatedWeightG,
    'base_serving_amount': amount,
    'base_serving_unit': unit,
    for (final m in Metric.values) ...{
      m.column: values[m],
      'base_${m.column}': values[m],
    },
  });
}

/// Sum of a metric, or null when any item lacks it.
double? draftTotal(List<MealDraftItem> items, Metric m) {
  if (items.isEmpty) return null;
  var sum = 0.0;
  for (final i in items) {
    final v = i.value(m);
    if (v == null) return null;
    sum += v;
  }
  return sum;
}

const _filler = {
  'אכלתי', 'שתיתי', 'אכלנו', 'שתינו', 'של', 'את', 'עמ', 'עוד', 'גמ', 'קצת', 'הרבה', 'מנה', 'מנת',
  'מנות', 'גרמ', 'גר', 'מל', 'כוס', 'כוסות', 'פרוסה', 'פרוסת', 'פרוסות', 'חצי', 'רבע', 'אחד',
  'אחת', 'שני', 'שתי', 'שתיימ', 'שלוש', 'שלושה', 'ארבע', 'יחידה', 'יחידות', 'כפ', 'כפית', 'כפות',
  'היומ', 'אתמול', 'בבוקר', 'בצהריימ', 'בערב', 'בלילה', 'בשעה', 'לארוחת', 'ארוחת', 'בוקר',
  'צהריימ', 'ערב', 'גדול', 'גדולה', 'קטנ', 'קטנה', 'בערכ', 'בלי', 'ללא', 'צלחת', 'קערה', 'סקופ',
  'אני', 'היה', 'לי', 'וגמ', 'או', 'על', 'זה', 'כמו',
};

/// Words in the description that no recognized item accounts for.
List<String> descriptionGaps(String? raw, List<MealDraftItem> items) {
  if (raw == null || raw.trim().isEmpty) return const [];
  final known = [
    for (final i in items)
      ...normalizeFoodName('${i.name} ${i.brand ?? ''} ${i.assumptions.join(' ')}').split(' '),
  ].where((w) => w.length > 1).toList();
  String root(String w) => w.length > 4 ? w.substring(0, w.length - 2) : w;
  bool covered(String w) =>
      known.any((k) => k.contains(root(w)) || (k.length > 2 && w.contains(root(k))));
  final gaps = <String>[];
  for (final original in raw.split(RegExp(r'[\s,+.]+'))) {
    final w = normalizeFoodName(original);
    if (w.length < 3 || RegExp(r'\d').hasMatch(w) || _filler.contains(w) || covered(w)) continue;
    var shown = original.replaceAll(RegExp(r'[^\p{L}"״׳]', unicode: true), '');
    if ('והבל'.contains(w[0]) && w.length > 3) {
      final rest = w.substring(1);
      if (_filler.contains(rest) || covered(rest)) continue;
      if (w[0] == 'ו') shown = shown.substring(1);
    }
    if (!gaps.contains(shown)) gaps.add(shown);
  }
  return gaps;
}

extension DraftToPackage on MealDraftItem {
  MealPackageItem toPackageItem() => MealPackageItem(
        foodItemId: foodItemId,
        name: name,
        brand: brand,
        quantity: quantity,
        servingAmount: servingAmount,
        servingUnit: servingUnit,
        sortOrder: 0,
        baseServingAmount: baseServingAmount,
        baseServingUnit: baseServingUnit,
        baseCalories: baseCalories,
        baseProteinG: baseProteinG,
        baseCarbsG: baseCarbsG,
        baseFatG: baseFatG,
        baseFiberG: baseFiberG,
        assumptions: assumptions,
        estimatedWeightG: estimatedWeightG,
        valuesVerified: valuesVerified,
      );
}

/// Same generated title the server gives a draft.
String autoMealTitle(List<MealDraftItem> items) {
  final names = {for (final i in items) if (i.name.trim().isNotEmpty) i.name.trim()};
  return names.take(3).join(', ') + (names.length > 3 ? ' ועוד ${names.length - 3}' : '');
}
