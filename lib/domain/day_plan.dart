/// What to do today besides the words and the course: two or three things that
/// fit the learner's minutes.
library;

enum PlanKind {
  mistakes(minutes: 5, weight: 2),
  sentences(minutes: 4, weight: 2),
  listening(minutes: 8, weight: 2),
  reading(minutes: 8, weight: 2),
  forms(minutes: 4, weight: 1),
  verbs(minutes: 4, weight: 1),
  dictation(minutes: 4, weight: 1),

  /// About once a week, as soon as there are enough words for it. It must
  /// lead then: after anything else there is no time left for it.
  message(minutes: 12, weight: 3),

  /// Exam tasks, in the last 60 days only.
  writing(minutes: 20, weight: 6),
  speakingExam(minutes: 15, weight: 6);

  final int minutes, weight;
  const PlanKind({required this.minutes, required this.weight});
}

class PlanOption {
  final PlanKind kind;
  final bool done;

  /// How many are waiting, where that means something.
  final int count;

  /// Days since it was last done, not counting today. Null: never.
  final int? daysSince;
  const PlanOption(this.kind,
      {this.done = false, this.count = 0, this.daysSince});

  /// What has been left longest comes first, so that days differ.
  int get _score => kind.weight + (daysSince ?? 4).clamp(0, 7);
}

/// Depends only on what was so this morning, plus the ticks: the plan must not
/// change under the learner's hands.
List<PlanOption> planDay(List<PlanOption> options,
    {required int goal, required bool courseLeft}) {
  // A fifth for the words, and most of the rest is shared with the course.
  var left = goal * .8 * (courseLeft ? .65 : 1);
  final sorted = [...options]..sort((a, b) {
      final by = b._score.compareTo(a._score);
      return by != 0 ? by : a.kind.index.compareTo(b.kind.index);
    });
  final plan = <PlanOption>[];
  for (final o in sorted) {
    if (plan.length == 3) break;
    if (plan.isNotEmpty && o.kind.minutes > left) continue;
    plan.add(o);
    left -= o.kind.minutes;
  }
  return plan;
}

typedef SkillResult = ({DateTime at, bool reading, double pct});

/// Listening or reading: the weaker one by the last three results each, but
/// not the same one three times running. [results] oldest first, before today.
PlanKind weakerSkill(List<SkillResult> results) {
  if (results.length >= 2) {
    final last = results[results.length - 1].reading;
    if (results[results.length - 2].reading == last) {
      return last ? PlanKind.listening : PlanKind.reading;
    }
  }
  double? mean(bool reading) {
    final of = [
      for (final r in results.reversed)
        if (r.reading == reading) r.pct
    ].take(3).toList();
    return of.isEmpty ? null : of.reduce((a, b) => a + b) / of.length;
  }

  final listening = mean(false), reading = mean(true);
  if (listening == null) return PlanKind.listening;
  if (reading == null) return PlanKind.reading;
  return reading < listening ? PlanKind.reading : PlanKind.listening;
}
