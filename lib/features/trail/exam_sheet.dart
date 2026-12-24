import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/db.dart';
import '../../domain/dates.dart';
import '../../domain/exam_dates.dart';
import '../../domain/l10n.dart';
import '../../theme/tokens.dart';

typedef ExamChoice = ({DateTime date, String? city, bool registered});

/// Pick an exam from Harno's list, or any other date.
class ExamSheet extends StatefulWidget {
  final ExamPlan? plan;
  final RadaTokens tokens;
  final L10n l;

  /// Defaults to today; tests set it.
  final DateTime? now;

  const ExamSheet(
      {super.key,
      required this.plan,
      required this.tokens,
      required this.l,
      this.now});

  @override
  State<ExamSheet> createState() => _ExamSheetState();
}

class _ExamSheetState extends State<ExamSheet> {
  late final DateTime _today = dayOf(widget.now ?? DateTime.now());
  late final _sessions = [
    for (final s in examSessions)
      if (!s.date.isBefore(_today)) s
  ];
  DateTime? _date;
  String? _city;
  bool _registered = false;

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    if (plan != null && !dayOf(plan.examDate).isBefore(_today)) {
      _date = dayOf(plan.examDate);
      _city = plan.location;
      _registered = plan.registered;
    }
  }

  void _choose(DateTime date) => setState(() {
        if (date == _date) return;
        _date = date;
        _registered = false; // each exam needs its own registration
        if (!(sessionOn(date)?.cities.contains(_city) ?? false)) _city = null;
      });

  Future<void> _other() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? addDays(_today, 180),
      firstDate: _today,
      lastDate: addDays(_today, 900),
    );
    if (picked != null && mounted) _choose(dayOf(picked));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final date = _date;
    final session = date == null ? null : sessionOn(date);
    final small = TextStyle(color: t.textSecondary, fontSize: 13);

    Widget option(DateTime? value, String title, String? note,
            VoidCallback onTap) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
              value != null && value == date
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: value != null && value == date
                  ? t.accent
                  : t.textSecondary),
          title: Text(title),
          subtitle: note == null ? null : Text(note, style: small),
          selected: value != null && value == date,
          onTap: onTap,
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('Your B1 exam', 'Sinu B1 eksam'),
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
                _sessions.isEmpty
                    ? l.t("Rada does not know the next dates yet. Look on Harno's page.",
                        'Uued kuupäevad leiad Harno lehelt.')
                    : l.t('Official dates, read on 25.12.2026',
                        'Ametlikud kuupäevad seisuga 25.12.2026'),
                style: small),
            for (final s in _sessions)
              option(
                s.date,
                dayText(s.date),
                daysBetween(_today, s.deadline) < 0
                    ? l.t('Registration closed ${shortDay(s.deadline)}',
                        'Registreerimine lõppes ${shortDay(s.deadline)}')
                    : l.t('Register until ${shortDay(s.deadline)}',
                        'Registreeru kuni ${shortDay(s.deadline)}'),
                () => _choose(s.date),
              ),
            option(
                session == null ? date : null,
                date != null && session == null
                    ? dayText(date)
                    : l.t('Another date', 'Muu kuupäev'),
                date != null && session == null
                    ? l.t('Not on the official B1 list',
                        'Ei ole ametlikus nimekirjas')
                    : null,
                _other),
            if (session != null) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final c in session.cities)
                  ChoiceChip(
                    label: Text(c),
                    selected: _city == c,
                    onSelected: (on) => setState(() => _city = on ? c : null),
                  ),
              ]),
              const SizedBox(height: 4),
              Text(
                  l.t('Free consultation: ${dayText(session.consultationIn(_city))}. The speaking part can be on the next weekend.',
                      'Tasuta konsultatsioon: ${dayText(session.consultationIn(_city))}.'),
                  style: small),
              if (_city == 'Pärnu')
                Text(
                    l.t('Pärnu holds the exam only if 12 people sign up.',
                        'Pärnus toimub eksam 12 registreerunu korral.'),
                    style: small),
            ],
            if (date != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.t("I'm registered", 'Olen registreeritud')),
                value: _registered,
                onChanged: (v) => setState(() => _registered = v),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 12, runSpacing: 8, children: [
              FilledButton(
                onPressed: date == null
                    ? null
                    : () => Navigator.pop<ExamChoice>(context,
                        (date: date, city: _city, registered: _registered)),
                child: Text(l.short('Save', 'Salvesta')),
              ),
              TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('harno.ee'),
                onPressed: () => launchUrl(Uri.parse(harnoPage)),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
