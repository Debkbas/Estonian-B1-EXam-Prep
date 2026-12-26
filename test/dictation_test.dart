import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/dictation_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/dictation.dart';
import 'package:rada/domain/l10n.dart';

import 'support/helpers.dart';

/// Missed letters in brackets.
String marks(String target, String typed) => [
      for (final p in checkDictation(target, typed).pieces)
        p.ok ? p.text : '[${p.text}]'
    ].join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('capitals, commas and spaces do not count, letters do', () {
    expect(checkDictation('Tere! Kuidas läheb?', ' tere  kuidas läheb').right,
        isTrue);
    expect(checkDictation('Ma arvan, et jah.', 'ma arvan et jah').right, isTrue);
    expect(checkDictation('läheb', 'laheb').right, isFalse);
    expect(checkDictation('läheb', '').right, isFalse);
    expect(checkDictation('kohv', 'kohvi').right, isFalse);
  });

  test('marks exactly the missed letters', () {
    expect(marks('õhtu', 'öhtu'), '[õ]htu');
    expect(marks('lähedal', 'lahedal'), 'l[ä]hedal');
    expect(marks('kool', 'koll'), 'ko[o]l');
    expect(marks('maja', ''), '[maja]');
    expect(marks('Ma lähen koju.', 'ma lähen kojju'), 'ma lähen koju');
    expect(marks('Ma lähen koju.', 'ma koju'), 'ma[ lähen] koju');
    // A missing word does not spoil the ones after it.
    expect(marks('see on hea raamat', 'see hea raamat'), 'see[ on] hea raamat');
  });

  test('says what was mixed up', () {
    String? tip(String a, String b) => checkDictation(a, b).tip(const L10n('en'));
    expect(tip('õhtu', 'öhtu'), 'Listen again: õ, not ö');
    expect(tip('kapp', 'kap'), 'Listen again: pp, not p');
    expect(tip('koju', 'kojju'), 'Listen again: j, not jj');
    expect(tip('sina', 'siina'), 'Listen again: i, not ii');
    expect(tip('raamat', 'ramat'), 'Listen again: aa, not a');
    expect(tip('maja', 'kala'), isNull);
    expect(tip('maja', ''), isNull);
    expect(tip('maja', 'maja'), isNull);
  });

  test('only short sentences without numbers', () {
    expect(dictatable('Ma lähen koju.'), isTrue);
    expect(dictatable('Tere!'), isFalse);
    expect(dictatable('Buss tuleb kell 5.'), isFalse);
    expect(dictatable('Üks kaks kolm neli viis kuus seitse kaheksa.'), isFalse);
    expect(dictatable(null), isFalse);
  });

  test('word and sentence take turns after a right answer', () {
    final now = DateTime(2026, 12, 26, 20);
    final a = afterDictation(0, false, true, now);
    expect((a.step, a.sentence, a.due), (1, true, DateTime(2026, 12, 27)));
    final b = afterDictation(a.step, a.sentence, false, now);
    expect((b.step, b.sentence, b.due), (0, true, DateTime(2026, 12, 27)));
    expect(afterDictation(1, true, true, now).due, DateTime(2026, 12, 29));
  });

  group('with the deck', () {
    late RadaDb db;
    late DictationRepo repo;
    setUp(() async {
      db = await seededDb();
      repo = DictationRepo(Repo(db));
    });
    tearDown(() => db.close());

    test('takes met words, some as sentences, and brings them back', () async {
      expect(await repo.today(), isEmpty);
      final met = await afterBreak(vocabOf(db), 20);
      final first = await repo.today();
      expect(first, hasLength(DictationRepo.perSitting));
      expect({for (final c in met) c.id},
          containsAll([for (final x in first) x.card.id]));
      expect(first.where((x) => x.sentence).length, inInclusiveRange(1, 3));
      for (final x in first.where((x) => x.sentence)) {
        expect(x.text, x.card.exampleEt);
      }
      await repo.answer(first[0], true);
      await repo.answer(first[1], false);
      final then = [for (final x in await repo.today()) x.card.id];
      expect(then, isNot(contains(first[0].card.id)));
      expect(then, isNot(contains(first[1].card.id)));
      final later = await repo.today(
          now: DateTime.now().add(const Duration(days: 2)));
      expect({for (final x in later.take(2)) x.card.id},
          {first[0].card.id, first[1].card.id});
      final a = later.firstWhere((x) => x.card.id == first[0].card.id);
      expect(a.sentence,
          !first[0].sentence && dictatable(first[0].card.exampleEt));
      expect(await db.select(db.practiceSessions).get(), hasLength(2));
    });

    test('leaves out corrections, numbers and long texts', () async {
      Future<void> add(String id, String et, {String? prompt}) =>
          db.into(db.vocabItems).insert(VocabItemsCompanion.insert(
              id: id,
              et: et,
              en: 'x',
              source: const Value('own'),
              prompt: Value(prompt),
              fsrsState: const Value('review'),
              fsrsStability: const Value(5),
              fsrsDue: Value(DateTime.now()),
              fsrsLastReview: Value(DateTime.now())));
      await add('a', 'Mul on kaks koera.', prompt: 'Mul on kaks koer.');
      await add('b', 'kell 5');
      await add('c', 'üks kaks kolm neli viis kuus seitse kaheksa üheksa');
      await add('d', 'e-kiri');
      await add('e', 'tule siia');
      expect({for (final x in await repo.today()) x.card.id}, {'d', 'e'});
    });
  });
}
