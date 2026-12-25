/// "Am I getting better?" — the logs, grouped by week.
library;

import 'dates.dart';
import 'srs.dart';

const progressKinds = ['course', 'vocab', 'speech', 'exam_prep', 'writing'];

class ProgressData {
  /// Oldest first; section is 'kuulamine' or 'lugemine'.
  final List<({DateTime at, String section, double pct})> mocks;

  /// Read-aloud results: one per sentence.
  final List<({DateTime at, double score})> spoken;

  /// A word becoming known (+1) or forgotten again (-1).
  final List<({DateTime at, int change})> words;
  final int wordsKnown;
  final List<({DateTime at, String kind, int minutes})> minutes;

  /// When each fixed mistake was answered for the last time.
  final List<DateTime> fixed;
  final int mistakesUnderway, mistakesOpen;

  const ProgressData({
    this.mocks = const [],
    this.spoken = const [],
    this.words = const [],
    this.wordsKnown = 0,
    this.minutes = const [],
    this.fixed = const [],
    this.mistakesUnderway = 0,
    this.mistakesOpen = 0,
  });

  int get mistakes => fixed.length + mistakesUnderway + mistakesOpen;
}

/// Mondays of the last [count] weeks, this week last.
List<DateTime> lastWeeks(int count, DateTime now) {
  final monday = addDays(dayOf(now), 1 - now.weekday);
  return [for (var i = count - 1; i >= 0; i--) addDays(monday, -7 * i)];
}

/// The week [at] falls into, or null outside [weeks].
int? weekOf(DateTime at, List<DateTime> weeks) {
  final i = daysBetween(weeks.first, at);
  if (i < 0) return null;
  return i ~/ 7 < weeks.length ? i ~/ 7 : null;
}

List<List<T>> byWeek<T>(
    Iterable<T> all, DateTime Function(T) at, List<DateTime> weeks) {
  final out = [for (final _ in weeks) <T>[]];
  for (final x in all) {
    final w = weekOf(at(x), weeks);
    if (w != null) out[w].add(x);
  }
  return out;
}

/// The total at the end of each week, counting what came before [weeks] too.
List<int> runningTotal(
    Iterable<({DateTime at, int change})> all, List<DateTime> weeks) {
  final out = List.filled(weeks.length, 0);
  for (final x in all) {
    final from = x.at.isBefore(weeks.first) ? 0 : weekOf(x.at, weeks);
    if (from == null) continue;
    for (var i = from; i < out.length; i++) {
      out[i] += x.change;
    }
  }
  return out;
}

/// Weekly average; null for a week without any.
List<double?> weeklyMean(
        Iterable<({DateTime at, double score})> all, List<DateTime> weeks) =>
    [
      for (final w in byWeek(all, (x) => x.at, weeks))
        w.isEmpty ? null : w.fold(0.0, (a, x) => a + x.score) / w.length
    ];

/// When words became known, worked out by running the review log through the
/// scheduler again: the deck itself only holds today's state.
List<({DateTime at, int change})> knownHistory(
    Map<String, List<({DateTime at, Grade? grade})>> reviews,
    double knownDays) {
  final out = <({DateTime at, int change})>[];
  for (final log in reviews.values) {
    log.sort((a, b) => a.at.compareTo(b.at));
    var state = const SrsState();
    var known = false;
    for (final r in log) {
      final grade = r.grade; // null: marked as known
      state = grade == null
          ? SrsState.claimed(r.at, r.at)
          : outcomes(state, r.at)[grade]!;
      final now = state.isKnown && state.stability >= knownDays;
      if (now != known) out.add((at: r.at, change: now ? 1 : -1));
      known = now;
    }
  }
  return out..sort((a, b) => a.at.compareTo(b.at));
}

/// The last four weeks against the four before, each with at least [enough]
/// sentences; fewer say nothing.
({double now, double before})? clarityChange(
    Iterable<({DateTime at, double score})> all, DateTime now,
    {int enough = 10}) {
  double? mean(int from, int to) {
    final s = [
      for (final x in all)
        if (daysBetween(x.at, now) >= from && daysBetween(x.at, now) < to)
          x.score
    ];
    return s.length < enough ? null : s.reduce((a, b) => a + b) / s.length;
  }

  final a = mean(0, 28), b = mean(28, 56);
  return a == null || b == null ? null : (now: a, before: b);
}

/// '45 min', '3 h', '3 h 05'.
String duration(int minutes) {
  if (minutes < 60) return '$minutes min';
  final m = minutes % 60;
  return m == 0 ? '${minutes ~/ 60} h' : '${minutes ~/ 60} h ${'$m'.padLeft(2, '0')}';
}
