import 'package:material_ui/material_ui.dart';

import '../../domain/l10n.dart';
import '../../domain/missions.dart';
import '../../theme/tokens.dart';

/// What the home screen knows about the kinds of practice.
typedef PracticeSummary = ({
  int mistakes,
  int mistakesDue,
  int listened,
  int read,
  int formsDue,
  MissionState? mission,
});

class PracticeCard extends StatelessWidget {
  final PracticeSummary data;
  final RadaTokens tokens;
  final L10n l;
  final VoidCallback onMistakes, onListening, onReading, onForms, onMissions;
  const PracticeCard(
      {super.key,
      required this.data,
      required this.tokens,
      required this.l,
      required this.onMistakes,
      required this.onListening,
      required this.onReading,
      required this.onForms,
      required this.onMissions});

  @override
  Widget build(BuildContext context) {
    final d = data;
    final m = d.mission;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Text(l.t('Practice', 'Harjutamine'),
              style: Theme.of(context).textTheme.titleMedium),
        ),
        _row(
            Icons.rule,
            l.t('My mistakes', 'Minu vead'),
            d.mistakesDue > 0
                ? l.t('${d.mistakesDue} to practise today',
                    'Täna harjutada: ${d.mistakesDue}')
                : d.mistakes > 0
                    ? l.t('Done for today', 'Tänaseks tehtud')
                    : l.t('Your corrections collect here',
                        'Siia kogunevad parandused'),
            onMistakes),
        _row(
            Icons.headphones,
            l.t('Listening', 'Kuulamine'),
            l.t('${d.listened} this week', 'Sel nädalal ${d.listened}'),
            onListening),
        _row(
            Icons.article_outlined,
            l.t('Reading', 'Lugemine'),
            l.t('${d.read} this week', 'Sel nädalal ${d.read}'),
            onReading),
        _row(
            Icons.account_tree_outlined,
            l.t('Word forms', 'Sõnavormid'),
            d.formsDue > 0
                ? l.t('${d.formsDue} to practise now',
                    'Praegu harjutada: ${d.formsDue}')
                : l.t('Come with the words you learn',
                    'Tulevad koos õpitud sõnadega'),
            onForms),
        _row(
            Icons.storefront,
            l.t('Missions', 'Missioonid'),
            m == null
                ? l.t('All done for real', 'Kõik päriselt tehtud')
                : m.mission.isOwn
                    ? m.mission.title
                    : l.t(m.mission.en, m.mission.title),
            onMissions),
        const SizedBox(height: 6),
      ]),
    );
  }

  Widget _row(IconData icon, String title, String detail, VoidCallback onTap) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            Icon(icon, color: tokens.accent),
            const SizedBox(width: 12),
            Expanded(
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title),
                Text(detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(color: tokens.textSecondary, fontSize: 13)),
              ]),
            ),
            Icon(Icons.chevron_right, color: tokens.textSecondary),
          ]),
        ),
      );
}
