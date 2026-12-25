import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/seed_loader.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/srs.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RadaDb db;
  late VocabRepo vocab;
  final now = DateTime.now();

  setUp(() async {
    db = await seededDb();
    vocab = vocabOf(db);
  });
  tearDown(() => db.close());

  Future<GradedCard> answer(VocabItem c, Grade g, [DateTime? at]) =>
      vocab.grade(c, g, outcomes(c.srs, at ?? now)[g]!);

  test('day one: ten words from chapter 1 only', () async {
    final s = await vocab.session();
    expect(s, hasLength(10));
    expect({for (final c in s) c.chapterId}, {'kk-01'});
    expect(s.first.et, 'tere');
  });

  test('the daily limit counts words started today, not answers', () async {
    final s = await vocab.session();
    for (final c in s.take(4)) {
      await answer(c, Grade.easy);
    }
    final st = await vocab.stats();
    expect(st.fresh, 6);
    expect(st.learned, 4);
    expect(st.reviewedToday, 4);
  });

  test('finishing a chapter opens the next one', () async {
    await vocab.repo.setSetting('vocab_new_per_day', '30');
    await vocab.repo.setChapterDone('kk-01', true);
    final chapters = {for (final c in await vocab.session()) c.chapterId};
    expect(chapters, {'kk-01', 'kk-02', commonWords});
  });

  test('due cards come before new ones, even with new cards off', () async {
    final card = (await vocab.session()).first;
    await answer(card, Grade.easy, now.subtract(const Duration(days: 40)));
    await vocab.repo.setSetting('vocab_new_per_day', '0');
    expect((await vocab.session()).map((c) => c.id), [card.id]);
  });

  test('undo restores the card and forgets the answer', () async {
    final card = (await vocab.session()).first;
    final g = await answer(card, Grade.again);
    expect((await vocab.byId(card.id))!.fsrsState, 'learning');
    await vocab.undo(g);
    final back = (await vocab.byId(card.id))!;
    expect(back.srs.isNew, isTrue);
    expect(back.fsrsDue, isNull);
    expect(back.fsrsStep, isNull);
    expect((await vocab.stats()).reviewedToday, 0);
  });

  test('a relaunch never resets progress, edits or removals', () async {
    final s = await vocab.session();
    await answer(s[0], Grade.good);
    await vocab.save(existing: s[1], et: s[1].et, en: 'my own meaning');
    await vocab.setDeleted(s[2], true);
    final total = (await vocab.all()).length;
    await seedVocab(db);
    expect((await vocab.byId(s[0].id))!.fsrsState, 'learning');
    expect((await vocab.byId(s[1].id))!.en, 'my own meaning');
    expect((await vocab.all()).length, total);
  });

  test('the same correction is one card, first in line', () async {
    const c = Correction('Ma lähen kool', 'Ma lähen kooli', 'case');
    await vocab.addCorrection(c, verified: true);
    await vocab.addCorrection(c, verified: true);
    final s = await vocab.session();
    expect(s.first.prompt, 'Ma lähen kool');
    expect(s.where((x) => x.isCorrection), hasLength(1));
    await vocab.setDeleted(s.first, true);
    expect(await vocab.hasCorrection(c), isFalse);
    await vocab.addCorrection(c, verified: true); // can be added again
    expect(await vocab.hasCorrection(c), isTrue);
  });
}
