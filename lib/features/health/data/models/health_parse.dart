double healthDouble(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  return double.parse(value.toString());
}

int healthInt(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toInt();
  return int.parse(value.toString());
}

DateTime? healthDateTime(dynamic value) {
  if (value == null) return null;
  return DateTime.parse(value.toString());
}
