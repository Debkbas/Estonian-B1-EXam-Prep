/// The last 60 days before the exam: what to do this week, and whether the
/// results so far speak for going.
library;

import 'dates.dart';
import 'readiness.dart';

const stretchDays = 60;

/// Results are out within 40 days of the exam.
const resultDays = 40;

enum StretchPhase { everyPart, fullMocks, lastMock, lastWeek, examDay, after }

/// Null while the exam is further away, or long past.
StretchPhase? stretchPhase(int daysLeft) => switch (daysLeft) {
      > stretchDays => null,
      > 42 => StretchPhase.everyPart,
      > 14 => StretchPhase.fullMocks,
      > 7 => StretchPhase.lastMock,
      > 0 => StretchPhase.lastWeek,
      0 => StretchPhase.examDay,
      >= -resultDays => StretchPhase.after,
      _ => null,
    };

enum PlanTask { listening, reading, writing, speaking, fullMock }

/// The day a phase began: a full mock is due once per phase, not per week,
/// because there are only two official papers.
DateTime phaseStart(StretchPhase phase, DateTime exam) => addDays(
    dayOf(exam),
    -switch (phase) {
      StretchPhase.everyPart => stretchDays,
      StretchPhase.fullMocks => 42,
      StretchPhase.lastMock => 14,
      StretchPhase.lastWeek => 7,
      StretchPhase.examDay => 0,
      StretchPhase.after => -1,
    });

/// How often to do what in one week. Words are part of every day anyway.
Map<PlanTask, int> weekPlan(StretchPhase phase) => switch (phase) {
      StretchPhase.everyPart => const {
          PlanTask.listening: 1,
          PlanTask.reading: 1,
          PlanTask.writing: 1,
          PlanTask.speaking: 1,
        },
      StretchPhase.fullMocks => const {
          PlanTask.fullMock: 1,
          PlanTask.listening: 1,
          PlanTask.reading: 1,
          PlanTask.writing: 1,
          PlanTask.speaking: 1,
        },
      StretchPhase.lastMock => const {
          PlanTask.fullMock: 1,
          PlanTask.writing: 1,
        },
      StretchPhase.lastWeek => const {PlanTask.speaking: 1},
      _ => const {},
    };

DateTime mondayOf(DateTime d) => addDays(dayOf(d), 1 - d.weekday);

enum Advice {
  /// Listening and reading have not both been tried yet.
  unknown,

  /// Results are under 45%: a real result like that means a six-month wait.
  wait,

  /// Around the pass line, or one part is far behind.
  close,
  go,
}

/// Only listening and reading can be measured here, so this is advice about
/// half of the exam. The screens say so.
Advice advice(Readiness r) {
  final pct = r.mockPct;
  if (pct == null || !r.bothSectionsTested) return Advice.unknown;
  if (pct < lockoutPct) return Advice.wait;
  if (pct < passPct || r.weakestPct! < lockoutPct) return Advice.close;
  return Advice.go;
}
