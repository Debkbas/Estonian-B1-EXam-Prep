import 'package:material_ui/material_ui.dart';

import '../../domain/l10n.dart';
import '../../domain/listening.dart';
import '../../theme/tokens.dart';

/// One question with its options; once checked, which was right.
class QuestionView extends StatelessWidget {
  final int number;
  final ListenQuestion question;
  final int? given;
  final bool checked;
  final RadaTokens tokens;
  final L10n l;
  final ValueChanged<int> onPick;
  const QuestionView(
      {super.key,
      required this.number,
      required this.question,
      required this.given,
      required this.checked,
      required this.tokens,
      required this.l,
      required this.onPick});

  (IconData, Color) _mark(int n) {
    final t = tokens;
    if (checked && n == question.answer) return (Icons.check_circle, t.success);
    if (n != given) return (Icons.radio_button_unchecked, t.textSecondary);
    return checked
        ? (Icons.cancel, t.warning)
        : (Icons.radio_button_checked, t.accent);
  }

  /// What the icon says, for a screen reader.
  String? _said(int n) => !checked
      ? null
      : n == question.answer
          ? l.one('right answer', 'õige vastus')
          : n == given
              ? l.one('your answer, wrong', 'sinu vastus, vale')
              : null;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$number. ${question.q}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final (n, o) in question.options.indexed)
            MergeSemantics(
              child: Semantics(
                inMutuallyExclusiveGroup: true,
                checked: n == given,
                child: InkWell(
                  onTap: checked ? null : () => onPick(n),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Icon(_mark(n).$1,
                          size: 20,
                          color: _mark(n).$2,
                          semanticLabel: _said(n)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(o)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class ResultView extends StatelessWidget {
  final ListenTask task;
  final List<int?> given;
  final RadaTokens tokens;
  final L10n l;
  final VoidCallback onAgain;
  const ResultView(
      {super.key,
      required this.task,
      required this.given,
      required this.tokens,
      required this.l,
      required this.onAgain});

  @override
  Widget build(BuildContext context) {
    final right = rightAnswers(task, given);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          l.t('$right of ${task.questions.length} right',
              'Õigeid: $right/${task.questions.length}'),
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.short('Close', 'Sulge'))),
        TextButton(
            onPressed: onAgain, child: Text(l.short('Do it again', 'Uuesti'))),
      ]),
    ]);
  }
}
