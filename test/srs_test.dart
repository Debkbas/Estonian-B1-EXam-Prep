import 'package:flutter_test/flutter_test.dart';
import 'package:rada/domain/srs.dart';

void main() {
  final now = DateTime(2026, 12, 24, 9);

  test('a new card answered Good twice graduates to day spacing', () {
    final first = outcomes(const SrsState(), now)[Grade.good]!;
    expect(first.state, 'learning');
    expect(first.due!.difference(now), const Duration(minutes: 10));

    final at = now.add(const Duration(minutes: 10));
    final second = outcomes(first, at)[Grade.good]!;
    expect(second.isKnown, isTrue);
    expect(second.due!.difference(at).inDays, greaterThanOrEqualTo(1));
  });

  test('better answers never come back sooner', () {
    final s = SrsState(
        state: 'review',
        stability: 20,
        difficulty: 5,
        due: now,
        lastReview: now.subtract(const Duration(days: 20)));
    final o = outcomes(s, now);
    expect(o[Grade.again]!.state, 'relearning');
    expect(o[Grade.hard]!.stability, lessThan(o[Grade.good]!.stability));
    expect(o[Grade.good]!.stability, lessThan(o[Grade.easy]!.stability));
    expect(o[Grade.again]!.stability, lessThan(20));
  });

  test('a card due tonight is due all day; tomorrow is not', () {
    SrsState due(DateTime d, [String state = 'review']) =>
        SrsState(state: state, stability: 3, difficulty: 5, due: d);
    expect(isDue(due(DateTime(2026, 12, 24, 23)), now), isTrue);
    expect(isDue(due(DateTime(2026, 12, 25)), now), isFalse);
    expect(isDue(due(DateTime(2026, 12, 24, 9, 5), 'learning'), now), isFalse);
    expect(isDue(const SrsState(), now), isFalse);
  });

  test('interval labels', () {
    String at(Duration d) => intervalLabel(now, now.add(d));
    expect(at(const Duration(minutes: 1)), '1 min');
    expect(at(const Duration(minutes: 10)), '10 min');
    expect(at(const Duration(days: 3)), '3 d');
    expect(at(const Duration(days: 61)), '2 mo');
    expect(at(const Duration(days: 511)), '1.4 y');
  });
}
