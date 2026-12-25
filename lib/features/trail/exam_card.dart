import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/db.dart';
import '../../domain/dates.dart';
import '../../domain/exam_dates.dart';
import '../../domain/final_stretch.dart';
import '../../domain/l10n.dart';
import '../../domain/readiness.dart';
import '../../theme/tokens.dart';

/// Home screen card that appears when the exam needs something from you:
/// registering, the final 60 days, and afterwards.
class ExamCard extends StatelessWidget {
  final ExamPlan plan;
  final DateTime now;

  /// Practice this week; full mocks since this phase began.
  final Map<PlanTask, int> done;
  final Readiness? readiness;
  final RadaTokens tokens;
  final L10n l;
  final VoidCallback onRegistered, onChange, onFullMock;
  final void Function(PlanTask task) onTask;

  const ExamCard({
    super.key,
    required this.plan,
    required this.now,
    required this.done,
    required this.readiness,
    required this.tokens,
    required this.l,
    required this.onRegistered,
    required this.onChange,
    required this.onFullMock,
    required this.onTask,
  });

  /// Registration matters from a month before it opens.
  static bool needed(ExamPlan plan, DateTime now) {
    if (stretchPhase(daysBetween(now, plan.examDate)) != null) return true;
    if (plan.registered || daysBetween(now, plan.examDate) < 0) return false;
    return daysBetween(now, registrationOpens(plan.examDate)) <= 31;
  }

