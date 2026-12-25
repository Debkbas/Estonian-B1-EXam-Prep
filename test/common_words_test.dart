import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/seed_loader.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/official_words.dart';
import 'package:rada/domain/srs.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final common = parseVocabSeed(seedFile('common.tsv'));
  final starter = parseVocabSeed(seedFile('vocab.tsv'));
  final official = OfficialWords.parse(seedFile('levels.txt'));

  test('the official list has both levels, whatever the case', () {
    expect(official.upToA2, 1937);
    expect(official.upToB1, 4338);
    expect(official.contains('Andma '), isTrue);
    expect(official.contains('ID-kaart'), isTrue);
    expect(official.contains('blablabla'), isFalse);
  });

  test('common words: official ones up to A2, once each, with a sentence', () {
    expect(common, hasLength(1647));
    expect({for (final c in common) c.chapterId}, {commonWords});
    final all = [...starter, ...common];
    expect({for (final c in all) c.id}, hasLength(all.length));
    expect({for (final c in all) c.et.toLowerCase()}.length,
        {for (final c in starter) c.et.toLowerCase()}.length + common.length);
    expect({for (final c in common) c.exampleEt}, hasLength(common.length));
    for (final c in common) {
      expect(official.contains(c.et), isTrue, reason: c.et);
      expect([c.en, c.exampleEt, c.exampleEn], everyElement(isNotEmpty),
          reason: c.et);
      expect(c.exampleEt, matches(RegExp(r'^[A-ZÕÄÖÜŠŽ].*[.!?]$')));
    }
  });

  group('in the deck', () {
    late RadaDb db;
    late VocabRepo vocab;
    setUp(() async {
      db = await seededDb();
      vocab = vocabOf(db);
    });
    tearDown(() => db.close());

    test('fill the day once the chapter is used up, most frequent first',
        () async {
      await vocab.repo.setSetting('vocab_new_per_day', '30');
      final s = await vocab.session();
      expect(s, hasLength(30));
      final first = s.indexWhere((c) => c.chapterId == commonWords);
      expect(first, greaterThan(9));
      expect(s.take(first).every((c) => c.chapterId == 'kk-01'), isTrue);
      expect([for (final c in s.skip(first)) c.et],
          [for (final c in common.take(30 - first)) c.et]);
    });

    test('a word the learner added is not offered twice', () async {
      await vocab.repo.setSetting('vocab_new_per_day', '30');
      await vocab.save(et: 'Andma', en: 'to give');
      final s = await vocab.session();
      expect(s.first.et, 'Andma');
      expect(s.where((c) => c.et.toLowerCase() == 'andma'), hasLength(1));
    });

    test('mastered words count against the official list, each once', () async {
      await vocab.save(et: 'Andma', en: 'to give');
      await vocab.save(et: 'blablabla', en: 'nonsense');
      expect((await vocab.stats()).official, 0);
      for (final c in await vocab.all()) {
        if (!{'andma', 'blablabla', 'kivi'}.contains(c.et.toLowerCase())) continue;
        await vocab.grade(
            c,
            Grade.easy,
            SrsState(
                state: 'review',
                stability: 30,
                difficulty: 5,
                due: DateTime.now().add(const Duration(days: 30)),
                lastReview: DateTime.now()));
      }
      final st = await vocab.stats();
      expect(st.mastered, 4); // andma twice, kivi, the nonsense
      expect(st.official, 2);
    });
  });
}
