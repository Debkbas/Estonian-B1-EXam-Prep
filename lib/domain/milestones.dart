/// Milestones for real events only (spec §8.3) and the weekly postcard.
library;

import 'dates.dart';
import 'streak.dart';

/// "Exam registered" joins once the 2027 dates are known (Pass E).
enum Milestone { conversation, speakingExam, mockPassed, a2, missedDay }

/// Replies from the tutor in one day that make a conversation.
const conversationReplies = 5;

/// The day a streak first continued after a missed day.
DateTime? firstSurvivedMiss(Map<DateTime, int> minutesByDay, int goal) {
  final met = [
    for (final e in minutesByDay.entries)
      if (e.value >= goal) dayOf(e.key)
  ]..sort();
  for (var i = 1; i < met.length; i++) {
    if (daysBetween(met[i - 1], met[i]) > 1 &&
        currentStreak(minutesByDay, goal, today: met[i]) > 1) {
      return met[i];
    }
  }
  return null;
}

/// Monday of the week the postcard is about: this week on a Sunday,
/// otherwise last week.
DateTime postcardMonday(DateTime now) => now.weekday == DateTime.sunday
    ? addDays(dayOf(now), -6)
    : addDays(dayOf(now), -(now.weekday - 1) - 7);

class Postcard {
  final DateTime monday;
  final int minutes, streak, newWords;

  /// A sentence with a word first seen that week.
  final String? et, en;

  const Postcard({
    required this.monday,
    required this.minutes,
    required this.streak,
    required this.newWords,
    this.et,
    this.en,
  });

  int get week => int.parse(isoWeekKey(monday).split('-W').last);

  String get dates {
    final end = addDays(monday, 6);
    return monday.month == end.month
        ? '${monday.day}.–${end.day}.${end.month}.${end.year}'
        : '${monday.day}.${monday.month}.–${end.day}.${end.month}.${end.year}';
  }
}

typedef NewWord = ({String? et, String? en});

/// Null after a week without study: an empty card would only nag.
Postcard? postcard({
  required DateTime now,
  required Map<DateTime, int> minutesByDay,
  required int goal,
  required List<NewWord> newWords,
}) {
  final monday = postcardMonday(now);
  final minutes = [
    for (var i = 0; i < 7; i++) minutesByDay[addDays(monday, i)] ?? 0
  ].reduce((a, b) => a + b);
  if (minutes == 0 && newWords.isEmpty) return null;
  // The longest one shows best what has become readable.
  final sentences = [
    for (final w in newWords)
      if (w.et != null) w
  ]..sort((a, b) => b.et!.length.compareTo(a.et!.length));
  return Postcard(
    monday: monday,
    minutes: minutes,
    streak: currentStreak(minutesByDay, goal, today: addDays(monday, 6)),
    newWords: newWords.length,
    et: sentences.firstOrNull?.et,
    en: sentences.firstOrNull?.en,
  );
}
