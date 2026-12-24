import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/answer_keys.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/exam_dates.dart';
import 'package:rada/domain/final_stretch.dart';
import 'package:rada/domain/full_mock.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/milestones.dart';
import 'package:rada/domain/readiness.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final march = examSessions.first;

  group('official dates', () {
    test('exams on Sundays, deadlines on the first, consultations between', () {
      for (final s in examSessions) {
        expect(s.date.weekday, DateTime.sunday, reason: '${s.date}');
        expect(s.deadline.day, 1);
        expect(s.consultation.weekday, DateTime.sunday);
        expect(s.consultationJohvi.weekday, DateTime.saturday);
        expect(s.consultationJohvi.isAfter(s.deadline), isTrue);
        expect(s.consultation.isBefore(s.date), isTrue);
      }
      expect(march.cities, contains('Pärnu'));
      expect(examSessions[1].cities, isNot(contains('Pärnu')));
      expect(march.consultationIn('Jõhvi'), DateTime(2027, 2, 13));
      expect(march.consultationIn(null), DateTime(2027, 2, 14));
    });

    test('registration: not yet, open, last days, closed, done', () {
      RegistrationStage at(DateTime now, {bool registered = false}) =>
          registrationStage(
              now: now,
              exam: march.date,
              deadline: march.deadline,
              registered: registered);
      expect(at(DateTime(2026, 12, 31, 23)), RegistrationStage.notYet);
      expect(at(DateTime(2027, 1, 1)), RegistrationStage.open);
      expect(at(DateTime(2027, 1, 24)), RegistrationStage.open);
      expect(at(DateTime(2027, 1, 25)), RegistrationStage.lastDays);
      expect(at(DateTime(2027, 2, 1, 23, 59)), RegistrationStage.lastDays);
      expect(at(DateTime(2027, 2, 2)), RegistrationStage.closed);
      expect(at(DateTime(2027, 2, 2), registered: true),
          RegistrationStage.done);
    });

    test('no deadline is claimed for a date that is not official', () {
      expect(deadlineFor(DateTime(2027, 3, 7, 10)), DateTime(2027, 2, 1));
      expect(deadlineFor(DateTime(2027, 6, 5)), isNull);
      expect(
          examReminders(const L10n('en'),
              now: DateTime(2027, 1, 2),
              exam: DateTime(2027, 6, 5),
              deadline: null,
              registered: false),
          isEmpty);
    });

    test('reminders stop once registered, and never lie in the past', () {
      List<String> days(DateTime now, bool registered) => [
            for (final r in examReminders(const L10n('en'),
                now: now,
                exam: march.date,
                deadline: march.deadline,
                registered: registered,
                consultation: march.consultation))
              shortDay(r.at)
          ];
      expect(days(DateTime(2026, 12, 25), false),
          ['1.1', '18.1', '29.1', '1.2', '13.2']);
      expect(days(DateTime(2027, 1, 20), false), ['29.1', '1.2', '13.2']);
      expect(days(DateTime(2027, 1, 20), true), ['13.2', '6.3']);
      expect(days(DateTime(2027, 3, 7), true), isEmpty);
    });
  });

  group('final 60 days', () {
    test('phases by days left', () {
      expect(stretchPhase(61), isNull);
      expect(stretchPhase(60), StretchPhase.everyPart);
      expect(stretchPhase(42), StretchPhase.fullMocks);
      expect(stretchPhase(14), StretchPhase.lastMock);
      expect(stretchPhase(7), StretchPhase.lastWeek);
      expect(stretchPhase(0), StretchPhase.examDay);
      expect(stretchPhase(-1), StretchPhase.after);
      expect(stretchPhase(-40), StretchPhase.after);
      expect(stretchPhase(-41), isNull);
      // 6 January for the March exam.
      expect(daysBetween(DateTime(2027, 1, 6), march.date), 60);
      for (final p in StretchPhase.values) {
        expect(
            stretchPhase(daysBetween(phaseStart(p, march.date), march.date)), p);
      }
    });

    test('advice needs both sections and follows 45 and 60', () {
      Advice of(double? listening, double? reading) => advice(readiness(
            chaptersDone: 0,
            chaptersTotal: 32,
            wordsMastered: 0,
            wordsTotal: 1,
            mocks: [
              if (listening != null) (section: 'kuulamine', pct: listening),
              if (reading != null) (section: 'lugemine', pct: reading),
            ],
          ));
      expect(of(null, null), Advice.unknown);
      expect(of(90, null), Advice.unknown);
      expect(of(40, 45), Advice.wait);
      expect(of(50, 60), Advice.close);
      expect(of(40, 90), Advice.close); // one part far behind
      expect(of(60, 60), Advice.go);
    });
  });

  group('answer keys', () {
    test('the booklet is a complete paper: 30 and 33 questions', () {
      expect(bookletKeys['kuulamine']!.answers, hasLength(30));
      expect(bookletKeys['lugemine']!.answers, hasLength(33));
    });

    test('sample tasks keep their printed numbers', () {
      int last(String id) =>
          sampleKeys[id]!.first + sampleKeys[id]!.answers.length - 1;
      expect(last('asset-k2'), 13);
      expect(last('asset-k3'), 21);
      expect(last('asset-k4'), 30);
      expect(last('asset-l1'), 9);
      expect(last('asset-l3'), 25);
      expect(last('asset-l4'), 33);
    });

    test('any accepted wording counts, spelling of numbers too', () {
      const key = '18 / 18-aastaselt / 18 aastaselt';
      expect(answerFits(' 18 ', key), isTrue);
      expect(answerFits('18  Aastaselt.', key), isTrue);
      expect(answerFits('19', key), isFalse);
      expect(answerFits('', key), isFalse);
      expect(answerFits('15,30', '15.30'), isTrue);
    });
  });

  group('saved', () {
    late RadaDb db;
    late Repo repo;
    setUp(() async {
      db = await seededDb();
      repo = Repo(db);
    });
    tearDown(() => db.close());

    test('an official date brings its own deadline and consultation', () async {
      await repo.setExamDate(DateTime(2027, 3, 7, 15), location: 'Jõhvi');
      final plan = (await repo.examPlan())!;
      expect(plan.registrationDeadline, DateTime(2027, 2, 1));
      expect(plan.consultationDate, DateTime(2027, 2, 13));
      expect(plan.registered, isFalse);
    });

    test('registered: kept for a later exam, taken back after a slip',
        () async {
      Future<bool> earned() async =>
          (await repo.milestones(25)).containsKey(Milestone.registered);
      expect(await earned(), isFalse);
      await repo.setExamDate(march.date, registered: true);
      expect(await earned(), isTrue);
      await repo.setExamDate(examSessions[1].date);
      expect(await earned(), isTrue);
      await repo.setExamDate(examSessions[1].date, registered: true);
      await repo.undoRegistered((await repo.examPlan())!);
      expect(await earned(), isFalse);
    });

    test('registered on another device shows here as well', () async {
      await db.into(db.examPlans).insert(ExamPlansCompanion.insert(
          id: 'exam-plan-1',
          examDate: march.date,
          registrationDeadline: march.deadline,
          registered: const Value(true)));
      expect((await repo.milestones(25)).keys, contains(Milestone.registered));
    });

    test('Harno answers are there, but your own key wins', () async {
      expect(await repo.answerKeyFor('asset-k2'),
          ['B', 'A', 'B', 'C', 'B', 'C']);
      await repo.saveAnswerKey('asset-k2', ['A']);
      expect(await repo.answerKeyFor('asset-k2'), ['A']);
    });

    test('a full mock survives saving and counts once finished', () async {
      final m = FullMock(
          id: 'full-1', startedAt: DateTime.now(), paper: 'samples');
      m.writing.add((task: 'Kirjuta', text: 'Tere!'));
      m.writingSeconds = 1200;
      await repo.saveFullMock(m);
      await repo.saveMockWriting(m);
      final from = mondayOf(DateTime.now());
      expect((await repo.practiceSince(from))[PlanTask.writing], 1);
      expect((await repo.practiceSince(from))[PlanTask.fullMock], 0);

      final again = (await repo.fullMocks()).single;
      expect(again.next, MockPart.listening);
      expect(again.paper, 'samples');
      expect(again.writing.single.text, 'Tere!');
      again
        ..listening = 70
        ..reading = 55.5
        ..skipped.add(MockPart.speaking);
      await repo.saveFullMock(again);
      final done = (await repo.fullMocks()).single;
      expect(done.finished, isTrue);
      expect(done.complete, isFalse);
      expect(done.reading, 55.5);
      expect((await repo.practiceSince(from))[PlanTask.fullMock], 1);
      // Section results are rows of their own; this one must not add a third.
      expect((await repo.mockHistory()).single.totalPct, isNull);
    });
  });
}
