/// The daily reminder (spec §8.1): one neutral message, never a guilt trip.
library;

import 'dates.dart';
import 'l10n.dart';

/// After this many days without opening the app, it goes quiet.
const reminderDays = 14;

typedef ClockTime = ({int hour, int minute});

ClockTime? parseClock(String? s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s ?? '');
  if (m == null) return null;
  final hour = int.parse(m.group(1)!), minute = int.parse(m.group(2)!);
  return hour > 23 || minute > 59 ? null : (hour: hour, minute: minute);
}

String clockString(ClockTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// When to remind, counting from [now]. Local clock time on every day, also
/// across a clock change.
List<DateTime> reminderTimes(DateTime now, ClockTime at,
        {required bool goalMet}) =>
    [
      for (var i = goalMet ? 1 : 0; i < reminderDays; i++)
        if (addDays(now, i) case final d)
          DateTime(d.year, d.month, d.day, at.hour, at.minute),
    ].where((t) => t.isAfter(now)).toList();

/// One language only: a notification has room for about one line.
String dayLine(L10n l, {required int minutes, required int goal, required int words}) {
  final et = l.mode == 'et';
  final time = minutes == 0
      ? (et ? 'Täna $goal minutit eesti keelt' : '$goal minutes of Estonian today')
      : (et ? 'Täna $minutes/$goal minutit' : '$minutes of $goal minutes today');
  if (words == 0) return time;
  return '$time · ${wordsWaiting(l, words)}';
}

String wordsWaiting(L10n l, int words) => l.mode == 'et'
    ? '$words sõna ootab'
    : '$words ${words == 1 ? 'word' : 'words'} waiting';
