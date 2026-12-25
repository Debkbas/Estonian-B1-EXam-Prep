import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/progress_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/progress.dart';
import 'package:rada/domain/srs.dart';

import 'support/helpers.dart';

void main() {
  final now = DateTime(2026, 12, 25, 9); // a Friday

  test('weeks start on Monday, also across the clock change', () {
    final w = lastWeeks(12, now);
    expect(w.last, DateTime(2026, 12, 21));
    expect(w.first, DateTime(2026, 10, 5));
    expect(w.every((d) => d.weekday == 1 && d.hour == 0), isTrue);
    expect(weekOf(DateTime(2026, 10, 25, 23, 59), w), 2);
    expect(weekOf(DateTime(2026, 10, 26), w), 3);
    expect(weekOf(DateTime(2026, 10, 4, 23), w), isNull);
    expect(weekOf(now, w), 11);
    expect(weekOf(DateTime(2026, 12, 28), w), isNull);
  });

  test('running totals include what came before', () {
    final w = lastWeeks(3, now);
    expect(
        runningTotal([
          (at: DateTime(2026, 1, 1), change: 5),
          (at: DateTime(2026, 12, 15), change: 2),
          (at: now, change: -1),
        ], w),
        [5, 7, 6]);
  });

  test('clarity: weekly mean with gaps, and a change only with enough', () {
    final w = lastWeeks(3, now);
    expect(
        weeklyMean([
          (at: DateTime(2026, 12, 8), score: 50),
          (at: DateTime(2026, 12, 9), score: 100),
          (at: now, score: 80),
        ], w),
        [75, null, 80]);
    List<({DateTime at, double score})> some(int n, int ago, double s) => [
          for (var i = 0; i < n; i++)
            (at: now.subtract(Duration(days: ago)), score: s)
        ];
    expect(clarityChange([...some(10, 1, 90), ...some(9, 40, 70)], now), isNull);
    final c = clarityChange([...some(10, 1, 90), ...some(10, 40, 70)], now)!;
    expect((c.now, c.before), (90, 70));
  });

  test('duration', () {
    expect([45, 60, 185].map(duration), ['45 min', '1 h', '3 h 05']);
  });

  test('the word history ends where the deck stands', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final db = await seededDb();
    addTearDown(db.close);
    final vocab = VocabRepo(Repo(db));
    final ids = [for (final v in (await vocab.all()).take(6)) v.id];
    final start = DateTime(2026, 7, 1, 8);
    for (final (n, id) in ids.indexed) {
      var at = start.add(Duration(days: n));
      for (var i = 0; i < 8; i++) {
        final card = (await vocab.byId(id))!;
        final grade = n == 5 && i == 4 ? Grade.again : Grade.good;
        final next = outcomes(card.srs, at)[grade]!;
        await vocab.grade(card, grade, next);
        at = next.due!;
        if (at.isAfter(now)) break;
      }
    }
    final d = await ProgressRepo(Repo(db)).load();
    expect(d.wordsKnown, greaterThan(3));
    expect(d.words.fold(0, (a, x) => a + x.change), d.wordsKnown);
    expect(d.words.any((x) => x.change < 0), isTrue, reason: 'forgotten');

    // A deleted card is not something you know.
    await (db.update(db.vocabItems)..where((v) => v.id.equals(ids.first)))
        .write(const VocabItemsCompanion(deleted: Value(true)));
    final after = await ProgressRepo(Repo(db)).load();
    expect(after.words.fold(0, (a, x) => a + x.change), after.wordsKnown);
  });
}
