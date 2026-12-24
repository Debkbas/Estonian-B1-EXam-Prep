import '../../data/db.dart';
import '../../domain/answer_keys.dart';

/// One sheet of questions: a single sample task, or a whole section of the
/// booklet.
class MockTask {
  final ExamAsset sheet;
  final ExamAsset? audio;
  final SampleKey key;

  /// Where in the PDF the questions are, and where not to look.
  final (String en, String et)? hint;

  const MockTask({
    required this.sheet,
    required this.key,
    this.audio,
    this.hint,
  });

  /// Everything before the dot in "Kuulamine 1 · ülesanne".
  static String groupOf(ExamAsset a) => a.title.split('·').first.trim();

  static ExamAsset? audioFor(ExamAsset sheet, List<ExamAsset> all) => all
      .where((a) => a.kind == 'mp3' && groupOf(a) == groupOf(sheet))
      .firstOrNull;
}

const _booklet = 'booklet';
const _samples = 'samples';

/// The two official papers there are.
const mockPapers = [_booklet, _samples];

List<MockTask> sectionTasks(
    String paper, String section, List<ExamAsset> all) {
  if (paper == _booklet) {
    final listening = section == 'kuulamine';
    return [
      for (final a in all)
        if (a.id == bookletId)
          MockTask(
            sheet: a,
            audio: listening
                ? all.where((x) => x.id == 'asset-kt').firstOrNull
                : null,
            key: bookletKeys[section]!,
            hint: listening
                ? (
                    'Listening is on sheets 3 to 6 of the PDF. The answers are on sheets 1 and 2, so skip those.',
                    'Kuulamine on PDF-i lehtedel 3–6. Vastused on lehtedel 1 ja 2: ära vaata.'
                  )
                : (
                    'Reading is on sheets 7 and 8 of the PDF. The answers are on sheet 1, so skip it.',
                    'Lugemine on PDF-i lehtedel 7 ja 8. Vastused on lehel 1: ära vaata.'
                  ),
          ),
    ];
  }
  return [
    for (final a in all)
      if (a.kind == 'pdf' && a.section == section)
        if (sampleKeys[a.id] case final key?)
          MockTask(sheet: a, audio: MockTask.audioFor(a, all), key: key),
  ];
}
