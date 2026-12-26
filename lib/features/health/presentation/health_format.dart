String healthLtr(String value) => '\u2066$value\u2069';

String healthKcal(double value) => value.round().toString();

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
