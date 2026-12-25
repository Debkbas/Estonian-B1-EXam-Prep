/// Reviews that pile up during a break are spread over several days.
library;

import 'dart:math';

import 'dates.dart';

/// At least this many reviews a day while catching up.
const minPortion = 50;

/// Reviews a day while catching up. [usual] are the numbers of reviews on the
/// last days with any: someone used to more should not get less.
int dailyPortion({required int perDay, required List<int> usual}) {
  final sorted = [...usual]..sort();
  final median = sorted.isEmpty ? 0 : sorted[sorted.length ~/ 2];
  // Each new word a day settles at three to four reviews a day.
  return [minPortion, perDay * 5, median].reduce(max);
}

/// Somewhat more than a portion is done in one go: a second day for a few
/// words would only hold up new ones.
bool isPile(int reviews, int portion) => reviews * 2 > portion * 3;

/// Days until the pile is gone: 1 is tomorrow. [left] is what today leaves
/// over, [coming] how many cards are due on each day from tomorrow.
int daysToCatchUp(int left, int portion, List<int> coming) {
  var pile = left;
  for (var day = 1; day < maxCatchUpDays; day++) {
    if (day <= coming.length) pile += coming[day - 1];
    // Of the ones just reviewed, some are due again within days.
    pile += portion ~/ 5;
    if (!isPile(pile, portion)) return day;
    pile -= portion;
  }
  return maxCatchUpDays;
}

/// Beyond this a number of days would only be a guess.
const maxCatchUpDays = 60;

/// Where catching up stands today.
class CatchUp {
  /// Reviews left for the next days; 0 once all are done.
  final int later;
  final int portion;

  /// Until new words come again.
  final int days;
  const CatchUp({required this.later, required this.portion, required this.days});
}

/// Words the learner knows already are checked once, from this day on.
const checkAfterDays = 21;
const checksPerDay = 15;

/// The first day with room for one more check; [planned] are the others' days.
/// A thousand words marked in one evening must not all return on one day.
DateTime checkDay(Iterable<DateTime> planned, DateTime now) {
  final count = <DateTime, int>{};
  for (final d in planned) {
    count.update(dayOf(d), (n) => n + 1, ifAbsent: () => 1);
  }
  var day = addDays(now, checkAfterDays);
  while ((count[day] ?? 0) >= checksPerDay) {
    day = addDays(day, 1);
  }
  return day;
}
