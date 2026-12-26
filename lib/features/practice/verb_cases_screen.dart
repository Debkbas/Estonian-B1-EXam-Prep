import 'package:material_ui/material_ui.dart';

import '../../data/verb_case_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/study_clock.dart';
import '../../domain/word_forms.dart' show formRight;
import '../../theme/tokens.dart';
import '../shared/tap_text.dart';
import 'type_drill.dart';

/// Put a word into the form that the verb asks for.
class VerbCasesScreen extends StatelessWidget {
  final VerbCaseRepo repo;
  final RadaTokens tokens;
  final L10n l;
  final StudyClock? clock;
  const VerbCasesScreen(
      {super.key,
      required this.repo,
      required this.tokens,
      required this.l,
      this.clock});

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final big = TextStyle(fontSize: 19, height: 1.5, color: t.textPrimary);
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    return TypeDrill<VerbCaseItem>(
      repo: repo.repo,
      tokens: t,
      l: l,
      clock: clock,
      title: l.one('Verbs and cases', 'Verbid ja käänded'),
      emptyDetail: l.t('Verbs come here once you have met them in your deck.',
          'Siia tulevad tegusõnad, mida oled juba kaartidega õppinud.'),
      logged: 'verbs',
      load: repo.today,
      right: (x, typed) => formRight(typed, x.item.answers),
      save: repo.answer,
      canOverrule: true,
      question: (x, _) => [
        Text(x.item.verb,
            style: Theme.of(context)
                .textTheme
                .headlineMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        Text(x.en, style: TextStyle(color: t.textSecondary)),
        const SizedBox(height: 16),
        Text.rich(
            TextSpan(children: [
              TextSpan(text: x.item.before),
              TextSpan(text: '_____', style: TextStyle(color: t.accent)),
              TextSpan(text: ' (${x.item.given})', style: small),
              TextSpan(text: x.item.after),
            ]),
            style: big),
        Text(x.item.sentenceEn, style: small),
      ],
      answer: (x, typed, ok) => [
        Row(children: [
          Icon(ok ? Icons.check_circle : Icons.cancel,
              semanticLabel:
                  ok ? l.one('right', 'õige') : l.one('wrong', 'vale'),
              color: ok ? t.success : t.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: x.item.answers.join(' / '),
                  style: big.copyWith(fontWeight: FontWeight.w600)),
              if (!ok && typed.isNotEmpty) ...[
                const TextSpan(text: '   '),
                TextSpan(
                    text: typed,
                    style: small.copyWith(
                        decoration: TextDecoration.lineThrough)),
              ],
            ])),
          ),
        ]),
        const SizedBox(height: 8),
        // The rule in one line: helistama + kellele? · allative -le
        Text(
            [
              '${x.item.verb} + ${x.item.ask}',
              if (x.item.form(l) case final f?) f,
            ].join(' · '),
            style: TextStyle(color: t.accent, fontSize: 16)),
        const SizedBox(height: 8),
        TapText(x.item.sentence,
            english: x.item.sentenceEn,
            style: TextStyle(fontSize: 17, color: t.textPrimary),
            repo: repo.repo,
            tokens: t,
            l: l),
      ],
    );
  }
}
