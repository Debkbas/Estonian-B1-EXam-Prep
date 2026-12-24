// The clock-change cases only bite in a time zone that has them:
//   TZ=Europe/Tallinn flutter test test/dates_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/streak.dart';

void main() {
  test('addDays always lands on midnight, across both clock changes', () {
    for (final start in [DateTime(2026, 3, 20), DateTime(2026, 10, 20)]) {
      for (var i = 0; i < 15; i++) {
        final d = addDays(start, i);
        expect((d.hour, d.day), (0, DateTime.utc(start.year, start.month, start.day + i).day));
      }
    }
  });

  test('daysBetween counts calendar days', () {
    expect(daysBetween(DateTime(2026, 3, 28), DateTime(2026, 3, 30)), 2);
    expect(daysBetween(DateTime(2026, 10, 24), DateTime(2026, 10, 26)), 2);
    expect(daysBetween(DateTime(2026, 5, 1, 23), DateTime(2026, 5, 2)), 1);
  });

  test('streak does not lose a day when clocks go forward', () {
    final m = {
      for (var i = 0; i < 10; i++) addDays(DateTime(2026, 3, 25), i): 30
    };
    expect(currentStreak(m, 25, today: DateTime(2026, 4, 3)), 10);
  });

  test('ISO weeks', () {
    expect(isoWeekKey(DateTime(2026, 1, 1)), '2026-W1');
    expect(isoWeekKey(DateTime(2026, 7, 6)), '2026-W28');
    expect(isoWeekKey(DateTime(2027, 1, 1)), '2026-W53');
  });
}
