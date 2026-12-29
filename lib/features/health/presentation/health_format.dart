import 'package:intl/intl.dart';

import '../data/models/nutrients.dart';
import '../domain/health_day.dart';

String healthLtr(String value) => '\u2066$value\u2069';

final _thousands = NumberFormat('#,##0', 'en');

String healthKcal(double value) => _thousands.format(value.round());

String healthKcalLabel(double value) => '${healthKcal(value)} קק״ל';

String healthMissingLabel() => 'חסר';

String healthOptionalKcal(double? value) =>
    value == null ? healthMissingLabel() : healthKcalLabel(value);

String healthOptionalGrams(double? value) =>
    value == null ? healthMissingLabel() : '${healthGrams(value)}g';

String healthGrams(double value) {
  if (value == value.roundToDouble()) return value.round().toString();
  return value.toStringAsFixed(1);
}

String healthMealTypeLabel(String mealType) {
  return switch (mealType) {
    'breakfast' => 'בוקר',
    'snack' => 'ביניים',
    'lunch' => 'צהריים',
    'dinner' => 'ערב',
    _ => 'אחר',
  };
}

const healthServingUnits = ['unit', 'gram', 'ml', 'cup', 'slice', 'scoop'];
const healthMealTypes = ['breakfast', 'snack', 'lunch', 'dinner', 'other'];

String healthServingUnitLabel(String unit) {
  return switch (unit) {
    'unit' => 'יחידה',
    'gram' => 'גרם',
    'ml' => 'מ״ל',
    'cup' => 'כוס',
    'slice' => 'פרוסה',
    'scoop' => 'סקופ',
    _ => unit,
  };
}

String healthBlockReasonLabel(String reason) {
  return switch (reason) {
    'ambiguous_match' => 'יש התאמה לא ודאית',
    'missing_unit_conversion' => 'חסרה המרת יחידה',
    'food_unavailable' => 'המזון אינו זמין',
    'needs_review' => 'יש ערך שדורש בדיקה',
    _ => 'יש פריט שלא זוהה',
  };
}

String healthMealTypeSourceLabel(String? source) {
  return switch (source) {
    'user' => 'בחירה',
    'package' => 'חבילה',
    _ => 'שעה',
  };
}

const _plural = {'unit': 'יחידות', 'cup': 'כוסות', 'slice': 'פרוסות', 'scoop': 'סקופים'};

String healthAmount(double amount, String unit) =>
    '${healthGrams(amount)} ${(amount > 1 ? _plural[unit] : null) ?? healthServingUnitLabel(unit)}';

String healthG(double value) => '${healthGrams((value * 10).round() / 10)} ג׳';

String healthSourceLabel(String? source) => switch (source) {
      'catalog' => 'ספרייה',
      'package' => 'ארוחה קבועה',
      'history' => 'היסטוריה',
      'ai_estimate' => 'הערכת AI',
      'manual' => 'הזנה ידנית',
      'seed' => 'מאגר בסיס',
      _ => 'ספרייה',
    };

String healthChannelLabel(String source) => switch (source) {
      'package' => 'ארוחה קבועה',
      'quick_add' => 'הוספה מהירה',
      'telegram_text' => 'Telegram',
      'telegram_image' => 'תמונה מ-Telegram',
      'agent' => 'עוזר התזונה',
      _ => 'תיעוד באפליקציה',
    };

String healthError(Object error) {
  final code = error.toString();
  const known = {
    'gemini_disabled': 'ניתוח ה-AI כבוי כרגע.',
    'gemini_unconfigured': 'ניתוח ה-AI אינו מוגדר.',
    'gemini_rate_limited': 'הגעת למגבלת ניתוחי ה-AI. אפשר להזין ידנית.',
    'gemini_quota': 'שירות ה-AI עמוס כרגע. נסו שוב מאוחר יותר.',
    'gemini_timeout': 'הניתוח ארך יותר מדי. נסו שוב.',
    'no_food_found': 'לא זיהינו מזון בתמונה.',
    'label_not_found': 'לא זיהינו תווית ערכים תזונתיים בתמונה.',
    'unsupported_media': 'סוג הקובץ אינו נתמך. נסו תמונת JPG או PNG.',
    'invalid_media': 'התמונה גדולה מדי או פגומה.',
    'product_not_found': 'המוצר לא נמצא במאגר.',
    'invalid_barcode': 'ברקוד צריך להכיל 6 עד 14 ספרות.',
    'barcode_lookup_failed': 'מאגר המוצרים לא זמין כרגע.',
    'draft_not_open': 'הטיוטה כבר נשמרה או בוטלה, ייתכן שבמכשיר אחר.',
    'too_many_items': 'אפשר לשמור עד 40 רכיבים בארוחה.',
    'food item not found': 'אחד המזונות הועבר לארכיון.',
    'not_found': 'הפריט לא נמצא.',
    '23505': 'כבר קיים מזון בשם הזה.',
    'duplicate key': 'כבר קיים מזון בשם הזה.',
  };
  for (final e in known.entries) {
    if (code.contains(e.key)) return e.value;
  }
  if (code.contains('gemini')) return 'הניתוח נכשל. נסו שוב או הזינו ידנית.';
  if (RegExp('ClientException|SocketException|Failed to fetch|XMLHttpRequest|TimeoutException')
      .hasMatch(code)) {
    return 'אין חיבור לשרת. בדקו את החיבור ונסו שוב.';
  }
  return 'הפעולה נכשלה. נסו שוב.';
}

String healthValue(Metric m, double v) =>
    m == Metric.calories ? healthKcalLabel(v) : healthG(v);

String healthNumber(Metric m, double v) =>
    m == Metric.calories ? healthKcal(v) : healthGrams((v * 10).round() / 10);

String healthUnit(Metric m) => m == Metric.calories ? 'קק״ל' : 'ג׳';

String healthTime(DateTime at) {
  final w = jerusalemDateTime(at);
  return '${w.hour.toString().padLeft(2, '0')}:${w.minute.toString().padLeft(2, '0')}';
}

String healthShortDate(String iso) {
  final d = healthDate(iso);
  return '${d.day}.${d.month}';
}

String healthDayTitle(String iso) {
  final diff = healthDaysBetween(iso, healthTodayIso());
  final date = DateFormat('EEEE, d בMMMM', 'he').format(healthDate(iso));
  if (diff == 0) return 'היום, ${DateFormat('d בMMMM', 'he').format(healthDate(iso))}';
  if (diff == 1) return 'אתמול, ${DateFormat('d בMMMM', 'he').format(healthDate(iso))}';
  return date;
}

String healthMacros(Nutrients n) =>
    'חלבון ${healthG(n.protein)} · סיבים ${healthG(n.fiber)} · פחמ׳ ${healthG(n.carbs)} · שומן ${healthG(n.fat)}';
