import 'package:flutter_test/flutter_test.dart';
import 'package:rada/domain/mock_time.dart';
import 'package:rada/domain/study_clock.dart';

void main() {
  late DateTime now;
  late StudyClock clock;
  setUp(() {
    now = DateTime(2026, 12, 24, 12);
    clock = StudyClock(() => now);
  });
  void wait(int minutes) => now = now.add(Duration(minutes: minutes));

  test('reading quietly counts, walking away does not', () {
    clock.touch();
    wait(9);
    clock.touch();
    wait(3);
    clock.touch();
    expect(clock.seconds, 12 * 60);
    wait(60);
    expect(clock.paused, isTrue);
    expect(clock.seconds, 12 * 60);
    clock.touch();
    expect(clock.paused, isFalse);
    wait(2);
    expect(clock.seconds, 14 * 60);
  });

  test('nobody asked in between: the gap is still found', () {
    clock.touch();
    wait(5);
    clock.touch();
    wait(600); // Mac asleep overnight
    clock.touch();
    wait(1);
    expect(clock.seconds, 6 * 60);
  });

  test('hidden: silence stops at once, sound goes on', () {
    clock.touch();
    wait(3);
    clock.hide();
    wait(5);
    clock.touch(); // cannot be the learner
    expect(clock.seconds, 3 * 60);
    clock.show();
    clock.touch(sound: true);
    clock.hide();
    for (var i = 0; i < 20; i++) {
      wait(1);
      clock.touch(sound: true);
    }
    expect(clock.seconds, 23 * 60);
    wait(30);
    clock.show();
    expect(clock.seconds, 23 * 60);
  });

  test('a clock set back never takes minutes away', () {
    clock.touch();
    wait(-30);
    expect(clock.seconds, 0);
    clock.touch();
    wait(1);
    expect(clock.seconds, greaterThanOrEqualTo(0));
  });

  test('limits share out the official section times', () {
    int min(String s, int q) => mockLimit(s, q).inMinutes;
    expect([for (final q in [9, 6, 10, 8]) min('lugemine', q)],
        [14, 9, 15, 12]); // 50 in all
    expect([for (final q in [7, 6, 8, 9]) min('kuulamine', q)],
        [8, 7, 9, 11]); // 35 in all
    expect(min('lugemine', 1), 3);
  });
}
