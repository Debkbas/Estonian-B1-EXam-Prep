/// Calendar-day arithmetic. Estonia changes clocks twice a year, so a day is
/// not always 24 h: adding `Duration(days: n)` to a local midnight can land on
/// 23:00 or 01:00 and miss that day's entry. Always step by calendar fields.
library;

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

/// The day a stored midnight stands for. It is kept as a moment, so after
/// travelling west it reads as 23:00 the evening before.
DateTime storedDay(DateTime midnight) =>
    dayOf(midnight.add(const Duration(hours: 12)));

/// Whole calendar days from [from] to [to] (tomorrow = 1), clock-change safe.
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;
