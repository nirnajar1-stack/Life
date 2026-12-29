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

/// Calendar dates are handled as UTC midnights so arithmetic ignores DST.
DateTime healthDate(String iso) {
  final d = DateTime.parse(iso);
  return DateTime.utc(d.year, d.month, d.day);
}

String healthIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String healthShift(String iso, int days) =>
    healthIso(healthDate(iso).add(Duration(days: days)));

int healthDaysBetween(String from, String to) =>
    healthDate(to).difference(healthDate(from)).inDays;

/// Sunday of the week containing [iso].
String healthWeekStart(String iso) =>
    healthShift(iso, -(healthDate(iso).weekday % 7));

/// The instant at which Jerusalem clocks show [hour]:[minute] on [iso].
DateTime healthInstant(String iso, int hour, int minute) {
  final wall = healthDate(iso).add(Duration(hours: hour, minutes: minute));
  return wall.subtract(Duration(hours: _israelOffsetHours(wall.subtract(const Duration(hours: 2)))));
}

/// Same boundaries as the server's suggestMealTypeByTime.
String healthMealTypeAt(DateTime instant) {
  final wall = jerusalemDateTime(instant);
  final m = wall.hour * 60 + wall.minute;
  if (m >= 300 && m < 630) return 'breakfast';
  if (m >= 720 && m < 960) return 'lunch';
  if (m >= 1050 && m < 1290) return 'dinner';
  return 'snack';
}

/// When to log a meal on [iso]: now for today, otherwise a typical time.
DateTime healthLogTime(String iso, [String? mealType, DateTime? now]) {
  final current = (now ?? DateTime.now()).toUtc();
  if (iso == healthTodayIso(current)) return current;
  return switch (mealType) {
    'breakfast' => healthInstant(iso, 8, 0),
    'lunch' => healthInstant(iso, 13, 0),
    'snack' => healthInstant(iso, 16, 30),
    'dinner' => healthInstant(iso, 19, 30),
    _ => healthInstant(iso, 12, 0),
  };
}
