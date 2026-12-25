import 'package:material_ui/material_ui.dart';

import '../../data/mistake_repo.dart';
import '../../data/repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/corrections.dart';
import '../../domain/l10n.dart';
import '../../services/llm_service.dart';
import '../../services/tartu_nlp.dart';
import '../../theme/tokens.dart';
import '../shared/tap_text.dart';
import 'correction_list.dart';
import 'hub_client.dart';
import 'speech_config.dart';

const _writeSystem = '''
You grade Estonian B1 exam writing (short message or personal letter).
Grade against the official B1 criteria: task completion, vocabulary range,
grammar accuracy, coherence. The expected length is about 50 words for a message and 100 for a letter.
Answer in English with this structure:
SCORE: n/25
STRENGTHS: 1-2 bullets
CORRECTIONS: one per line, exactly like this: original → corrected (short reason)
IMPROVED VERSION: the student's letter rewritten at a strong B1 level (in Estonian)
''';

/// The two ways to check an Estonian text: grammar from the University of
/// Tartu, which needs no key, and full feedback from the learner's own model.
class LetterCheck extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig config;
  final String task;
  final String text;
  final TartuNlp nlp;

  /// Called when a check begins, and with its result ('tartu', 'cloud' or
  /// 'local' as [backend]).
  final VoidCallback? onStart;
  final Future<void> Function(String backend, String feedback)? onDone;

  const LetterCheck({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.config,
    required this.task,
    required this.text,
    this.nlp = const TartuNlp(),
    this.onStart,
    this.onDone,
  });

  @override
  State<LetterCheck> createState() => _LetterCheckState();
}

class _LetterCheckState extends State<LetterCheck> {
  bool _busy = false;
  String? _error;
  List<Correction>? _grammar;
  String? _feedback;

  /// Whether [_feedback] is Claude's; the settings may change afterwards.
  bool _verified = false;

  /// The text the grammar result belongs to.
  String? _checked;

  int get _words =>
      widget.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

  Future<void> _run(Future<(String, String)> Function() check) async {
    widget.onStart?.call();
    // It holds the letter as it is now, which may change during the check.
    final done = widget.onDone;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final (backend, result) = await check();
      await done?.call(backend, result);
    } catch (e) {
      _error = hubMessage(e, widget.l);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _checkGrammar() => _run(() async {
        final text = widget.text;
        final found = await widget.nlp.grammar(text);
        _grammar = found;
        _checked = text;
        await MistakeRepo(widget.repo)
            .collect(found, source: 'letter', verified: false);
        return ('tartu', found.join('\n'));
      });

  Future<void> _getFeedback() => _run(() async {
        final llm = widget.config.llm;
        final reply = await llm.chat(system: _writeSystem, messages: [
          ChatMsg('user',
              'Task: ${widget.task}\n\nStudent letter:\n${widget.text}'),
        ]);
        _feedback = reply;
        _verified = llm.backendLabel == 'cloud';
        await MistakeRepo(widget.repo).collect(
            parseCorrections(correctionsSection(reply)),
            source: 'letter',
            verified: llm.backendLabel == 'cloud');
        return (llm.backendLabel, reply);
      });

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final small = TextStyle(color: t.textSecondary, fontSize: 12);
    final grammar = _grammar;
    final feedback = _feedback;
    final corrections = feedback == null
        ? const <Correction>[]
        : parseCorrections(correctionsSection(feedback));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.spellcheck, size: 18),
            label: Text(l.short('Check grammar', 'Grammatika')),
            onPressed: _busy || _words < 3 ? null : _checkGrammar,
          ),
          FilledButton.icon(
            icon: const Icon(Icons.school, size: 18),
            label: Text(l.short('Get feedback', 'Tagasiside')),
            onPressed: _busy || _words < 20 ? null : _getFeedback,
          ),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
              l.t('The grammar check is free and sends your text to the University of Tartu. Feedback uses your own model.',
                  'Grammatika kontrolliks saadetakse tekst Tartu Ülikooli.'),
              style: small),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.red)),
        if (grammar != null)
          _card([
            Text(l.t('Grammar', 'Grammatika'),
                style: Theme.of(context).textTheme.titleSmall),
            if (_checked != widget.text)
              Text(
                  l.t('You have changed the text since this check',
                      'Tekst on pärast kontrolli muutunud'),
                  style: TextStyle(color: t.warning, fontSize: 12)),
            if (grammar.isEmpty)
              Text(l.t('No mistakes found', 'Vigu ei leitud'))
            else
              CorrectionList(
                key: ValueKey(_checked),
                corrections: grammar,
                vocab: VocabRepo(widget.repo),
                tokens: t,
                l: l,
                verified: false,
              ),
            Text(
                l.t('An automatic check: it can miss mistakes or change something that was right.',
                    'Automaatne kontroll võib eksida.'),
                style: small),
          ]),
        if (corrections.isNotEmpty)
          _card([
            Text(l.t('Corrections', 'Parandused'),
                style: Theme.of(context).textTheme.titleSmall),
            CorrectionList(
              key: ValueKey(feedback),
              corrections: corrections,
              vocab: VocabRepo(widget.repo),
              tokens: t,
              l: l,
              verified: _verified,
            ),
          ]),
        if (feedback != null)
          _card([
            SelectableText(feedback,
                contextMenuBuilder:
                    translateMenu(widget.repo, t, l, widget.nlp)),
          ]),
      ],
    );
  }

  Widget _card(List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children),
        ),
      );
}
