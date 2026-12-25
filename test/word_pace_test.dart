import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/domain/word_pace.dart';
import 'package:rada/services/sync_service.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 25, 18);

  group('the dates', () {
    test('today counts what is left of today', () {
      expect(allSeen(4, today: 4, perDay: 10, now: now), DateTime(2026, 12, 25));
      expect(allSeen(5, today: 4, perDay: 10, now: now), DateTime(2026, 12, 26));
      expect(allSeen(25, today: 5, perDay: 10, now: now), DateTime(2026, 12, 27));
      expect(allSeen(26, today: 5, perDay: 10, now: now), DateTime(2026, 12, 28));
    });

    test('no new words, no date', () {
      expect(allSeen(1, today: 0, perDay: 0, now: now), isNull);
      expect(allSeen(0, today: 0, perDay: 0, now: now), DateTime(2026, 12, 25));
    });

    test('over the clock change', () {
      expect(allSeen(1000, today: 0, perDay: 10, now: now), DateTime(2027, 4, 4));
    });
  });

  group('the exam', () {
    WordsLeft left(int a2, int b1) => WordsLeft(a2: a2, b1: b1, today: 0);
    final may = DateTime(2027, 5, 16); // 142 days, 112 for new words

    test('needed a day, keeping to it is enough', () {
      final need = neededPerDay(1121, now: now, exam: may)!;
      expect(need, 11);
      final last = allSeen(1121, today: 0, perDay: need, now: now)!;
      expect(last.isAfter(DateTime(2027, 4, 16)), isFalse);
      expect(allSeen(1121, today: 0, perDay: need - 1, now: now)!
          .isAfter(DateTime(2027, 4, 16)), isTrue);
    });

    test('on pace', () {
      final a = paceAdvice(left(500, 1120), perDay: 10, now: now, exam: may)!;
      expect((a.kind, a.use), (PaceKind.onPace, null));
    });

    test('a faster pace would do', () {
      final a = paceAdvice(left(500, 2240), perDay: 10, now: now, exam: may)!;
      expect((a.kind, a.need, a.use), (PaceKind.faster, 20, 20));
    });

    test('too many for B1: a pace for A2, if that one is sensible', () {
      final a = paceAdvice(left(2020, 4360), perDay: 10, now: now, exam: may)!;
      expect((a.kind, a.need, a.needA2, a.use), (PaceKind.tooMany, 39, 19, 19));
      expect(paceAdvice(left(1000, 4360), perDay: 10, now: now, exam: may)!.use,
          isNull);
      expect(paceAdvice(left(4000, 4360), perDay: 10, now: now, exam: may)!.use,
          isNull);
    });

    test('never fewer than the learner chose', () {
      final a = paceAdvice(left(2020, 4360), perDay: 25, now: now, exam: may)!;
      expect(a.use, isNull);
    });

    test('too close, over, or nothing left', () {
      PaceAdvice? on(DateTime exam, [int b1 = 9]) =>
          paceAdvice(left(1, b1), perDay: 10, now: now, exam: exam);
      expect(on(DateTime(2027, 1, 24))!.kind, PaceKind.tooLate);
      expect(on(DateTime(2027, 1, 25))!.kind, PaceKind.onPace);
      expect(on(DateTime(2026, 12, 25))!.kind, PaceKind.tooLate);
      expect(on(DateTime(2026, 12, 24)), isNull);
      expect(on(may, 0), isNull);
    });
  });

  group('the deck', () {
    late RadaDb db;
    late VocabRepo vocab;
    setUp(() async {
      db = await seededDb();
      vocab = vocabOf(db);
    });
    tearDown(() => db.close());

    test('what is left goes down with every new word', () async {
      final at = DateTime.now();
      final before = (await vocab.stats()).left;
      expect(before.b1, 4360);
      expect(before.today, 10);
      expect(before.a2, inInclusiveRange(1647 + 150, 2020));
      final card = (await vocab.session()).first;
      await vocab.grade(card, Grade.good, outcomes(card.srs, at)[Grade.good]!);
      final after = (await vocab.stats()).left;
      expect((after.a2, after.b1, after.today),
          (before.a2 - 1, before.b1 - 1, 9));
    });

    test('a removed word, or one with an own card, is not counted', () async {
      final cards = await vocab.all();
      await vocab.setDeleted(cards.firstWhere((c) => c.et == 'arbuus'), true);
      expect((await vocab.stats()).left.b1, 4359);
      await vocab.save(et: 'Ometi', en: 'yet');
      expect((await vocab.stats()).left.b1, 4359);
    });

    test('a word asked for comes next, once, also with its forms and sentence',
        () async {
      final ometi =
          VocabRepo.cardFor(' Ometi ', await vocab.all())!;
      expect(ometi.isWaiting, isTrue);
      await vocab.save(et: 'kassikuld', en: 'pyrite');
      await vocab.learnNext(ometi);
      final s = await vocab.session();
      expect([for (final c in s.take(2)) c.et], ['ometi', 'kassikuld']);
      expect(s, hasLength(10));
      expect(s.first.exampleEt, isNotEmpty);
      expect((await vocab.all()).where((c) => c.et == 'ometi'), hasLength(1));
      expect((await vocab.byId(ometi.id))!.isWaiting, isFalse);
    });

    test('asked for in this order, and before its chapter is open', () async {
      final all = await vocab.all();
      final far = all.lastWhere((c) => c.chapterId!.startsWith('kt'));
      final ometi = VocabRepo.cardFor('ometi', all)!;
      final at = DateTime.now();
      await vocab.learnNext(far, now: at);
      await vocab.learnNext(ometi, now: at.add(const Duration(seconds: 2)));
      expect([for (final c in (await vocab.session()).take(2)) c.id],
          [far.id, ometi.id]);
    });

    test('asking syncs to the other device', () async {
      final remote = FakeRemote();
      final other = await seededDb();
      addTearDown(other.close);
      await vocab.learnNext(VocabRepo.cardFor('ometi', await vocab.all())!);
      await SyncService(remote, db, deviceId: 'macos').syncNow();
      await SyncService(remote, other, deviceId: 'android').syncNow();
      expect((await vocabOf(other).session()).first.et, 'ometi');
    });

    test('a card that was answered is no longer waiting or next', () async {
      final at = DateTime.now();
      await vocab.learnNext(VocabRepo.cardFor('ometi', await vocab.all())!);
      final card = (await vocab.session()).first;
      await vocab.grade(card, Grade.good, outcomes(card.srs, at)[Grade.good]!);
      final after = (await vocab.byId(card.id))!;
      expect((after.isNext, after.isWaiting), (false, false));
    });
  });
}
