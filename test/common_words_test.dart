import 'package:drift/drift.dart' show Value;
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

  test('common words: the whole official list, once each, with a sentence', () {
    expect(common.where((c) => c.chapterId == 'yl-a2'), hasLength(1647));
    expect(common.where((c) => c.chapterId == 'yl-b1'), hasLength(2340));
    // A2 first: the file's order is the order of learning.
    expect([for (final c in common) c.chapterId].lastIndexOf('yl-a2'), 1646);
    expect(commonWords, {for (final c in common) c.chapterId});
    final all = [...starter, ...common];
    expect({for (final c in all) c.id}, hasLength(all.length));
    expect({for (final c in all) c.et.toLowerCase()}.length,
        {for (final c in starter) c.et.toLowerCase()}.length + common.length);
    expect({for (final c in common) c.exampleEt}, hasLength(common.length));
    final deck = {for (final c in all) c.et.toLowerCase()};
    for (final line in seedFile('levels.txt').split('\n')) {
      final w = line.trim();
      if (w.isEmpty || w.startsWith('#') || w.startsWith('= ')) continue;
      expect(deck, contains(w.toLowerCase()));
    }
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
      final first = s.indexWhere((c) => commonWords.contains(c.chapterId));
      expect(first, greaterThan(9));
      expect(s.take(first).every((c) => c.chapterId == 'kk-01'), isTrue);
      expect([for (final c in s.skip(first)) c.et],
          [for (final c in common.take(30 - first)) c.et]);
    });

    test('B1 words come once those up to A2 are used up', () async {
      await vocab.repo.setSetting('vocab_new_per_day', '3');
      await (db.update(db.vocabItems)..where((v) => v.chapterId.isNotValue('yl-b1')))
          .write(const VocabItemsCompanion(deleted: Value(true)));
      expect([for (final c in await vocab.session()) c.et],
          [for (final c in common.skip(1647).take(3)) c.et]);
    });

    test('an update adds the new words and leaves the old ones alone',
        () async {
      // As an install of 0.12: no B1 words, one card edited, one removed.
      await (db.delete(db.vocabItems)..where((v) => v.chapterId.equals('yl-b1')))
          .go();
      final cards = await vocab.all();
      final edited = cards.firstWhere((c) => c.et == 'andma');
      await vocab.save(existing: edited, et: 'andma', en: 'my own meaning');
      final gone = cards.firstWhere((c) => c.et == 'kivi');
      await vocab.setDeleted(gone, true);
      await seedVocab(db);
      final after = await vocab.all();
      expect(after, hasLength(starter.length + common.length - 1));
      expect(after.firstWhere((c) => c.id == edited.id).en, 'my own meaning');
      expect(after.where((c) => c.id == gone.id), isEmpty);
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
