import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/progress_repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/catch_up.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/services/sync_service.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RadaDb db;
  late VocabRepo vocab;
  final now = DateTime.now();
  final noon = DateTime(now.year, now.month, now.day, 12);

  setUp(() async {
    db = await seededDb();
    vocab = vocabOf(db);
  });
  tearDown(() => db.close());

  Future<VocabItem> fresh(VocabItem c) async => (await vocab.byId(c.id))!;

  test('a known word takes no place, moves the dates, is not mastered',
      () async {
    final before = await vocab.stats(now: noon);
    final word = (await vocab.session(now: noon)).first;
    await vocab.claim(word, now: noon);
    final st = await vocab.stats(now: noon);
    expect(st.fresh, 10);
    expect(st.left.b1, before.left.b1 - 1);
    expect(st.left.a2, before.left.a2 - 1);
    expect(st.claimed, 1);
    expect(st.unchecked, before.unchecked - 1);
    expect(st.mastered, 0);
    expect(st.official, 0);
    expect(st.reviewedToday, 0);
    expect(st.catchUp, isNull);
    expect((await vocab.session(now: noon)).map((c) => c.id),
        isNot(contains(word.id)));
  });

  test('one right answer weeks later makes it mastered, a wrong one does not',
      () async {
    final [a, b, ...] = await vocab.session(now: noon);
    for (final (word, grade, mastered) in [
      (a, Grade.good, true),
      (b, Grade.again, false)
    ]) {
      await vocab.claim(word, now: noon);
      final c = await fresh(word);
      expect(c.srs.isClaimed, isTrue);
      final day = addDays(noon, checkAfterDays);
      expect(isDue(c.srs, addDays(day, -1)), isFalse);
      expect(isDue(c.srs, day), isTrue);
      await vocab.grade(c, grade, outcomes(c.srs, day)[grade]!);
      final after = await fresh(word);
      expect(VocabRepo.isMastered(after), mastered, reason: grade.name);
      expect(after.srs.isClaimed, isFalse);
      // The check is no new word either.
      expect((await vocab.stats(now: day)).fresh, 10);
    }
    final p = await ProgressRepo(vocab.repo).load();
    expect(p.wordsKnown, 1);
    expect(p.words.fold(0, (n, w) => n + w.change), 1);
  });

  test('a hard right answer is enough as well', () {
    final s = SrsState.claimed(noon, addDays(noon, 21));
    final next = outcomes(s, addDays(noon, 21))[Grade.hard]!;
    expect(next.stability, greaterThan(21));
  });

  test('undo, and changing your mind later', () async {
    final word = (await vocab.session(now: noon)).first;
    await vocab.undo(await vocab.claim(word, now: noon));
    var c = await fresh(word);
    expect(c.srs.isNew, isTrue);
    expect((await vocab.stats(now: noon)).claimed, 0);

    await vocab.claim(c, now: noon.add(const Duration(minutes: 1)));
    await vocab.learnAfterAll(await fresh(word));
    c = await fresh(word);
    expect(c.srs.isNew, isTrue);
    expect(c.isNext, isTrue);
    expect((await vocab.session(now: noon)).first.id, word.id);
    // Learnt from here on like any other new word.
    final later = noon.add(const Duration(minutes: 2));
    await vocab.grade(c, Grade.good, outcomes(c.srs, later)[Grade.good]!);
    expect((await vocab.stats(now: later)).fresh, 9);
  });

  test('the quick check goes on where it stopped', () async {
    final all = await vocab.unchecked();
    expect(all.first.et, 'tere');
    await vocab.claim(all[0]);
    await vocab.mark(all[1], learnSource);
    await vocab.learnNext(all[2]);
    final rest = await vocab.unchecked();
    expect(rest.first.id, all[3].id);
    expect(rest, hasLength(all.length - 3));
    // One to learn keeps its place; it is not asked for.
    final s = await vocab.session();
    expect(s.take(2).map((c) => c.id), [all[2].id, all[1].id]);
  });

  test('many known words come back spread out', () async {
    final words = (await vocab.unchecked()).take(40);
    for (final w in words) {
      await vocab.claim(w, now: noon);
    }
    final days = <int, int>{};
    for (final c in await vocab.all()) {
      if (!c.srs.isClaimed) continue;
      final d = daysBetween(noon, c.fsrsDue!);
      days[d] = (days[d] ?? 0) + 1;
    }
    expect(days, {21: 15, 22: 15, 23: 10});
  });

  test('known words reach the other device', () async {
    final server = FakeRemote();
    final word = (await vocab.session(now: noon)).first;
    await vocab.claim(word, now: noon);
    await SyncService(server, db, deviceId: 'mac').syncNow();
    final other = await seededDb();
    addTearDown(other.close);
    await SyncService(server, other, deviceId: 'phone').syncNow();
    final st = await vocabOf(other).stats(now: noon);
    expect(st.claimed, 1);
    expect(st.fresh, 10);
  });
}
