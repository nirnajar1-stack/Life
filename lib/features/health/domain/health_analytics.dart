import '../data/models/food_item_model.dart';
import '../data/models/meal_log_model.dart';
import '../data/models/nutrients.dart';
import '../data/models/nutrition_target_model.dart';
import 'health_day.dart';

class DayStats {
  DayStats(this.day, this.meals, this.target)
      : total = Nutrients.sum(meals.map((m) => m.nutrients));

  final String day;
  final List<MealLog> meals;
  final NutritionTarget? target;
  final Nutrients total;

  bool get logged => meals.isNotEmpty;
}

class GoalStats {
  const GoalStats(this.met, this.eligible);
  final List<DayStats> met;
  final int eligible;
  double? get rate => eligible == 0 ? null : met.length / eligible;
}

class FoodStat {
  FoodStat(this.name);
  final String name;
  var total = const Nutrients();
  final meals = <MealLog>[];
  var count = 0;
}

class Bucket {
  Bucket(this.label);
  final String label;
  final meals = <MealLog>[];
  Nutrients get total => Nutrients.sum(meals.map((m) => m.nutrients));
}

const hourBuckets = [
  (0, 'לילה', '00–06'),
  (6, 'בוקר', '06–11'),
  (11, 'צהריים', '11–15'),
  (15, 'אחה״צ', '15–18'),
  (18, 'ערב', '18–21'),
  (21, 'מאוחר', '21–24'),
];

Map<String, List<MealLog>> groupByDay(Iterable<MealLog> meals) {
  final map = <String, List<MealLog>>{};
  for (final m in meals) {
    (map[m.eatenOn] ??= []).add(m);
  }
  return map;
}

List<DayStats> dayStats(
    List<MealLog> meals, List<NutritionTarget> targets, String from, String to) {
  final grouped = groupByDay(meals);
  return [
    for (var i = 0; i <= healthDaysBetween(from, to); i++)
      DayStats(healthShift(from, i), grouped[healthShift(from, i)] ?? const [],
          targetOn(targets, healthShift(from, i))),
  ];
}

/// Averages and goal rates count logged days only.
class HealthAnalytics {
  HealthAnalytics(this.days, {this.previous = const []})
      : logged = days.where((d) => d.logged).toList() {
    meals = [for (final d in logged) ...d.meals];
    final foods = <String, FoodStat>{};
    for (final meal in meals) {
      for (final item in meal.items) {
        final stat = foods[item.foodKey] ??= FoodStat(item.name);
        stat.total = stat.total + item.nutrients;
        stat.count++;
        if (stat.meals.isEmpty || !identical(stat.meals.last, meal)) stat.meals.add(meal);
        itemCount++;
        if (item.estimated) estimatedCount++;
      }
    }
    this.foods = foods.values.toList();
  }

  final List<DayStats> days;
  final List<DayStats> logged;
  final List<DayStats> previous;
  late final List<MealLog> meals;
  late final List<FoodStat> foods;
  var itemCount = 0;
  var estimatedCount = 0;

  static Nutrients? averageOf(Iterable<DayStats> days) {
    final used = days.where((d) => d.logged).toList();
    if (used.isEmpty) return null;
    return Nutrients.sum(used.map((d) => d.total)) * (1 / used.length);
  }

  Nutrients get average => averageOf(logged) ?? const Nutrients();
  Nutrients? get previousAverage => averageOf(previous);
  int get previousLogged => previous.where((d) => d.logged).length;
  double get coverage => days.isEmpty ? 0 : logged.length / days.length;
  bool get partial => logged.length < 3 || coverage < 0.6;
  double? get estimatedShare => itemCount == 0 ? null : estimatedCount / itemCount;

  /// Mean of the targets that applied on the logged days.
  double? averageTarget(Metric m) {
    final values = [for (final d in logged) d.target?.of(m)].whereType<double>().toList();
    return values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
  }

