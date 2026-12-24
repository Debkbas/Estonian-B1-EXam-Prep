/// Answers printed in Harno's own B1 materials (harno.ee, read 25 Dec 2026), so
/// that nobody has to type them in. The booklet holds a complete exam. The
/// single sample tasks are shorter: some questions were left out by Harno.
library;

class SampleKey {
  /// Number of the first question, as printed on the task.
  final int first;
  final List<String> answers;
  const SampleKey(this.first, this.answers);
}

const bookletId = 'asset-g1';

/// Whole sections of the booklet.
const bookletKeys = {
  'kuulamine': SampleKey(1, [
    ...['B', 'B', 'B', 'A', 'A', 'C', 'B'],
    ...['B', 'B', 'A', 'C', 'A', 'C'],
    'jaapanlane / jaapani / jaapani rahvusest',
    'lastele',
    'tantsima',
    'kolm / 3 / kolm last / 3 last',
    'kahe / 2 / kahe kuuga / 2 kuuga',
    'restoranis',
    'keeruline / raske',
    'muusikakoolis',
    ...['B', 'A', 'A', 'A', 'B', 'B', 'A', 'B', 'A'],
  ]),
  'lugemine': SampleKey(1, [
    ...['B', 'A', 'E', 'B', 'A', 'C', 'E', 'D', 'F'],
    ...['A', 'B', 'C', 'B', 'B', 'B'],
    ...['A', 'B', 'A', 'A', 'C', 'A', 'B', 'A', 'B', 'A'],
    ...['I', 'H', 'K', 'B', 'E', 'F', 'A', 'C'],
  ]),
};

const sampleKeys = {
  'asset-k1': SampleKey(1, ['B', 'B', 'A']),
  'asset-k2': SampleKey(8, ['B', 'A', 'B', 'C', 'B', 'C']),
  'asset-k3': SampleKey(14, [
    '18 / 18-aastaselt / 18 aastaselt / 18 aasta vanuselt',
    'Ajakirjanikuna / ajakirjanik',
    'Igav',
    'Vaiksed',
    'Ujumas',
    'Eesti',
    'Üheks / 1 / üheks aastaks / 1 aastaks',
    'Lund / talve',
  ]),
  'asset-k4': SampleKey(22, ['A', 'B', 'B', 'B', 'A', 'B', 'B', 'B', 'A']),
  'asset-l1': SampleKey(1, ['C', 'D', 'E', 'C', 'D', 'A', 'F', 'A', 'B']),
  'asset-l2': SampleKey(10, ['C', 'B']),
  'asset-l3':
      SampleKey(16, ['A', 'C', 'B', 'B', 'A', 'A', 'C', 'A', 'B', 'C']),
  'asset-l4': SampleKey(26, ['C', 'A', 'E', 'I', 'K', 'H', 'D', 'F']),
};

String _norm(String s) => s
    .trim()
    .toLowerCase()
    .replaceAll(',', '.')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'\.$'), '');

/// [key] may hold several accepted answers, separated by " / ".
bool answerFits(String given, String key) =>
    key.split(' / ').any((k) => _norm(k) == _norm(given));
