import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/day_plan_repo.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/forms_repo.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/day_plan.dart';
import 'package:rada/domain/listening.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const all = [
    PlanOption(PlanKind.mistakes, count: 3, daysSince: 1),
    PlanOption(PlanKind.sentences, count: 5, daysSince: 1),
    PlanOption(PlanKind.listening, daysSince: 1),
    PlanOption(PlanKind.forms, count: 8, daysSince: 1),
  ];
  List<PlanKind> kinds(List<PlanOption> p) => [for (final o in p) o.kind];
  int minutes(List<PlanOption> p) => p.fold(0, (n, o) => n + o.kind.minutes);

  test('fits the minutes, never empty, three at most', () {
    for (final goal in [5, 10, 15, 25, 45, 60, 120]) {
      final p = planDay(all, goal: goal, courseLeft: true);
      expect(p.length, inInclusiveRange(1, 3), reason: '$goal');
      if (p.length > 1) expect(minutes(p), lessThan(goal));
    }
    expect(planDay(all, goal: 60, courseLeft: true), hasLength(3));
    expect(planDay(all, goal: 5, courseLeft: true), hasLength(1));
    expect(planDay(const [], goal: 25, courseLeft: true), isEmpty);
  });

  test('what was left longest comes first', () {
    final p = planDay([
      ...all.take(3),
      const PlanOption(PlanKind.forms, count: 8, daysSince: 6),
    ], goal: 25, courseLeft: true);
    expect(p.first.kind, PlanKind.forms);
  });

  test('ticking something off does not change the plan', () {
    final before = planDay(all, goal: 25, courseLeft: true);
    final after = planDay([
      const PlanOption(PlanKind.mistakes, done: true, daysSince: 1),
      ...all.skip(1),
    ], goal: 25, courseLeft: true);
    expect(kinds(after), kinds(before));
  });

  test('exam tasks lead when they are due', () {
    final p = planDay([...all, const PlanOption(PlanKind.writing)],
        goal: 25, courseLeft: false);
    expect(p.first.kind, PlanKind.writing);
  });

  test('the weaker skill, but not three times running', () {
    SkillResult r(int day, bool reading, double pct) =>
        (at: DateTime(2026, 12, day), reading: reading, pct: pct);
    expect(weakerSkill([]), PlanKind.listening);
    expect(weakerSkill([r(1, false, 40)]), PlanKind.reading);
    expect(weakerSkill([r(1, false, 40), r(2, true, 80)]), PlanKind.listening);
    expect(weakerSkill([r(1, true, 40), r(2, false, 80)]), PlanKind.reading);
    expect(weakerSkill([r(1, true, 90), r(2, false, 20), r(3, false, 20)]),
        PlanKind.reading);
  });

  group('from what was logged', () {
    late RadaDb db;
    late Repo repo;
    late DayPlanRepo plans;
    final now = DateTime.now();
    setUp(() async {
      db = await seededDb();
      repo = Repo(db);
      Future<String> load(String a) async => seedFile(a.split('/').last);
      plans = DayPlanRepo(repo,
          practice: PracticeRepo(repo, load), forms: FormsRepo(repo, load));
    });
    tearDown(() => db.close());

    Future<void> log(String id, int daysAgo, String detail) =>
        db.into(db.activityLog).insert(ActivityLogCompanion.insert(
            id: id,
            date: addDays(dayOf(now), -daysAgo),
            minutes: 5,
            kind: 'vocab',
            detailJson: Value(detail)));
    Future<Map<PlanKind, PlanOption>> today() async => {
          for (final o in await plans.load(goal: 60, courseLeft: true))
            o.kind: o
        };

    test('a new learner gets one exercise and nothing impossible', () async {
      expect((await today()).keys, [PlanKind.listening]);
    });

    test('mistakes come, get done and stay ticked', () async {
      final mistakes = MistakeRepo(repo);
      await mistakes.collect(
          const [Correction('Mul on kaks koer.', 'Mul on kaks koera.', '')],
          source: 'letter', verified: true, at: addDays(now, -3));
      final o = (await today())[PlanKind.mistakes]!;
      expect((o.count, o.done), (1, false));
      await mistakes.answer((await mistakes.all()).single, true);
      await log('m', 0, '{"mistakes":1}');
      expect((await today())[PlanKind.mistakes]!.done, isTrue);
    });

    test('mistakes made today are for tomorrow\'s plan', () async {
      final before = (await today()).keys.toList();
      await MistakeRepo(repo).collect(
          const [Correction('Mul on kaks koer.', 'Mul on kaks koera.', '')],
          source: 'letter', verified: true);
      expect((await today()).keys, before);
    });

    test('sentences only once tried; five make a sitting', () async {
      expect((await today()).containsKey(PlanKind.sentences), isFalse);
      await log('old', 2, '{"mode":"pronounce","score":0.8}');
      expect((await today())[PlanKind.sentences]!.done, isFalse);
      for (var i = 0; i < 5; i++) {
        await log('s$i', 0, '{"mode":"pronounce","score":0.8}');
      }
      expect((await today())[PlanKind.sentences]!.done, isTrue);
    });

    test('today\'s listening is ticked and does not swap to reading', () async {
      final task = (await plans.practice.exercises(Skill.listening)).first;
      await plans.practice.saveExercise(
          task, [for (final q in task.task.questions) q.answer]);
      final p = await today();
      expect(p[PlanKind.listening]!.done, isTrue);
      expect(p.containsKey(PlanKind.reading), isFalse);
    });

    test('today\'s work stays ticked one time zone further west', () async {
      await db.into(db.activityLog).insert(ActivityLogCompanion.insert(
          id: 'l',
          date: dayOf(now).subtract(const Duration(hours: 1)),
          minutes: 5,
          kind: 'exam_prep',
          detailJson: const Value('{"listen":"x"}')));
      expect((await today())[PlanKind.listening]!.done, isTrue);
    });

    test('an old exercise done again today is ticked, not swapped', () async {
      final e = (await plans.practice.exercises(Skill.listening)).first;
      final right = [for (final q in e.task.questions) q.answer];
      await plans.practice.saveExercise(e, right);
      await (db.update(db.practiceSessions)).write(PracticeSessionsCompanion(
          startedAt: Value(addDays(now, -2))));
      await db.delete(db.activityLog).go();
      expect((await today()).keys, contains(PlanKind.reading));
      await plans.practice.saveExercise(e, right);
      final p = await today();
      expect(p[PlanKind.listening]!.done, isTrue);
      expect(p.containsKey(PlanKind.reading), isFalse);
    });

    test('near the exam a letter and a speaking exam are asked for', () async {
      await repo.setExamDate(addDays(dayOf(now), 50), location: 'Tallinn');
      expect((await today()).keys.first, PlanKind.writing);
      expect(kinds(await plans.load(goal: 90, courseLeft: false)).take(2),
          [PlanKind.writing, PlanKind.speakingExam]);
    });
  });
}
