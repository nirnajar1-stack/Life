/// Calendar day in Asia/Jerusalem, matching meal_logs.eaten_on.
String healthTodayIso([DateTime? now]) {
  final local = jerusalemDateTime(now ?? DateTime.now().toUtc());
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}

DateTime jerusalemDateTime(DateTime utc) {
  final instant = utc.toUtc();
  final offsetHours = _israelOffsetHours(instant);
  return instant.add(Duration(hours: offsetHours));
}

int _israelOffsetHours(DateTime utc) {
  final year = utc.year;
  final dstStart = _jerusalemDstStartUtc(year);
  final dstEnd = _jerusalemDstEndUtc(year);
  final inDst = !utc.isBefore(dstStart) && utc.isBefore(dstEnd);
  return inDst ? 3 : 2;
}

DateTime _jerusalemDstStartUtc(int year) {
  final lastSunday = _lastSunday(year, 3);
  final fridayBefore = lastSunday.subtract(const Duration(days: 2));
  // 02:00 Israel standard time = 00:00 UTC.
  return DateTime.utc(year, fridayBefore.month, fridayBefore.day);
}

DateTime _jerusalemDstEndUtc(int year) {
  final lastSunday = _lastSunday(year, 10);
  // 02:00 Israel daylight time = 23:00 UTC the previous day.
  return DateTime.utc(year, lastSunday.month, lastSunday.day)
      .subtract(const Duration(hours: 1));
}

DateTime _lastSunday(int year, int month) {
  final lastDay = DateTime.utc(year, month + 1, 0);
  return lastDay.subtract(Duration(days: lastDay.weekday % 7));
}
