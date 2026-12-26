import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show BooleanExpressionOperators;

import '../domain/dates.dart';
import '../domain/day_plan.dart';
import '../domain/final_stretch.dart';
import '../domain/listening.dart';
import '../domain/mistakes.dart';
import 'dictation_repo.dart';
import 'forms_repo.dart';
import 'mistake_repo.dart';
import 'practice_repo.dart';
import 'repo.dart';
import 'speaking_repo.dart';
import 'verb_case_repo.dart';
import 'vocab_repo.dart';

/// Collects what [planDay] chooses from.
class DayPlanRepo {
  final Repo repo;
  final PracticeRepo practice;
  final FormsRepo forms;
  final VerbCaseRepo verbs;
  DayPlanRepo(this.repo,
      {PracticeRepo? practice, FormsRepo? forms, VerbCaseRepo? verbs})
      : practice = practice ?? PracticeRepo(repo),
        forms = forms ?? FormsRepo(repo),
        verbs = verbs ?? VerbCaseRepo(repo);

  /// A sitting of sentences read aloud.
  static const sentences = 5;

  /// Words met before a message a week is asked for.
  static const wordsToWrite = 100;

  Future<List<PlanOption>> load(
      {required int goal, required bool courseLeft, DateTime? now}) async {
    final at = now ?? DateTime.now();
    final today = dayOf(at);
    final log = await (repo.db.select(repo.db.activityLog)
          ..where((a) => a.deleted.equals(false)))
        .get();

    final last = <PlanKind, DateTime>{};
    final doneToday = <PlanKind, int>{};
    for (final a in log) {
      final kind = _kindOf(a.detailJson);
      if (kind == null) continue;
      final day = storedDay(a.date);
      if (day == today) {
        doneToday[kind] = (doneToday[kind] ?? 0) + 1;
      } else if (last[kind]?.isBefore(day) ?? true) {
        last[kind] = day;
      }
    }
    int today_(PlanKind k) => doneToday[k] ?? 0;
    int? since(PlanKind k) =>
        last[k] == null ? null : daysBetween(last[k]!, today);

    // As of this morning: today's own mistakes must not change the plan.
    final due = todaysDrills(await MistakeRepo(repo).all(), today).length;
    final toForm = (await forms.today(now: at)).length;
    final toVerbs = (await verbs.today(now: at)).length;
    final toHear = (await DictationRepo(repo).today(now: at)).length;
    // One already done today settles it. Doing an old exercise again replaces
    // its earlier result, which could otherwise swap the two.
    final skill = [PlanKind.listening, PlanKind.reading]
            .where((k) => today_(k) > 0)
            .firstOrNull ??
        weakerSkill(await _results(today));

    return planDay([
      if (due > 0 || today_(PlanKind.mistakes) > 0)
        PlanOption(PlanKind.mistakes,
            done: due == 0, count: due, daysSince: since(PlanKind.mistakes)),
      // Only once it has been used: it needs Whisper, which not all have.
      if (last.containsKey(PlanKind.sentences) ||
          today_(PlanKind.sentences) > 0)
        PlanOption(PlanKind.sentences,
            done: today_(PlanKind.sentences) >= sentences,
            count: sentences,
            daysSince: since(PlanKind.sentences)),
      PlanOption(skill,
          done: today_(skill) > 0,
          // The two take turns, so the wait counts for both.
          daysSince: [
            since(PlanKind.listening),
            since(PlanKind.reading)
          ].nonNulls.fold<int?>(null, (a, b) => a == null || b < a ? b : a)),
      if (toForm > 0 || today_(PlanKind.forms) > 0)
        PlanOption(PlanKind.forms,
            done: today_(PlanKind.forms) > 0,
            count: toForm,
            daysSince: since(PlanKind.forms)),
      if (toVerbs > 0 || today_(PlanKind.verbs) > 0)
        PlanOption(PlanKind.verbs,
            done: today_(PlanKind.verbs) > 0,
            count: toVerbs,
            daysSince: since(PlanKind.verbs)),
      // Only once it has been used: without the offline voice it can fail.
      if ((toHear > 0 && last.containsKey(PlanKind.dictation)) ||
          today_(PlanKind.dictation) > 0)
        PlanOption(PlanKind.dictation,
            done: today_(PlanKind.dictation) > 0,
            count: toHear,
            daysSince: since(PlanKind.dictation)),
      ...await _examTasks(at),
    ], goal: goal, courseLeft: courseLeft);
  }

  static PlanKind? _kindOf(String? json) {
    if (json == null) return null;
    final d = jsonDecode(json) as Map;
    if (d['mode'] == SpeakingRepo.mode) return PlanKind.sentences;
    return switch (d) {
      {'mistakes': _} => PlanKind.mistakes,
      {'listen': _} => PlanKind.listening,
      {'read': _} => PlanKind.reading,
      {'forms': _} => PlanKind.forms,
      {'verbs': _} => PlanKind.verbs,
      {'dictation': _} => PlanKind.dictation,
      _ => null,
    };
  }

  /// Exercises and mocks from before today, oldest first.
  Future<List<SkillResult>> _results(DateTime today) async => [
        for (final skill in Skill.values)
          for (final e in await practice.exercises(skill))
            if (e.given != null)
              (
                at: e.at!,
                reading: skill == Skill.reading,
                pct: 100 * e.right / e.task.questions.length
              ),
        for (final m in await repo.mockHistory())
          if ((jsonDecode(m.sectionsJson) as Map)['section'] case final s
              when m.totalPct != null && (s == 'kuulamine' || s == 'lugemine'))
            (at: m.startedAt, reading: s == 'lugemine', pct: m.totalPct!),
      ]
          .where((r) => r.at.isBefore(today))
          .toList()
        ..sort((a, b) => a.at.compareTo(b.at));

  /// A week after the last writing, and on two days of each week after that.
  /// Before the first one, at weekends. Coming up every day until it is done
  /// would leave no room for anything else.
  Future<List<PlanOption>> _weekly(DateTime now) async {
    final today = dayOf(now);
    final written = await (repo.db.select(repo.db.practiceSessions)
          ..where((p) => p.mode.equals('write') & p.deleted.equals(false)))
        .get();
    final days = [
      for (final p in written) daysBetween(dayOf(p.startedAt), today)
    ];
    final before = days.where((d) => d > 0);
    final last = before.isEmpty ? null : before.reduce(min);
    if (last == null
        ? today.weekday < DateTime.saturday
        : last < 7 || last % 7 > 1) {
      return const [];
    }
    if (last == null &&
        (await VocabRepo(repo).met()).length < wordsToWrite) {
      return const [];
    }
    return [
      PlanOption(PlanKind.message, done: days.contains(0), daysSince: last)
    ];
  }

  /// In the last 60 days: writing and speaking, where this week still lacks
  /// them. Before that, a message a week.
  Future<List<PlanOption>> _examTasks(DateTime now) async {
    final plan = await repo.examPlan();
    final phase =
        plan == null ? null : stretchPhase(daysBetween(now, plan.examDate));
    if (phase == null) return _weekly(now);
    final target = weekPlan(phase);
    final week = await repo.practiceSince(mondayOf(now));
    final today = await repo.practiceSince(dayOf(now));
    return [
      for (final (task, kind) in const [
        (PlanTask.writing, PlanKind.writing),
        (PlanTask.speaking, PlanKind.speakingExam),
      ])
        if (week[task]! - today[task]! < (target[task] ?? 0))
          PlanOption(kind, done: today[task]! > 0),
    ];
  }
}
