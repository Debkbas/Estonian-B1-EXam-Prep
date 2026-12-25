import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/catch_up.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/srs.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the rules', () {
    test('a portion fits the learner', () {
      expect(dailyPortion(perDay: 10, usual: []), 50);
      expect(dailyPortion(perDay: 20, usual: [30, 40]), 100);
      expect(dailyPortion(perDay: 0, usual: [120, 90, 110]), 110);
      // One huge day does not count as usual.
      expect(dailyPortion(perDay: 10, usual: [30, 35, 358]), 50);
    });

    test('a little more than a portion is no pile', () {
      expect(isPile(75, 50), isFalse);
      expect(isPile(76, 50), isTrue);
    });

    test('days', () {
      expect(daysToCatchUp(0, 50, []), 1);
      expect(daysToCatchUp(65, 50, []), 1);
      expect(daysToCatchUp(66, 50, []), 2);
      expect(daysToCatchUp(10, 50, [60]), 2);
      expect(daysToCatchUp(5000, 50, []), maxCatchUpDays);
    });

    test('checks fill up one day after another', () {
      final now = DateTime(2027, 3, 1, 23, 30); // the clocks change on 28 March
      final planned = <DateTime>[];
      for (var i = 0; i < 100; i++) {
        planned.add(checkDay(planned, now));
      }
      expect(planned.first, DateTime(2027, 3, 22));
      expect(planned.last, DateTime(2027, 3, 28));
      expect(planned.where((d) => d == DateTime(2027, 3, 28)), hasLength(10));
    });
  });

  group('after a break', () {
    late RadaDb db;
    late VocabRepo vocab;
    final now = DateTime.now();
    final noon = DateTime(now.year, now.month, now.day, 12);

    setUp(() async {
      db = await seededDb();
      vocab = vocabOf(db);
    });
    tearDown(() => db.close());

    Future<List<VocabItem>> pile(int n) => afterBreak(vocab, n, noon);

    Future<void> answer(Iterable<VocabItem> cards, DateTime at,
        [Grade g = Grade.good]) async {
      for (final c in cards) {
        await vocab.grade(c, g, outcomes(c.srs, at)[g]!);
      }
    }

    test('up to one and a half portions nothing changes', () async {
      await pile(75);
      final st = await vocab.stats(now: noon);
      expect((st.due, st.fresh, st.catchUp), (75, 10, null));
    });

    test('a portion a day, shakiest first, no new words', () async {
      final cards = await pile(300);
      final st = await vocab.stats(now: noon);
      expect((st.due, st.fresh, st.waiting), (50, 0, 50));
      expect(st.catchUp!.later, 250);
      expect(st.catchUp!.portion, 50);
      expect(st.left.today, 0);
      final s = await vocab.session(now: noon);
      expect(s.map((c) => c.id), cards.reversed.take(50).map((c) => c.id));
      expect(await vocab.session(now: noon, everything: true), hasLength(300));
    });

    test('the portion holds during the day', () async {
      await pile(300);
      final s = await vocab.session(now: noon);
      await answer(s.take(20), noon);
      expect((await vocab.stats(now: noon)).due, 30);
      await answer(s.skip(20), noon);
      final st = await vocab.stats(now: noon);
      expect((st.due, st.waiting, st.catchUp!.later), (0, 0, 250));
      // The next day brings the next ones.
      expect((await vocab.stats(now: addDays(noon, 1))).due, 50);
    });

    test('forgotten words of today stay, beyond the portion', () async {
      await pile(300);
      final s = await vocab.session(now: noon);
      await answer(s, noon, Grade.again);
      final soon = noon.add(const Duration(minutes: 20));
      final st = await vocab.stats(now: soon);
      expect((st.due, st.catchUp!.later), (50, 250));
    });

    test('everything at once: caught up, new words tomorrow', () async {
      await pile(200);
      await answer(await vocab.session(now: noon, everything: true), noon);
      final st = await vocab.stats(now: noon);
      expect((st.waiting, st.catchUp!.later, st.catchUp!.days), (0, 0, 1));
      expect((await vocab.stats(now: addDays(noon, 1))).fresh, 10);
    });

    test('new words begun today do not tip a normal day over', () async {
      await pile(70);
      final s = await vocab.session(now: noon);
      expect(s, hasLength(80));
      await answer(s.skip(70), noon, Grade.again);
      final soon = noon.add(const Duration(minutes: 20));
      final st = await vocab.stats(now: soon);
      expect((st.due, st.catchUp), (80, null));
    });

    test('the number of days is about right', () async {
      for (final n in [200, 400]) {
        await pile(n);
        final told = (await vocab.stats(now: noon)).catchUp!.days;
        var day = 0;
        while (true) {
          final at = addDays(noon, day).add(const Duration(hours: 12));
          if ((await vocab.stats(now: at)).catchUp == null) break;
          final s = await vocab.session(now: at);
          // One in seven forgotten, then learnt again on the spot.
          for (final (i, c) in s.indexed) {
            final g = i % 7 == 0 ? Grade.again : Grade.good;
            final next = outcomes(c.srs, at)[g]!;
            await vocab.grade(c, g, next);
            if (!next.isKnown) {
              final again = (await vocab.byId(c.id))!;
              await vocab.grade(
                  again,
                  Grade.good,
                  outcomes(again.srs,
                      at.add(const Duration(minutes: 11)))[Grade.good]!);
            }
          }
          day++;
        }
        // ignore: avoid_print
        print('$n words: told $told, took $day');
        expect((told - day).abs(), lessThanOrEqualTo(2), reason: '$n words');
      }
    });
  });
}
