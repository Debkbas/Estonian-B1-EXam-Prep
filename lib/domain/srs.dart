/// Vocabulary scheduling (spec §4.3) on top of the reference FSRS port.
library;

import 'package:fsrs/fsrs.dart' as fsrs;

import 'dates.dart';

enum Grade { again, hard, good, easy }

/// In the review log, where a grade would be: the learner knew the word.
const claimRating = 'known';

/// A card's memory state, independent of the database row.
class SrsState {
  final String state; // new | learning | review | relearning
  final int? step;
  final double stability;
  final double difficulty;
  final DateTime? due;
  final DateTime? lastReview;

  const SrsState({
    this.state = 'new',
    this.step,
    this.stability = 0,
    this.difficulty = 0,
    this.due,
    this.lastReview,
  });

  bool get isNew => state == 'new';

  /// A word the learner says they know. One right answer, weeks later, makes
  /// it count as mastered; until then it stays just below that.
  SrsState.claimed(DateTime now, DateTime this.due)
      : state = 'review',
        step = null,
        stability = _claimedStability,
        difficulty = outcomes(const SrsState(), now)[Grade.easy]!.difficulty,
        lastReview = now;

  /// Not checked yet. No answer leads to exactly this stability.
  bool get isClaimed => isKnown && stability == _claimedStability;

  /// Graduated from the learning steps: spaced in days, not minutes.
  bool get isKnown => state == 'review';
}

const _claimedStability = 20.0;

final _scheduler = fsrs.Scheduler();

fsrs.Card _card(SrsState s) => fsrs.Card(
      cardId: 0,
      state: switch (s.state) {
        'review' => fsrs.State.review,
        'relearning' => fsrs.State.relearning,
        _ => fsrs.State.learning,
      },
      step: s.state == 'review' ? null : (s.step ?? 0),
      stability: s.isNew ? null : s.stability,
      difficulty: s.isNew ? null : s.difficulty,
      due: s.due?.toUtc(),
      lastReview: s.lastReview?.toUtc(),
    );

/// How likely the answer is still remembered, 0 to 1.
double recall(SrsState s, DateTime now) =>
    _scheduler.getCardRetrievability(_card(s), currentDateTime: now.toUtc());

/// The outcome of every possible answer at [now]. The buttons show these
/// intervals and the chosen one is stored as is, so the label is never a guess
/// (FSRS adds random spread, so computing twice would give two answers).
Map<Grade, SrsState> outcomes(SrsState s, DateTime now) =>
    {for (final g in Grade.values) g: _review(s, g, now)};

SrsState _review(SrsState s, Grade grade, DateTime now) {
  final next = _scheduler
      .reviewCard(_card(s), fsrs.Rating.values[grade.index],
          reviewDateTime: now.toUtc())
      .card;
  return SrsState(
    state: next.state.name,
    step: next.step,
    stability: next.stability!,
    difficulty: next.difficulty!,
    due: next.due.toLocal(),
    lastReview: now,
  );
}

/// Day-spaced cards are due from the start of their day, so one sitting
/// clears the day; minute-spaced learning cards are due at their exact time.
bool isDue(SrsState s, DateTime now) {
  final due = s.due;
  if (s.isNew || due == null) return false;
  return s.isKnown ? due.isBefore(addDays(now, 1)) : !due.isAfter(now);
}

/// '10m', '3d', '2mo', '1.4y' — same in both UI languages except the unit.
String intervalLabel(DateTime now, DateTime due, {bool estonian = false}) {
  final gap = due.difference(now);
  if (gap.inMinutes < 60) {
    final m = (gap.inSeconds / 60).round().clamp(1, 59);
    return '$m min';
  }
  if (gap.inHours < 20) return '${(gap.inMinutes / 60).round()} h';
  final days = daysBetween(now, due).clamp(1, 1 << 30);
  if (days < 30) return estonian ? '$days p' : '$days d';
  if (days < 365) {
    final months = (days / 30.4).round();
    return estonian ? '$months k' : '$months mo';
  }
  final years = (days / 365).toStringAsFixed(1);
  return estonian ? '$years a' : '$years y';
}
