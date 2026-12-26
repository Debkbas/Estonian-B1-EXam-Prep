import 'package:material_ui/material_ui.dart';

import '../../data/vocab_repo.dart';
import '../../domain/day_plan.dart';
import '../../domain/l10n.dart';
import '../../theme/tokens.dart';

/// Today: the minutes, the words, two or three things to practise, and the
/// course (spec §8.1).
class PlanCard extends StatelessWidget {
  final int minutes, goal;
  final DeckStats? deck;
  final List<PlanOption> plan;

  /// The next chapter; null once all are done.
  final String? next;
  final RadaTokens tokens;
  final L10n l;
  final VoidCallback onAddMinutes, onWords, onCourse;
  final ValueChanged<PlanKind> onPlan;
  const PlanCard(
      {super.key,
      required this.minutes,
      required this.goal,
      required this.deck,
      required this.plan,
      required this.next,
      required this.tokens,
      required this.l,
      required this.onAddMinutes,
      required this.onWords,
      required this.onCourse,
      required this.onPlan});

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final share = (minutes / goal).clamp(0.0, 1.0);
    final met = share >= 1;
    final deck = this.deck;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
          child: Row(children: [
            Expanded(
              child: Text(l.t("Today's plan", 'Tänane plaan'),
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            Text('$minutes/$goal min',
                style: TextStyle(color: met ? t.success : t.textSecondary)),
            IconButton(
              tooltip:
                  l.t('+15 min studied elsewhere', '+15 min mujal õpitud'),
              icon: const Icon(Icons.add_circle_outline),
              onPressed: onAddMinutes,
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 8,
              color: met ? t.success : t.accent,
              backgroundColor: t.surface,
            ),
          ),
        ),
        if (deck != null)
          _row(
              Icons.style_outlined,
              deck.waiting == 0
                  ? l.t('Words done for today', 'Tänased sõnad tehtud')
                  : l.t('${deck.waiting} ${deck.waiting == 1 ? 'word' : 'words'} to review',
                      '${deck.waiting} sõna korrata'),
              done: deck.waiting == 0,
              onTap: onWords),
        for (final o in plan)
          _row(_icon(o.kind), _label(o),
              done: o.done,
              minutes: o.kind.minutes,
              onTap: () => onPlan(o.kind)),
        if (next != null)
          _row(Icons.school_outlined, '${l.t('Course', 'Kursus')}: $next',
              onTap: onCourse)
        else
          _row(
              Icons.emoji_events,
              l.t('All chapters done — exam phase!',
                  'Kõik peatükid tehtud — eksamifaas!'),
              done: true),
        const SizedBox(height: 8),
      ]),
    );
  }

  static IconData _icon(PlanKind kind) => switch (kind) {
        PlanKind.mistakes => Icons.rule,
        PlanKind.sentences => Icons.mic_none,
        PlanKind.listening => Icons.headphones,
        PlanKind.reading => Icons.article_outlined,
        PlanKind.forms => Icons.account_tree_outlined,
        PlanKind.verbs => Icons.link,
        PlanKind.dictation => Icons.hearing,
        PlanKind.message => Icons.chat_outlined,
        PlanKind.writing => Icons.edit_outlined,
        PlanKind.speakingExam => Icons.record_voice_over_outlined,
      };

  String _label(PlanOption o) => switch (o.kind) {
        PlanKind.mistakes => o.done
            ? l.t('Mistakes practised', 'Vead harjutatud')
            : o.count == 1
                ? l.t('1 mistake to fix', '1 viga parandada')
                : l.t('${o.count} mistakes to fix', '${o.count} viga parandada'),
        PlanKind.sentences =>
          o.count == 1
              ? l.t('Say 1 sentence', 'Ütle 1 lause')
              : l.t('Say ${o.count} sentences', 'Ütle ${o.count} lauset'),
        PlanKind.listening =>
          l.t('A listening exercise', 'Kuulamisülesanne'),
        PlanKind.reading => l.t('A reading exercise', 'Lugemisülesanne'),
        PlanKind.forms => l.t('Word forms', 'Sõnavormid'),
        PlanKind.verbs => l.t('Verbs and cases', 'Verbid ja käänded'),
        PlanKind.dictation => l.t('Type what you hear', 'Etteütlus'),
        PlanKind.message =>
          l.t('Write a short message', 'Kirjuta lühike sõnum'),
        PlanKind.writing => l.t('Write an exam letter', 'Kirjuta eksamikiri'),
        PlanKind.speakingExam =>
          l.t('A speaking exam', 'Suuline proovieksam'),
      };

  Widget _row(IconData icon, String label,
          {bool done = false, int? minutes, VoidCallback? onTap}) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Icon(done ? Icons.check_circle : icon,
                color: done ? tokens.success : tokens.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: done ? TextStyle(color: tokens.textSecondary) : null),
            ),
            if (minutes != null && !done)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text('$minutes min',
                    style:
                        TextStyle(color: tokens.textSecondary, fontSize: 13)),
              ),
            if (onTap != null && !done)
              Icon(Icons.chevron_right, color: tokens.textSecondary),
          ]),
        ),
      );
}
