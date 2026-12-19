String healthLtr(String value) => '\u2066$value\u2069';

String healthKcal(double value) => value.round().toString();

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

String healthMealTypeSourceLabel(String? source) {
  return switch (source) {
    'user' => 'בחירה',
    'package' => 'חבילה',
    _ => 'שעה',
  };
}
