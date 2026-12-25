/// When the learner will have met all words, and what an exam date asks for.
library;

import 'dates.dart';

/// Between meeting the last word and the exam, so that reviews can settle it.
const reviewDays = 30;

/// More new words than this a day pile up too many reviews to suggest.
const maxNewPerDay = 30;

/// New words still to come: the last one up to A2, and up to B1, is this far.
class WordsLeft {
  final int a2, b1;

  /// How many of today's new words are still to come.
  final int today;
  const WordsLeft({required this.a2, required this.b1, required this.today});
}

/// The day the last of [left] words comes up; null if none are coming.
DateTime? allSeen(int left,
    {required int today, required int perDay, required DateTime now}) {
  if (left <= today) return dayOf(now);
  if (perDay <= 0) return null;
  return addDays(dayOf(now), ((left - today) / perDay).ceil());
}

/// New words a day, from tomorrow, to meet [left] words [reviewDays] before
/// the exam. Null if the exam is closer than that.
int? neededPerDay(int left, {required DateTime now, required DateTime exam}) {
  final days = daysBetween(now, exam) - reviewDays;
  return days < 1 ? null : (left / days).ceil();
}

enum PaceKind { onPace, faster, tooMany, tooLate }

/// What to tell the learner about the exam: [need] a day for all words up to
/// B1, and [needA2] up to A2. [use] is the number worth switching to, if any.
class PaceAdvice {
  final PaceKind kind;
  final int need, needA2;
  final int? use;
  const PaceAdvice(this.kind, {this.need = 0, this.needA2 = 0, this.use});
}

PaceAdvice? paceAdvice(WordsLeft left,
    {required int perDay, required DateTime now, required DateTime exam}) {
  if (left.b1 == 0 || daysBetween(now, exam) < 0) return null;
  final need = neededPerDay(left.b1, now: now, exam: exam);
  if (need == null) return const PaceAdvice(PaceKind.tooLate);
  final a2 = neededPerDay(left.a2, now: now, exam: exam)!;
  if (need <= perDay) {
    return PaceAdvice(PaceKind.onPace, need: need, needA2: a2);
  }
  if (need <= maxNewPerDay) {
    return PaceAdvice(PaceKind.faster, need: need, needA2: a2, use: need);
  }
  return PaceAdvice(PaceKind.tooMany,
      need: need,
      needA2: a2,
      use: a2 > perDay && a2 <= maxNewPerDay ? a2 : null);
}

const _months = [
  ('January', 'jaanuar'), ('February', 'veebruar'), ('March', 'märts'),
  ('April', 'aprill'), ('May', 'mai'), ('June', 'juuni'), //
  ('July', 'juuli'), ('August', 'august'), ('September', 'september'),
  ('October', 'oktoober'), ('November', 'november'), ('December', 'detsember'),
];

/// Months ahead, a day would promise too much.
String monthText(DateTime d, {required bool estonian}) {
  final (en, et) = _months[d.month - 1];
  return '${estonian ? et : en} ${d.year}';
}