  GoalStats goals(Metric m) {
    var eligible = 0;
    final met = <DayStats>[];
    for (final d in logged) {
      final t = d.target?.of(m);
      if (t == null) continue;
      eligible++;
      if (m.met(d.total[m], t)) met.add(d);
    }
    return GoalStats(met, eligible);
  }

  List<FoodStat> topSources(Metric m, [int limit = 5]) =>
      (foods.where((f) => f.total[m] > 0).toList()
            ..sort((a, b) => b.total[m].compareTo(a.total[m])))
          .take(limit)
          .toList();

  List<FoodStat> commonFoods([int limit = 5]) =>
      ([...foods]..sort((a, b) => b.count.compareTo(a.count))).take(limit).toList();

  List<Bucket> commonMeals([int limit = 5]) =>
      (_group((meal) => meal.name.trim())..sort((a, b) => b.meals.length.compareTo(a.meals.length)))
          .take(limit)
          .toList();

  List<Bucket> byMealType() => _group((meal) => meal.mealType);

  List<Bucket> byHour() {
    final buckets = [for (final b in hourBuckets) Bucket(b.$2)];
    for (final meal in meals) {
      final hour = jerusalemDateTime(meal.eatenAt).hour;
      buckets[hourBuckets.lastIndexWhere((b) => hour >= b.$1)].meals.add(meal);
    }
    return buckets;
  }

  /// Consecutive periods keyed by their first day.
  List<(String, List<DayStats>)> periods({required bool monthly}) {
    final map = <String, List<DayStats>>{};
    for (final d in days) {
      (map[monthly ? '${d.day.substring(0, 8)}01' : healthWeekStart(d.day)] ??= []).add(d);
    }
    return [for (final e in map.entries) (e.key, e.value)];
  }

  List<Bucket> _group(String Function(MealLog) key) {
    final map = <String, Bucket>{};
    for (final meal in meals) {
      final k = key(meal);
      (map[k] ??= Bucket(k)).meals.add(meal);
    }
    return map.values.toList();
  }
}

/// One short, factual note about a day. [question] continues in the chat.
class HealthInsight {
  const HealthInsight(this.text, this.question);
  final String text;
  final String question;
}

HealthInsight dailyInsight(DayStats day, List<Metric> priority, {required bool isToday}) {
  if (!day.logged) {
    return HealthInsight(
      isToday ? 'עוד לא תועדו ארוחות היום. אחרי התיעוד הראשון תופיע כאן תובנה.' : 'אין תיעוד ביום הזה.',
      'סכם לי את התזונה של השבוע האחרון',
    );
  }
  if (day.target == null) {
    return const HealthInsight(
        'הגדרת יעדים אישיים תאפשר להשוות את הצריכה ליעד.', 'סכם לי את התזונה של השבוע האחרון');
  }
  Metric? gapMetric;
  var gap = 0.0;
  for (final m in [...priority, ...Metric.values.where((m) => !priority.contains(m))]) {
    final t = day.target!.of(m);
    if (t == null) continue;
    final ratio = day.total[m] / t;
    if (!m.isMinimum && ratio > 1.1) {
      return HealthInsight(
          'הצריכה של ${m.label} גבוהה ב-${((ratio - 1) * 100).round()}% מהיעד שהגדרת.',
          isToday ? 'איך אני ביחס ליעד ה${m.label} שלי היום?' : 'מהם מקורות ה${m.label} העיקריים שלי?');
    }
    if (m.isMinimum && 1 - ratio > gap) {
      gap = 1 - ratio;
      gapMetric = m;
    }
  }
  if (gapMetric != null) {
    final left = (day.target!.of(gapMetric)! - day.total[gapMetric]).round();
    return HealthInsight(
      isToday ? 'חסרים עוד $left ג׳ ${gapMetric.label} ליעד היומי.' : 'ביום הזה חסרו $left ג׳ ${gapMetric.label} ליעד.',
      isToday ? 'מה כדאי לאכול כדי להשלים ${gapMetric.label}?' : 'מהם מקורות ה${gapMetric.label} העיקריים שלי?',
    );
  }
  final reached = [for (final m in [Metric.protein, Metric.fiber]) if (day.target!.of(m) != null) m.label];
  return HealthInsight(
      reached.isEmpty ? 'הצריכה המתועדת נמצאת בטווח היעדים.' : 'הגעת ליעד ${reached.join(' ו')} שהגדרת.',
      'אילו הרגלים יש לי?');
}

