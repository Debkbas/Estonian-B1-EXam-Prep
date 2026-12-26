import 'package:flutter_test/flutter_test.dart';
import 'package:rada/domain/writing_tasks.dart';

int words(String s) =>
    s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

void main() {
  test('sixteen of each, with phrases and a sample of the right length', () {
    for (final kind in WritingKind.values) {
      final tasks = writingTasks(kind);
      expect(tasks, hasLength(16));
      expect({for (final t in tasks) t.et}, hasLength(16));
      for (final t in tasks) {
        expect(kind.fits(words(t.sample)), isTrue,
            reason: '${words(t.sample)} words: ${t.et}');
        expect(t.phrases, hasLength(4), reason: t.et);
        expect(t.en, isNotEmpty);
        // Nobody's real number.
        for (final n in RegExp(r'\d{4} \d{4}').allMatches(t.sample)) {
          expect(n[0], '5555 1234');
        }
        expect(t.et, isNot(contains('\n')));
      }
    }
    expect(WritingKind.message.fits(39), isFalse);
    expect(WritingKind.message.fits(65), isTrue);
    expect(WritingKind.letter.fits(131), isFalse);
  });

  test('the first five kept their places, which unfinished mocks remember', () {
    expect(messageTasks[0].et, startsWith('Sa jääd homme tööle hiljaks'));
    expect(messageTasks[4].et, startsWith('Sa müüd oma vana jalgratast'));
    expect(letterTasks[0].et, startsWith('Kirjuta kiri sõbrale ja kutsu'));
    expect(letterTasks[4].et, startsWith('Kirjuta sõbrale oma uuest korterist'));
  });
}
