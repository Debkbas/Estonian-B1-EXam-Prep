/// The official B1 exam sessions and what to do when.
///
/// Read from harno.ee/eesti-keele-tasemeeksamid on 25 Dec 2026. Harno
/// publishes one calendar year at a time.
library;

import 'dates.dart';
import 'l10n.dart';

const harnoPage = 'https://harno.ee/eesti-keele-tasemeeksamid';
const eisPage = 'https://eis.harno.ee/';

class ExamSession {
  final DateTime date;

  /// Last day to register.
  final DateTime deadline;

  /// The free consultation, one day earlier in Jõhvi than elsewhere.
  final DateTime consultation;
  final DateTime consultationJohvi;

  /// Pärnu takes part in March and September, with 12 or more candidates.
  final bool parnu;

  const ExamSession(this.date, this.deadline, this.consultation,
      this.consultationJohvi,
      {this.parnu = false});

  List<String> get cities =>
      ['Tallinn', 'Tartu', 'Narva', 'Jõhvi', if (parnu) 'Pärnu'];

  DateTime consultationIn(String? city) =>
      city == 'Jõhvi' ? consultationJohvi : consultation;
}

final examSessions = [
  ExamSession(DateTime(2027, 3, 7), DateTime(2027, 2, 1),
      DateTime(2027, 2, 14), DateTime(2027, 2, 13),
      parnu: true),
  ExamSession(DateTime(2027, 5, 16), DateTime(2027, 4, 1),
      DateTime(2027, 4, 11), DateTime(2027, 4, 10)),
  ExamSession(DateTime(2027, 9, 5), DateTime(2027, 8, 1),
      DateTime(2027, 8, 22), DateTime(2027, 8, 21),
      parnu: true),
  ExamSession(DateTime(2027, 11, 7), DateTime(2027, 10, 1),
      DateTime(2027, 10, 17), DateTime(2027, 10, 16)),
];

/// Registration for a year's exams opens on 1 January.
DateTime registrationOpens(DateTime exam) => DateTime(exam.year);

ExamSession? sessionOn(DateTime exam) =>
    examSessions.where((s) => s.date == dayOf(exam)).firstOrNull;

/// Null for a date that is not on the list. What the saved plan holds then is
/// a guess, which must never be shown as a deadline.
DateTime? deadlineFor(DateTime exam) => sessionOn(exam)?.deadline;

String dayText(DateTime d) => '${d.day}.${d.month}.${d.year}';
String shortDay(DateTime d) => '${d.day}.${d.month}';

enum RegistrationStage { notYet, open, lastDays, closed, done }

RegistrationStage registrationStage({
  required DateTime now,
  required DateTime exam,
  required DateTime deadline,
  required bool registered,
}) {
  if (registered) return RegistrationStage.done;
  if (daysBetween(now, registrationOpens(exam)) > 0) {
    return RegistrationStage.notYet;
  }
  final left = daysBetween(now, deadline);
  if (left < 0) return RegistrationStage.closed;
  return left <= 7 ? RegistrationStage.lastDays : RegistrationStage.open;
}

/// Notifications around one exam, at ten in the morning: few enough that each
/// one matters.
List<({DateTime at, String text})> examReminders(
  L10n l, {
  required DateTime now,
  required DateTime exam,
  required DateTime? deadline,
  required bool registered,
  DateTime? consultation,
}) {
  final et = l.mode == 'et';
  DateTime ten(DateTime d) => DateTime(d.year, d.month, d.day, 10);
  final opens = registrationOpens(exam);
  final by = deadline == null ? '' : shortDay(deadline);
  return [
    if (!registered && deadline != null) ...[
      (
        at: ten(opens),
        text: et
            ? 'B1 eksamile registreerimine on avatud, tähtaeg $by'
            : 'Registration for your B1 exam is open, until $by'
      ),
      for (final days in [14, 3])
        if (addDays(deadline, -days).isAfter(opens))
          (
            at: ten(addDays(deadline, -days)),
            text: et
                ? 'Registreeru B1 eksamile: jäänud $days päeva ($by)'
                : 'Register for the B1 exam: $days days left ($by)'
          ),
      (
        at: ten(deadline),
        text: et
            ? 'Täna on viimane päev B1 eksamile registreeruda'
            : 'Last day to register for the B1 exam'
      ),
    ],
    if (consultation != null)
      (
        at: ten(addDays(consultation, -1)),
        text: et
            ? 'Homme on B1 eksami tasuta konsultatsioon'
            : 'Tomorrow: the free consultation for the B1 exam'
      ),
    if (registered)
      (
        at: ten(addDays(exam, -1)),
        text: et
            ? 'Homme on eksam. Võta kaasa isikut tõendav dokument.'
            : 'Your exam is tomorrow. Take your ID with you.'
      ),
  ].where((r) => r.at.isAfter(now)).toList();
}
