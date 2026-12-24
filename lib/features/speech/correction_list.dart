import 'package:material_ui/material_ui.dart';

import '../../data/vocab_repo.dart';
import '../../domain/corrections.dart';
import '../../domain/l10n.dart';
import '../../theme/tokens.dart';

/// Tutor corrections with a one-tap "add to my words" (spec §6.4). The learner
/// chooses, because a wrong correction repeated for weeks does real harm.
class CorrectionList extends StatefulWidget {
  final List<Correction> corrections;
  final VocabRepo vocab;
  final RadaTokens tokens;
  final L10n l;

  /// False for local models, whose Estonian corrections are unreliable.
  final bool verified;

  const CorrectionList({
    super.key,
    required this.corrections,
    required this.vocab,
    required this.tokens,
    required this.l,
    required this.verified,
  });

  @override
  State<CorrectionList> createState() => _CorrectionListState();
}

class _CorrectionListState extends State<CorrectionList> {
  final Set<Correction> _added = {};

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    for (final c in widget.corrections) {
      if (await widget.vocab.hasCorrection(c) && mounted) {
        setState(() => _added.add(c));
      }
    }
  }

  Future<void> _add(Correction c) async {
    await widget.vocab.addCorrection(c, verified: widget.verified);
    if (mounted) setState(() => _added.add(c));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    return Column(
      children: [
        for (final c in widget.corrections)
          Row(children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: c.original,
                      style: const TextStyle(
                          decoration: TextDecoration.lineThrough)),
                  const TextSpan(text: '  →  '),
                  TextSpan(
                      text: c.corrected,
                      style: TextStyle(
                          color: t.textPrimary, fontWeight: FontWeight.w600)),
                  if (c.reason.isNotEmpty) TextSpan(text: '\n${c.reason}'),
                ]),
                style: TextStyle(color: t.textSecondary, fontSize: 13),
              ),
            ),
            IconButton(
              tooltip: _added.contains(c)
                  ? widget.l.t('In your words', 'Sinu sõnades')
                  : widget.l.t('Add to my words', 'Lisa minu sõnadesse'),
              icon: Icon(
                  _added.contains(c) ? Icons.check : Icons.playlist_add,
                  size: 20,
                  color: _added.contains(c) ? t.success : t.accent),
              onPressed: _added.contains(c) ? null : () => _add(c),
            ),
          ]),
      ],
    );
  }
}
