import 'package:flutter_test/flutter_test.dart';
import 'package:rada/domain/readiness.dart';

Readiness r(List<({String section, double pct})> mocks) => readiness(
    chaptersDone: 29,
    chaptersTotal: 29,
    wordsMastered: 4338,
    wordsTotal: 4338,
    mocks: mocks);

void main() {
  test('finishing the course is not a pass prediction', () {
    expect(r([]).mockPct, isNull);
    expect(r([]).chapters, 1);
  });

  test('averages the last two per section, then across sections', () {
    final x = r([
      (section: 'kuulamine', pct: 80),
      (section: 'kuulamine', pct: 60),
      (section: 'lugemine', pct: 40),
      (section: 'kuulamine', pct: 0), // older: ignored
    ]);
    expect(x.mockPct, 55);
    expect(x.weakestPct, 40);
    expect(x.bothSectionsTested, isTrue);
  });
}