  @override
  Widget build(BuildContext context) {
    final phase = stretchPhase(daysBetween(now, plan.examDate));
    final sections = [
      if (phase != StretchPhase.after && phase != StretchPhase.examDay)
        ..._registration(),
      if (phase != null) ..._stretch(context, phase),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                '${l.t('B1 exam', 'B1 eksam')} · ${dayText(plan.examDate)}'
                '${plan.location == null ? '' : ' · ${plan.location}'}',
                style: Theme.of(context).textTheme.titleMedium),
            ...sections,
          ],
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text, Color color) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ]),
      );

  // ---- registration ------------------------------------------------------------

  List<Widget> _registration() {
    final deadline = deadlineFor(plan.examDate);
    if (deadline == null && !plan.registered) {
      return [
        _line(
            Icons.help_outline,
            l.t('This date is not on the official list, so check the registration deadline yourself',
                'Seda kuupäeva ametlikus nimekirjas ei ole. Kontrolli tähtaega'),
            tokens.accent),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('harno.ee'),
              onPressed: () => launchUrl(Uri.parse(harnoPage),
                  mode: LaunchMode.externalApplication),
            ),
            OutlinedButton(
              onPressed: onRegistered,
              child: Text(l.short("I'm registered", 'Olen kirjas')),
            ),
          ]),
        ),
      ];
    }
    if (deadline == null) {
      return [
        _line(Icons.how_to_reg, l.t('You are registered', 'Oled registreeritud'),
            tokens.success)
      ];
    }
    final stage = registrationStage(
        now: now,
        exam: plan.examDate,
        deadline: deadline,
        registered: plan.registered);
    final left = daysBetween(now, deadline);
    final by = shortDay(deadline);
    final opens = shortDay(registrationOpens(plan.examDate));
    return [
      switch (stage) {
        RegistrationStage.done => _line(Icons.how_to_reg,
            l.t('You are registered', 'Oled registreeritud'), tokens.success),
        RegistrationStage.notYet => _line(
            Icons.event_available,
            l.t('Registration opens $opens and closes $by',
                'Registreerimine: $opens kuni $by'),
            tokens.accent),
        RegistrationStage.open => _line(
            Icons.edit_calendar,
            l.t('Register until $by: $left days left',
                'Registreeru kuni $by: jäänud $left päeva'),
            tokens.accent),
        RegistrationStage.lastDays => _line(
            Icons.priority_high,
            left == 0
                ? l.t('Last day to register', 'Viimane päev registreeruda')
                : l.t('Register until $by: $left ${left == 1 ? 'day' : 'days'} left',
                    'Registreeru kuni $by: jäänud $left ${left == 1 ? 'päev' : 'päeva'}'),
            tokens.warning),
        RegistrationStage.closed => _line(
            Icons.event_busy,
            l.t('Registration closed on $by', 'Registreerimine lõppes $by'),
            tokens.warning),
      },
      if (stage != RegistrationStage.done)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            if (stage == RegistrationStage.open ||
                stage == RegistrationStage.lastDays)
              FilledButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(l.short('Register', 'Registreeru')),
                onPressed: () => launchUrl(Uri.parse(eisPage),
                    mode: LaunchMode.externalApplication),
              ),
            if (stage != RegistrationStage.notYet)
              OutlinedButton(
                onPressed: onRegistered,
                child: Text(l.short("I'm registered", 'Olen kirjas')),
              ),
            if (stage == RegistrationStage.closed)
              TextButton(
                onPressed: onChange,
                child: Text(l.short('Choose a later exam', 'Vali hilisem')),
              ),
          ]),
        ),
    ];
  }

  // ---- final 60 days -----------------------------------------------------------

  String _phaseText(StretchPhase phase) => switch (phase) {
        StretchPhase.everyPart => l.t(
            'This week: every part of the exam once',
            'Sel nädalal: iga eksami osa üks kord'),
        StretchPhase.fullMocks => l.t(
            'This week: every part once. Before the last two weeks: one full mock',
            'Sel nädalal: iga osa üks kord ja üks terve proovieksam'),
        StretchPhase.lastMock => l.t(
            'Last full mock now, so there is time to rest',
            'Viimane terve proovieksam on nüüd'),
        StretchPhase.lastWeek => l.t(
            'Last week: words, one speaking exam, sleep. Check the time and place, and find your ID',
            'Viimane nädal: sõnad, üks suuline proov ja puhkus. Otsi dokument välja'),
        StretchPhase.examDay => l.t(
            'Today is the exam. Take your ID. Good luck!',
            'Täna on eksam. Võta dokument kaasa. Edu!'),
        StretchPhase.after => l.t(
            'The exam is behind you. Results come within $resultDays days',
            'Eksam on tehtud. Tulemused tulevad $resultDays päeva jooksul'),
      };

  (IconData, String) _task(PlanTask t) => switch (t) {
        PlanTask.listening => (
            Icons.headphones,
            l.t('Listening task', 'Kuulamisülesanne')
          ),
        PlanTask.reading => (
            Icons.menu_book,
            l.t('Reading task', 'Lugemisülesanne')
          ),
        PlanTask.writing => (Icons.edit_note, l.t('Letter', 'Kiri')),
        PlanTask.speaking => (
            Icons.record_voice_over,
            l.t('Speaking exam', 'Suuline proov')
          ),
        PlanTask.fullMock => (
            Icons.fact_check_outlined,
            l.t('Full mock, all four parts', 'Terve proovieksam')
          ),
      };

  List<Widget> _stretch(BuildContext context, StretchPhase phase) {
    final t = tokens;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(_phaseText(phase),
            style: TextStyle(color: t.textSecondary, fontSize: 13)),
      ),
      for (final MapEntry(key: task, value: times) in weekPlan(phase).entries)
        InkWell(
          onTap: () => onTask(task),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(children: [
              Icon(
                  (done[task] ?? 0) >= times
                      ? Icons.check_circle
                      : _task(task).$1,
                  size: 20,
                  color: (done[task] ?? 0) >= times ? t.success : t.accent),
              const SizedBox(width: 8),
              Expanded(child: Text(_task(task).$2)),
              if (times > 1) Text('${(done[task] ?? 0).clamp(0, times)}/$times'),
              Icon(Icons.chevron_right, size: 20, color: t.textSecondary),
            ]),
          ),
        ),
      if (phase == StretchPhase.after)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton(
              onPressed: onChange,
              child: Text(l.short('Choose the next exam', 'Järgmine eksam'))),
        ),
      if (phase.index < StretchPhase.examDay.index) ..._advice(),
    ];
  }

  List<Widget> _advice() {
    final r = readiness;
    if (r == null) return const [];
    final (icon, color, text) = switch (advice(r)) {
      Advice.unknown => (
          Icons.help_outline,
          tokens.accent,
          l.t('Is this date right for you? A full mock will tell',
              'Kas see aeg sobib? Terve proovieksam näitab')
        ),
      Advice.wait => (
          Icons.pause_circle_outline,
          tokens.warning,
          plan.registered
              ? l.t('Results so far are under 45%. A real result like that means waiting six months, and so does staying away without a reason. Ask Harno before you decide not to go',
                  'Tulemused on alla 45%. Sellise tulemuse järel pead ootama kuus kuud')
              : l.t('Results so far are under 45%: a later date is safer. A real result like that means waiting six months',
                  'Tulemused on alla 45%: hilisem aeg on kindlam')
        ),
      Advice.close => (
          Icons.trending_up,
          tokens.warning,
          l.t('Close to the pass line. Give ${_part(r.weakestSection, true)} the most time',
              'Lävend on lähedal. Harjuta kõige rohkem: ${_part(r.weakestSection, false)}')
        ),
      Advice.go => (
          Icons.thumb_up_outlined,
          tokens.success,
          l.t('Results so far say: go', 'Proovide järgi oled valmis')
        ),
    };
    return [
      const Divider(height: 24),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ]),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(
          child: Text(
              l.t('Judged by listening and reading only',
                  'Ainult kuulamise ja lugemise järgi'),
              style: TextStyle(color: tokens.textSecondary, fontSize: 12)),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200),
          child: TextButton(
              onPressed: onFullMock,
              child: Text(l.short('Full mock', 'Terve proov'))),
        ),
      ]),
    ];
  }

  String _part(String? section, bool en) => switch (section) {
        'kuulamine' => en ? 'listening' : 'kuulamine',
        'lugemine' => en ? 'reading' : 'lugemine',
        _ => en ? 'the weaker part' : 'nõrgem osa',
      };
}
