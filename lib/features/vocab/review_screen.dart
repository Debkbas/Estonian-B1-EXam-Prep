import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../data/db.dart';
import '../../data/forms_repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/srs.dart';
import '../../domain/word_forms.dart';
import '../../theme/tokens.dart';
import '../shared/tap_text.dart';
import 'card_time.dart';

/// One review sitting (spec §4.3). Phone: big thumb-reach buttons.
/// Mac: space shows the answer, 1–4 grade it, Z undoes, S speaks.
class ReviewScreen extends StatefulWidget {
  final VocabRepo vocab;
  final RadaTokens tokens;
  final L10n l;

  /// Reads Estonian aloud; throws when offline and not cached yet.
  final Future<void> Function(String text) speak;

  /// Fetches the sound of the next cards.
  final void Function(List<String> texts)? prepare;

  /// Show English first and ask for the Estonian.
  final bool englishFirst;

  /// After a break: all waiting reviews, not only today's portion.
  final bool everything;

  const ReviewScreen({
    super.key,
    required this.vocab,
    required this.tokens,
    required this.l,
    required this.speak,
    this.prepare,
    this.englishFirst = false,
    this.everything = false,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  List<VocabItem>? _queue;
  Map<String, WordForms> _forms = const {};
  final List<
          ({GradedCard card, List<VocabItem> queue, bool missed, bool claimed})>
      _history = [];
  Map<Grade, SrsState>? _outcomes; // set once the answer is shown
  late final _time = CardTime(widget.vocab.repo);
  bool _busy = false;
  String? _speakError;

  @override
  void initState() {
    super.initState();
    FormsRepo(widget.vocab.repo).all().then((forms) {
      if (mounted) setState(() => _forms = forms);
    });
    widget.vocab.session(everything: widget.everything).then((cards) {
      if (mounted) setState(() => _queue = List.of(cards));
      _time.shown();
      _prepare();
    });
  }

  void _prepare() =>
      widget.prepare?.call([for (final c in (_queue ?? []).take(4)) c.et]);

  int get _done => _history.length;

  VocabItem? get _card =>
      _queue == null || _queue!.isEmpty ? null : _queue!.first;

  void _reveal() {
    final card = _card;
    if (card == null || _outcomes != null) return;
    setState(() => _outcomes = outcomes(card.srs, DateTime.now()));
  }

  /// A new word that the learner knows already: another one takes its place.
  Future<void> _claim() async {
    final card = _card;
    if (card == null || !card.srs.isNew || card.isCorrection || _busy) return;
    _busy = true;
    try {
      final before = List.of(_queue!);
      final graded = await widget.vocab.claim(card);
      await _time.answered();
      final session = await widget.vocab.session();
      if (!mounted) return;
      final had = {for (final c in before) c.id};
      setState(() {
        _history.add(
            (card: graded, queue: before, missed: false, claimed: true));
        _queue!.removeAt(0);
        _queue!.addAll(
            session.where((c) => c.srs.isNew && !had.contains(c.id)));
        _outcomes = null;
        _speakError = null;
        _time.shown();
      });
      _prepare();
    } finally {
      _busy = false;
    }
  }

  Future<void> _grade(Grade g) async {
    final card = _card;
    final next = _outcomes?[g];
    if (card == null || next == null || _busy) return;
    _busy = true;
    try {
      final before = List.of(_queue!);
      final graded = await widget.vocab.grade(card, g, next);
      await _time.answered();
      final updated = await widget.vocab.byId(card.id);
      if (!mounted) return;
      setState(() {
        _history.add((
          card: graded,
          queue: before,
          missed: g == Grade.again,
          claimed: false
        ));
        _queue!.removeAt(0);
        // Still in the minute-spaced steps: comes back later this sitting.
        if (!next.isKnown && updated != null) _queue!.add(updated);
        _outcomes = null;
        _speakError = null;
        _time.shown();
      });
      _prepare();
    } finally {
      _busy = false;
    }
  }

  Future<void> _undo() async {
    if (_history.isEmpty || _busy) return;
    _busy = true;
    try {
      final last = _history.removeLast();
      await widget.vocab.undo(last.card);
      if (!mounted) return;
      setState(() {
        _queue = last.queue;
        _outcomes = null;
        _time.shown();
      });
    } finally {
      _busy = false;
    }
  }

  Future<void> _speak(String text) async {
    setState(() => _speakError = null);
    try {
      await widget.speak(text);
    } catch (_) {
      if (!mounted) return;
      setState(() => _speakError = widget.l.t(
          'No sound: this word needs the internet the first time.',
          'Heli puudub: esimesel korral on vaja internetti.'));
    }
  }

  Future<void> _leave() async {
    await _time.leave();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final queue = _queue;
    final card = _card;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): _reveal,
          const SingleActivator(LogicalKeyboardKey.enter): _reveal,
          const SingleActivator(LogicalKeyboardKey.digit1): () =>
              _grade(Grade.again),
          const SingleActivator(LogicalKeyboardKey.digit2): () =>
              _grade(Grade.hard),
          const SingleActivator(LogicalKeyboardKey.digit3): () =>
              _grade(Grade.good),
          const SingleActivator(LogicalKeyboardKey.digit4): () =>
              _grade(Grade.easy),
          const SingleActivator(LogicalKeyboardKey.keyZ): _undo,
          const SingleActivator(LogicalKeyboardKey.keyK): _claim,
          const SingleActivator(LogicalKeyboardKey.keyS): () {
            if (card != null && _estonianVisible(card)) _speak(card.et);
          },
        },
        child: Focus(
          autofocus: true,
          includeSemantics: false,
          child: Scaffold(
            appBar: AppBar(
              title: Text(l.t('Review', 'Kordamine')),
              actions: [
                IconButton(
                  tooltip: l.t('Undo last answer (Z)', 'Võta tagasi (Z)'),
                  icon: const Icon(Icons.undo),
                  onPressed: _history.isEmpty ? null : _undo,
                ),
              ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(4),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: queue == null
                      ? 0
                      : (_done + queue.length == 0
                          ? 1
                          : _done / (_done + queue.length)),
                  color: t.accent,
                  backgroundColor: t.surfaceAlt,
                ),
              ),
            ),
            body: SafeArea(
              child: queue == null
                  ? const Center(child: CircularProgressIndicator())
                  : card == null
                      ? _finished(t, l)
                      : _cardView(t, l, card),
            ),
          ),
        ),
      ),
    );
  }

  bool _estonianVisible(VocabItem c) =>
      _outcomes != null || (!widget.englishFirst && !c.isCorrection);

  Widget _cardView(RadaTokens t, L10n l, VocabItem c) {
    final shown = _outcomes != null;
    final secondary = TextStyle(color: t.textSecondary, fontSize: 14);
    final word = Theme.of(context)
        .textTheme
        .headlineMedium
        ?.copyWith(fontWeight: FontWeight.w600, color: t.textPrimary);

    // The button belongs next to the words it reads out.
    final estonianOnBack = c.isCorrection || widget.englishFirst;
    final listen = IconButton(
      tooltip: l.t('Listen (S)', 'Kuula (S)'),
      icon: Icon(Icons.volume_up, color: t.accent),
      onPressed: () => _speak(c.et),
    );

    final front = <Widget>[
      if (c.isCorrection) ...[
        Text(l.t('Fix this sentence', 'Paranda lause'), style: secondary),
        const SizedBox(height: 12),
        Text(c.prompt!, textAlign: TextAlign.center, style: word),
      ] else if (widget.englishFirst) ...[
        Text(l.t('In Estonian?', 'Eesti keeles?'), style: secondary),
        const SizedBox(height: 12),
        Text(c.en, textAlign: TextAlign.center, style: word),
      ] else
        Text(c.et, textAlign: TextAlign.center, style: word),
    ];

    final back = <Widget>[
      const SizedBox(height: 16),
      Divider(color: t.textSecondary.withValues(alpha: 0.3)),
      const SizedBox(height: 16),
      if (estonianOnBack) ...[
        Text(c.et,
            textAlign: TextAlign.center,
            style: word?.copyWith(color: t.accent)),
        listen,
      ] else
        Text(c.en,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, color: t.textPrimary)),
      if (_forms[c.et] case final f?) ...[
        const SizedBox(height: 8),
        Text(f.line,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, color: t.accent)),
      ],
      if (c.isCorrection && c.en.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(c.en, textAlign: TextAlign.center, style: secondary),
      ],
      if (c.source == 'correction-local') ...[
        const SizedBox(height: 8),
        Text(
            l.t('Corrected automatically — not verified',
                'Automaatne parandus — kontrollimata'),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.warning, fontSize: 13)),
      ],
      if (c.exampleEt != null) ...[
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
              TapText(c.exampleEt!,
                  english: c.exampleEn,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, color: t.textPrimary),
                  repo: widget.vocab.repo,
                  tokens: t,
                  l: l),
              if (c.exampleEn != null)
                Text(c.exampleEn!,
                    textAlign: TextAlign.center, style: secondary),
              IconButton(
                tooltip: l.t('Listen to the example', 'Kuula näidet'),
                icon: Icon(Icons.volume_up, size: 20, color: t.accent),
                onPressed: () => _speak(c.exampleEt!),
              ),
            ]),
        ),
      ],
    ];

    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true, // the button below does the same
            onTap: _reveal,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    children: [
                      ...front,
                      if (!estonianOnBack) listen,
                      if (_speakError != null)
                        Text(_speakError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: t.warning, fontSize: 13)),
                      if (shown) ...back,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (c.srs.isNew && !c.isCorrection)
                Tooltip(
                  message: l.t('Known before (K)', 'Varem teada (K)'),
                  child: TextButton(
                    onPressed: _claim,
                    child: Text(l.t(
                        'I know this word already', 'Tean seda sõna juba')),
                  ),
                ),
              if (shown)
                _gradeButtons(t, l)
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(
                      minWidth: double.infinity, minHeight: 56),
                  child: FilledButton(
                    onPressed: _reveal,
                    child: Text(l.t('Show answer', 'Näita vastust')),
                  ),
                ),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _gradeButtons(RadaTokens t, L10n l) {
    final now = DateTime.now();
    Widget button(Grade g, String en, String et, Color color) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: color,
                  side: BorderSide(color: color.withValues(alpha: 0.6)),
                ),
                onPressed: () => _grade(g),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l.mode == 'et' ? et : en,
                        maxLines: 1,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                        intervalLabel(now, _outcomes![g]!.due!,
                            estonian: l.mode == 'et'),
                        style: TextStyle(color: t.textSecondary, fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        );
    return Row(children: [
      button(Grade.again, 'Again', 'Uuesti', t.warning),
      button(Grade.hard, 'Hard', 'Raske', t.textPrimary),
      button(Grade.good, 'Good', 'Hea', t.accent),
      button(Grade.easy, 'Easy', 'Lihtne', t.success),
    ]);
  }

  Widget _finished(RadaTokens t, L10n l) {
    final answers = _history.where((h) => !h.claimed).length;
    final right = _history.where((h) => !h.claimed && !h.missed).length;
    final claimed = _done - answers;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, size: 48, color: t.success),
            const SizedBox(height: 12),
            Text(
                _done == 0
                    ? l.t('Nothing to review right now',
                        'Praegu pole midagi korrata')
                    : l.t('Done for today', 'Tänaseks valmis'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge),
            if (answers > 0) ...[
              const SizedBox(height: 4),
              Text(
                  l.t('$right of $answers ${answers == 1 ? 'answer' : 'answers'} remembered',
                      '$answers vastusest $right meeles'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.textSecondary)),
            ],
            if (claimed > 0) ...[
              const SizedBox(height: 4),
              Text(
                  l.t('$claimed known already', '$claimed juba teada'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.textSecondary)),
            ],
            const SizedBox(height: 20),
            FilledButton(
                onPressed: _leave, child: Text(l.short('Close', 'Sulge'))),
          ],
        ),
      ),
    );
  }
}
