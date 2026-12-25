/// One mock of the whole exam: four parts in the official order, with a break
/// between parts whenever the learner wants one.
library;

import 'dart:convert';

import 'answer_keys.dart';
import 'mock_time.dart';

enum MockPart { writing, listening, reading, speaking }

const writingLimit = Duration(minutes: 35);

/// Whole percent, but never rounded up onto a line that was missed: 44.8 is
/// under 45.
int shownPct(double pct) {
  final n = pct.round();
  return (n == 60 || n == 45) && pct < n ? n - 1 : n;
}

/// The time for a whole section of [paper].
Duration sectionLimit(String paper, String section) {
  final n = paper == 'booklet'
      ? bookletKeys[section]!.answers.length
      : [
          for (final e in sampleKeys.entries)
            if (e.key.startsWith('asset-${section[0]}')) e.value.answers.length
        ].fold(0, (a, b) => a + b);
  return mockLimit(section, n);
}

class FullMock {
  /// Also the id of its row in the history.
  final String id;
  final DateTime startedAt;

  /// 'booklet' or 'samples': which official questions it uses.
  final String paper;

  /// Both texts of the writing part, with the tasks they answer.
  final List<({String task, String text})> writing;
  int? writingSeconds;

  /// Percent, once done.
  double? listening;
  double? reading;

  /// The speaking exam that belongs to this mock.
  String? speakingId;

  /// Parts left out, for example without a recording.
  final Set<MockPart> skipped;

  FullMock({
    required this.id,
    required this.startedAt,
    this.paper = 'booklet',
    List<({String task, String text})>? writing,
    this.writingSeconds,
    this.listening,
    this.reading,
    this.speakingId,
    Set<MockPart>? skipped,
  })  : writing = writing ?? [],
        skipped = skipped ?? {};

  bool done(MockPart p) => switch (p) {
        MockPart.writing => writingSeconds != null,
        MockPart.listening => listening != null,
        MockPart.reading => reading != null,
        MockPart.speaking => speakingId != null,
      };

  MockPart? get next => MockPart.values
      .where((p) => !done(p) && !skipped.contains(p))
      .firstOrNull;

  bool get finished => next == null;

  /// At least one part that gives a percentage.
  bool get listeningOrReading => listening != null || reading != null;

  /// All four parts really done.
  bool get complete => MockPart.values.every(done);

  String encode() => jsonEncode({
        // Older versions of Rada read this field from every row.
        'section': 'full',
        'paper': paper,
        'writing': [
          for (final w in writing) {'task': w.task, 'text': w.text}
        ],
        'writing_s': writingSeconds,
        'listening': listening,
        'reading': reading,
        'speaking': speakingId,
        'skipped': [for (final p in skipped) p.name],
      });

  static FullMock? decode(String id, DateTime startedAt, String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    if (m['section'] != 'full') return null;
    return FullMock(
      id: id,
      startedAt: startedAt,
      paper: m['paper'] as String? ?? 'booklet',
      writing: [
        for (final w in (m['writing'] as List? ?? const []))
          (task: w['task'] as String, text: w['text'] as String)
      ],
      writingSeconds: m['writing_s'] as int?,
      listening: (m['listening'] as num?)?.toDouble(),
      reading: (m['reading'] as num?)?.toDouble(),
      speakingId: m['speaking'] as String?,
      skipped: {
        for (final s in (m['skipped'] as List? ?? const []))
          MockPart.values.byName(s as String)
      },
    );
  }
}
