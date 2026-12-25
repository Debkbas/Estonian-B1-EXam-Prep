import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../data/vocab_repo.dart';
import '../../domain/l10n.dart';
import '../../theme/tokens.dart';
import 'card_time.dart';

/// Goes through the coming words one by one: known ones take no place among
/// the day's new words. Every answer is saved at once, so stopping is fine.
/// Mac: → I know it, ← learn it, space shows the meaning, Z undoes, S speaks.
class KnownCheckScreen extends StatefulWidget {
  final VocabRepo vocab;
  final RadaTokens tokens;
  final L10n l;
  final Future<void> Function(String text) speak;

  const KnownCheckScreen({
    super.key,
    required this.vocab,
    required this.tokens,
    required this.l,
    required this.speak,
  });

  @override
  State<KnownCheckScreen> createState() => _KnownCheckScreenState();
}

class _KnownCheckScreenState extends State<KnownCheckScreen> {
  List<VocabItem>? _words;

  /// One entry per word gone through; null for one to learn.
  final List<GradedCard?> _answers = [];
  bool _shown = false;
  bool _busy = false;
  bool _silent = false;
  late final _time = CardTime(widget.vocab.repo);

  /// A double tap must not answer for the next word as well.
  Timer? _pause;
  static const _settle = Duration(milliseconds: 250);

  @override
  void initState() {
    super.initState();
    widget.vocab.unchecked().then((words) {
      if (mounted) setState(() => _words = words);
      _time.shown();
    });
  }

  @override
  void dispose() {
    _pause?.cancel();
    super.dispose();
  }

  VocabItem? get _word =>
      _answers.length < (_words?.length ?? 0) ? _words![_answers.length] : null;

  Future<void> _step(Future<void> Function() change) async {
    if (_busy || (_pause?.isActive ?? false)) return;
    _busy = true;
    try {
      await change();
      if (!mounted) return;
      setState(() {
        _shown = false;
        _silent = false;
      });
      _pause = Timer(_settle, () {});
      _time.shown();
    } finally {
      _busy = false;
    }
  }

  Future<void> _answer({required bool known}) => _step(() async {
        final word = _word;
        if (word == null) return;
        GradedCard? claimed;
        if (known) {
          claimed = await widget.vocab.claim(word);
        } else {
          await widget.vocab.mark(word, learnSource);
        }
        _answers.add(claimed);
        await _time.answered();
      });

  Future<void> _undo() => _step(() async {
        if (_answers.isEmpty) return;
        final claimed = _answers.last;
        final word = _words![_answers.length - 1];
        if (claimed == null) {
          await widget.vocab.mark(word, word.source);
        } else {
          await widget.vocab.undo(claimed);
        }
        _answers.removeLast();
      });

  Future<void> _speak() async {
    final word = _word;
    if (word == null) return;
    setState(() => _silent = false);
    try {
      await widget.speak(word.et);
    } catch (_) {
      if (mounted) setState(() => _silent = true);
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
    final words = _words;
    final word = _word;
    void show() => setState(() => _shown = true);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _answer(known: true),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _answer(known: false),
          const SingleActivator(LogicalKeyboardKey.space): show,
          const SingleActivator(LogicalKeyboardKey.keyZ): _undo,
          const SingleActivator(LogicalKeyboardKey.keyS): _speak,
        },
        child: Focus(
          autofocus: true,
          includeSemantics: false,
          child: Scaffold(
            appBar: AppBar(
              title: Text(l.one('Quick check', 'Kiirkontroll')),
              actions: [
                IconButton(
                  tooltip: l.t('Undo last answer (Z)', 'Võta tagasi (Z)'),
                  icon: const Icon(Icons.undo),
                  onPressed: _answers.isEmpty ? null : _undo,
                ),
              ],
            ),
            body: SafeArea(
              child: words == null
                  ? const Center(child: CircularProgressIndicator())
                  : word == null
                      ? _finished(t, l)
                      : _ask(t, l, word, show),
            ),
          ),
        ),
      ),
    );
  }

  String _count(L10n l) {
    final known = _answers.whereType<GradedCard>().length;
    final learn = _answers.length - known;
    return l.one(
        'Known: $known · to learn: $learn', 'Tuttavaid: $known · õppida: $learn');
  }

  Widget _ask(RadaTokens t, L10n l, VocabItem c, VoidCallback show) {
    final secondary = TextStyle(color: t.textSecondary, fontSize: 14);
    final left = _words!.length - _answers.length;
    return Column(children: [
      Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true, // the button below does the same
          onTap: show,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(children: [
                  Text(
                      _answers.isEmpty
                          ? l.t('Do you know these words? Stop whenever you like: every answer is saved.',
                              'Kas tead neid sõnu? Lõpeta, millal soovid: iga vastus salvestatakse.')
                          : _count(l),
                      textAlign: TextAlign.center,
                      style: secondary),
                  const SizedBox(height: 28),
                  Text(c.et,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w600, color: t.textPrimary)),
                  IconButton(
                    tooltip: l.t('Listen (S)', 'Kuula (S)'),
                    icon: Icon(Icons.volume_up, color: t.accent),
                    onPressed: _speak,
                  ),
                  if (_silent)
                    Text(
                        l.t('No sound: this word needs the internet the first time.',
                            'Heli puudub: esimesel korral on vaja internetti.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: t.warning, fontSize: 13)),
                  if (_shown) ...[
                    const SizedBox(height: 8),
                    Text(c.en,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 20, color: t.textPrimary)),
                    if (c.exampleEt != null) ...[
                      const SizedBox(height: 16),
                      Text(c.exampleEt!,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 17, color: t.textPrimary)),
                    ],
                    if (c.exampleEn != null)
                      Text(c.exampleEn!,
                          textAlign: TextAlign.center, style: secondary),
                  ] else
                    TextButton(
                        onPressed: show,
                        child: Text(l.t('Show the meaning', 'Näita tähendust'))),
                ]),
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(children: [
            Row(children: [
              for (final known in [false, true])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: known
                          ? FilledButton(
                              onPressed: () => _answer(known: true),
                              child: Text(l.short('I know it', 'Tean'),
                                  textAlign: TextAlign.center))
                          : OutlinedButton(
                              onPressed: () => _answer(known: false),
                              child: Text(l.short('Learn it', 'Õpin'),
                                  textAlign: TextAlign.center)),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Text(
                l.t('$left ${left == 1 ? 'word' : 'words'} left',
                    '$left sõna jäänud'),
                style: TextStyle(color: t.textSecondary, fontSize: 12)),
          ]),
        ),
      ),
    ]);
  }

  Widget _finished(RadaTokens t, L10n l) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(children: [
            Icon(Icons.check_circle, size: 48, color: t.success),
            const SizedBox(height: 12),
            Text(l.t('No more words to check', 'Rohkem sõnu kontrollida pole'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(_count(l),
                textAlign: TextAlign.center,
                style: TextStyle(color: t.textSecondary)),
            const SizedBox(height: 20),
            FilledButton(
                onPressed: _leave, child: Text(l.short('Close', 'Sulge'))),
          ]),
        ),
      );
}
