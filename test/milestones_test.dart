import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/milestones.dart';
import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/domain/srs.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  DateTime d(int day) => DateTime(2026, 12, day);

  test('a missed day counts only if the streak went on', () {
    expect(firstSurvivedMiss({d(1): 25, d(2): 25}, 25), isNull);
    expect(firstSurvivedMiss({d(1): 25, d(3): 25}, 25), d(3));
    // Tuesday to Friday: two misses in one week break it.
    expect(firstSurvivedMiss({d(1): 25, d(4): 25}, 25), isNull);
    expect(firstSurvivedMiss({d(1): 25, d(2): 10, d(3): 25}, 25), d(3));
  });

  test('the postcard is about this week only on Sunday', () {
    expect(postcardMonday(DateTime(2026, 12, 20, 9)), d(14)); // Sunday
    expect(postcardMonday(DateTime(2026, 12, 21, 9)), d(14)); // Monday
    expect(postcardMonday(DateTime(2026, 12, 26, 9)), d(14)); // Saturday
    expect(postcardMonday(DateTime(2027, 3, 29)), DateTime(2027, 3, 22));
  });

  test('postcard numbers, dates and sentence', () {
    final p = postcard(
      now: DateTime(2027, 1, 3, 20),
      minutesByDay: {
        d(27): 90, // the week before
        for (var i = 28; i <= 31; i++) d(i): 25,
        DateTime(2027, 1, 1): 25,
        DateTime(2027, 1, 3): 10,
      },
      goal: 25,
      newWords: [
        (et: 'Tere!', en: 'Hi!'),
        (et: 'Ma elan Tallinnas.', en: 'I live in Tallinn.'),
        (et: null, en: null),
      ],
    )!;
    expect(p.week, 53);
    expect(p.dates, '28.12.–3.1.2027');
    expect(p.minutes, 135);
    expect(p.streak, 6);
    expect(p.newWords, 3);
    expect(p.et, 'Ma elan Tallinnas.');
  });

  test('no postcard for an empty week', () {
    expect(
        postcard(now: d(20), minutesByDay: {}, goal: 25, newWords: const []),
        isNull);
  });

  group('from the database', () {
    late RadaDb db;
    late Repo repo;
    setUp(() async {
      db = await seededDb();
      repo = Repo(db);
    });
    tearDown(() => db.close());

    var n = 0;
    Future<void> study(DateTime day, int minutes) =>
        db.into(db.activityLog).insert(ActivityLogCompanion.insert(
            id: 'a${n++}', date: day, minutes: minutes, kind: 'course'));

    ExamRecord exam(String id, DateTime at, ExamPart reached) => ExamRecord(
          id: id,
          startedAt: at,
          taskIds: ['a', 'b', 'c'],
          title: 't',
          typed: true,
          dialogue: true,
          task1Seconds: 1,
          task2Seconds: 1,
          turns: [ExamTurn(reached, ExamVoice.you, text: 'Jah')],
        );

    test('nothing at the start', () async {
      expect(await repo.milestones(25), isEmpty);
      expect(await repo.weekPostcard(25), isNull);
    });

    test('five replies make a conversation, four do not', () async {
      Future<void> reply() =>
          repo.logActivity(1, 'speech', detail: {'mode': 'converse'});
      await repo.logActivity(9, 'speech', detail: {'mode': 'pronounce'});
      for (var i = 0; i < 4; i++) {
        await reply();
      }
      expect(await repo.milestones(25), isEmpty);
      await reply();
      expect((await repo.milestones(25)).keys, [Milestone.conversation]);
    });

    test('an exam stopped halfway does not count; the first full one does',
        () async {
      await repo.saveSpeakingExam(exam('1', d(1), ExamPart.discussion));
      expect(await repo.milestones(25), isEmpty);
      await repo.saveSpeakingExam(exam('2', d(2), ExamPart.answer));
      await repo.saveSpeakingExam(exam('3', d(3), ExamPart.answer));
      expect((await repo.milestones(25))[Milestone.speakingExam], d(2));
    });

    test('a mock section counts from exactly 60%', () async {
      Future<void> mock(double pct) => repo.saveMockResult(
          section: 'lugemine',
          assetId: 'x',
          given: [],
          correct: [],
          pct: pct,
          durationS: 60);
      await mock(59.9);
      expect(await repo.milestones(25), isEmpty);
      await mock(60);
      expect((await repo.milestones(25)).keys, [Milestone.mockPassed]);
    });

    test('A2 needs every Keeleklikk chapter, and can be unticked', () async {
      final chapters = [
        for (final c in await db.select(db.chapters).get())
          if (c.id.startsWith('kk-')) c.id
      ];
      expect(chapters, hasLength(16));
      for (final c in chapters.skip(1)) {
        await repo.setChapterDone(c, true);
      }
      await repo.setChapterDone('kt-01', true);
      expect(await repo.milestones(25), isEmpty);
      await repo.setChapterDone(chapters.first, true);
      expect((await repo.milestones(25)).keys, [Milestone.a2]);
      await repo.setChapterDone(chapters.first, false);
      expect(await repo.milestones(25), isEmpty);
    });

    test('raising the goal does not take the missed-day milestone away',
        () async {
      await study(d(1), 25);
      await study(d(3), 25);
      expect(await repo.milestones(25), {Milestone.missedDay: d(3)});
      expect(await repo.milestones(60), {Milestone.missedDay: d(3)});
    });

    test('new words count in the week they were first seen', () async {
      final vocab = VocabRepo(repo);
      final cards = (await vocab.session()).take(3).toList();
      Future<GradedCard> see(VocabItem c, DateTime at) =>
          vocab.grade(c, Grade.easy, outcomes(c.srs, at)[Grade.easy]!);
      await see(cards[0], d(13)); // Sunday before
      await see(cards[1], DateTime(2026, 12, 20, 23, 30));
      await vocab.undo(await see(cards[2], d(15)));
      await see((await vocab.byId(cards[0].id))!, d(16)); // seen again
      final p = (await repo.weekPostcard(25, now: d(22)))!;
      expect(p.newWords, 1);
      expect(p.et, cards[1].exampleEt);
      expect(p.en, cards[1].exampleEn);
    });

    test('a correction card is not a new word', () async {
      await db.into(db.vocabItems).insert(VocabItemsCompanion.insert(
          id: 'fix', et: 'x', en: 'y', prompt: const Value('z')));
      await db.into(db.reviewLog).insert(ReviewLogCompanion.insert(
          id: 'r', vocabItemId: 'fix', reviewedAt: d(15), rating: 'good'));
      expect(await repo.weekPostcard(25, now: d(22)), isNull);
    });
  });
}
