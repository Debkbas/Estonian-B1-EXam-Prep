/// Exam readiness (spec §8.3), kept as separate evidence rather than one
/// blended score: only mock results can be compared with the 60 % pass line.
/// A mix of chapters ticked and words learned would look like an exam
/// percentage without being one.
library;

const passPct = 60.0;
const lockoutPct = 45.0;

/// A word counts as mastered once FSRS expects it to hold for three weeks.
const masteredStabilityDays = 21.0;

class Readiness {
  final double chapters; // 0..1
  final double words; // 0..1
  final int wordsMastered;
  final int wordsTotal;

  /// Average of the latest result per auto-graded section, or null.
  final double? mockPct;

  /// Lowest section in that average.
  final double? weakestPct;

  /// Its name: 'kuulamine' or 'lugemine'.
  final String? weakestSection;

  /// Which of 'kuulamine' / 'lugemine' have a result.
  final Set<String> sectionsTested;

  const Readiness({
    required this.chapters,
    required this.words,
    required this.wordsMastered,
    required this.wordsTotal,
    this.mockPct,
    this.weakestPct,
    this.weakestSection,
    this.sectionsTested = const {},
  });

  bool get bothSectionsTested => sectionsTested.length >= 2;
}

/// [mocks] newest first. The last two attempts per section are averaged so a
/// single lucky or unlucky task does not decide the picture.
Readiness readiness({
  required int chaptersDone,
  required int chaptersTotal,
  required int wordsMastered,
  required int wordsTotal,
  required List<({String section, double pct})> mocks,
}) {
  final bySection = <String, List<double>>{};
  for (final m in mocks) {
    final list = bySection.putIfAbsent(m.section, () => []);
    if (list.length < 2) list.add(m.pct);
  }
  double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;
  final means = {for (final e in bySection.entries) e.key: mean(e.value)};
  final sections = means.values;
  final weakest = means.isEmpty
      ? null
      : means.entries.reduce((a, b) => a.value <= b.value ? a : b);

  return Readiness(
    chapters: chaptersTotal == 0 ? 0 : chaptersDone / chaptersTotal,
    words: wordsTotal == 0 ? 0 : wordsMastered / wordsTotal,
    wordsMastered: wordsMastered,
    wordsTotal: wordsTotal,
    mockPct: sections.isEmpty ? null : mean(sections),
    weakestPct: weakest?.value,
    weakestSection: weakest?.key,
    sectionsTested: bySection.keys.toSet(),
  );
}
