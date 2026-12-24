import 'package:flutter_test/flutter_test.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/reminder.dart';

void main() {
  const seven = (hour: 19, minute: 0);

  test('two weeks of evenings, then quiet', () {
    final t = reminderTimes(DateTime(2026, 12, 24, 12), seven, goalMet: false);
    expect(t, hasLength(14));
    expect(t.first, DateTime(2026, 12, 24, 19));
    expect(t.last, DateTime(2027, 1, 6, 19));
  });

  test('not today once the goal is met or the hour has passed', () {
    final tomorrow = DateTime(2026, 12, 25, 19);
    expect(
        reminderTimes(DateTime(2026, 12, 24, 12), seven, goalMet: true).first,
        tomorrow);
    expect(
        reminderTimes(DateTime(2026, 12, 24, 19), seven, goalMet: false).first,
        tomorrow);
  });

  test('stays at seven across a clock change', () {
    final t = reminderTimes(DateTime(2027, 3, 25, 12), seven, goalMet: false);
    expect(t.map((d) => (d.hour, d.minute)).toSet(), {(19, 0)});
    expect(t.map((d) => d.day), containsAllInOrder([27, 28, 29]));
  });

  test('time settings', () {
    expect(parseClock('07:05'), (hour: 7, minute: 5));
    expect(clockString((hour: 7, minute: 5)), '07:05');
    for (final bad in [null, '', '25:00', '12:60', 'x']) {
      expect(parseClock(bad), isNull);
    }
  });

  test('the message states facts and stays short', () {
    const en = L10n('both');
    expect(dayLine(en, minutes: 10, goal: 25, words: 12),
        '10 of 25 minutes today · 12 words waiting');
    expect(dayLine(en, minutes: 0, goal: 25, words: 1),
        '25 minutes of Estonian today · 1 word waiting');
    expect(dayLine(const L10n('et'), minutes: 10, goal: 25, words: 0),
        'Täna 10/25 minutit');
  });
}
