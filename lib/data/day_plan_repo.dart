import 'dart:convert';

import '../domain/dates.dart';
import '../domain/day_plan.dart';
import '../domain/final_stretch.dart';
import '../domain/listening.dart';
import '../domain/mistakes.dart';
import 'forms_repo.dart';
import 'mistake_repo.dart';
import 'practice_repo.dart';
import 'repo.dart';
import 'speaking_repo.dart';

/// Collects what [planDay] chooses from.
class DayPlanRepo {
  final Repo repo;
  final PracticeRepo practice;
  final FormsRepo forms;
  DayPlanRepo(this.repo, {PracticeRepo? practice, FormsRepo? forms})
      : practice = practice ?? PracticeRepo(repo),
        forms = forms ?? FormsRepo(repo);

  /// A sitting of sentences read aloud.
  static const sentences = 5;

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

  /// In the last 60 days: writing and speaking, where this week still lacks
  /// them.
  Future<List<PlanOption>> _examTasks(DateTime now) async {
    final plan = await repo.examPlan();
    final phase =
        plan == null ? null : stretchPhase(daysBetween(now, plan.examDate));
    if (phase == null) return const [];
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