List<MealLog> filterMeals(List<MealLog> meals,
    {String query = '', String? mealType, String? foodKey}) {
  final q = query.trim().toLowerCase();
  return meals.where((meal) {
    if (mealType != null && meal.mealType != mealType) return false;
    if (foodKey != null && !meal.items.any((i) => i.foodKey == foodKey)) return false;
    return q.isEmpty ||
        meal.name.toLowerCase().contains(q) ||
        meal.items.any((i) => i.name.toLowerCase().contains(q));
  }).toList();
}

// ---------- library ----------

const _categoryWords = {
  'חלבונים': ['עוף', 'בשר', 'ביצ', 'טונה', 'סלמון', 'דג', 'הודו', 'טופו', 'שניצל', 'חביתה'],
  'מוצרי חלב': ['יוגורט', 'חלב', 'גבינ', 'קוטג', 'מעדן'],
  'דגנים ופחמימות': ['אורז', 'לחם', 'פסטה', 'שיבולת', 'פיתה', 'קוסקוס', 'תפוח אדמה', 'קינואה', 'פתיתים'],
  'פירות': ['בננה', 'תפוח', 'תות', 'ענב', 'אבוקדו', 'תפוז', 'מנגו', 'אבטיח', 'תמר'],
  'ירקות': ['סלט', 'עגבני', 'מלפפון', 'גזר', 'ברוקולי', 'ירק', 'פלפל', 'חסה'],
  'קטניות': ['עדשים', 'חומוס', 'שעועית', 'אפונה', 'אדממה'],
  'אגוזים ושומנים': ['שקד', 'אגוז', 'טחינה', 'שמן', 'בוטנ'],
  'משקאות': ['קפה', 'תה', 'מיץ', 'שייק', 'קולה'],
  'מתוקים וחטיפים': ['שוקולד', 'עוג', 'חטיף', 'גלידה', 'במבה'],
};
final healthCategories = [..._categoryWords.keys, 'אחר'];

/// The user's category, or a guess from the name.
String foodCategory(FoodItem food) {
  if (food.category != null && food.category!.isNotEmpty) return food.category!;
  if (food.name.contains('תפוח אדמה')) return 'דגנים ופחמימות';
  for (final e in _categoryWords.entries) {
    if (e.value.any((w) => w == 'תה' ? food.name.split(' ').contains(w) : food.name.contains(w))) {
      return e.key;
    }
  }
  return 'אחר';
}

String normalizeFoodName(String s) {
  const finals = {'ך': 'כ', 'ם': 'מ', 'ן': 'נ', 'ף': 'פ', 'ץ': 'צ'};
  return s
      .toLowerCase()
      .split('')
      .map((c) => finals[c] ?? c)
      .join()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _stem(String word) {
  for (final suffix in ['ימ', 'ות', 'ה']) {
    if (word.length > 3 && word.endsWith(suffix)) {
      return word.substring(0, word.length - suffix.length);
    }
  }
  return word;
}

/// Pairs of foods that look like the same item.
List<(FoodItem, FoodItem)> findDuplicates(List<FoodItem> foods) {
  String key(FoodItem f) =>
      (normalizeFoodName(f.name).split(' ').map(_stem).toList()..sort()).join();
  final first = <String, FoodItem>{};
  final pairs = <(FoodItem, FoodItem)>[];
  for (final f in foods) {
    final byName = first[key(f)];
    final byCode = f.barcode == null ? null : first['#${f.barcode}'];
    if (byName != null) pairs.add((byName, f));
    if (byCode != null && !identical(byCode, byName)) pairs.add((byCode, f));
    first.putIfAbsent(key(f), () => f);
    if (f.barcode != null) first.putIfAbsent('#${f.barcode}', () => f);
  }
  return pairs;
}
