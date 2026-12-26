import 'package:flutter_test/flutter_test.dart';
import 'package:life_app/features/health/domain/health_day.dart';

void main() {
  test('uses Asia/Jerusalem calendar day across UTC midnight and DST', () {
    expect(
      healthTodayIso(DateTime.utc(2026, 12, 18, 22, 30)),
      '2026-12-19',
    );
    expect(
      healthTodayIso(DateTime.utc(2026, 7, 1, 21, 30)),
      '2026-07-02',
    );
    expect(
      jerusalemDateTime(DateTime.utc(2026, 12, 19, 10)).hour,
      12,
    );
    expect(
      jerusalemDateTime(DateTime.utc(2026, 7, 1, 10)).hour,
      13,
    );
  });
}
