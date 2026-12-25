import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../data/repo.dart';
import '../../data/seed_loader.dart' show commonWords;
import '../../data/vocab_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/words.dart';
import '../../services/tartu_nlp.dart';
import '../../theme/tokens.dart';

/// Estonian text that explains itself: tap a word for its sentence in English
/// and to put the word into the deck.
class TapText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final TartuNlp nlp;

  /// The English, where Rada already has it.
  final String? english;

  const TapText(
    this.text, {
    super.key,
    this.style,
    this.textAlign = TextAlign.start,
    required this.repo,
    required this.tokens,
    required this.l,
    this.nlp = const TartuNlp(),
    this.english,
  });

  @override
  State<TapText> createState() => _TapTextState();
}

class _TapTextState extends State<TapText> {
  final _key = GlobalKey();

  void _tapped(TapUpDetails d) {
    final box = _key.currentContext?.findRenderObject();
    if (box is! RenderParagraph) return;
    final offset = box.getPositionForOffset(d.localPosition).offset;
    final word = wordAt(widget.text, offset);
    showTranslation(context,
        sentence: widget.english == null
            ? sentenceAt(widget.text, offset)
            : widget.text,
        english: widget.english,
        word: word,
        repo: widget.repo,
        tokens: widget.tokens,
        l: widget.l,
        nlp: widget.nlp);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTapUp: _tapped,
          child: Text(widget.text,
              key: _key, textAlign: widget.textAlign, style: widget.style),
        ),
      );
}

/// Adds "Translate" to the menu of selected text.
EditableTextContextMenuBuilder translateMenu(
        Repo repo, RadaTokens tokens, L10n l, TartuNlp nlp) =>
    (context, field) {
      final value = field.textEditingValue;
      final selected = value.selection.isValid
          ? value.selection.textInside(value.text).trim()
          : '';
      return AdaptiveTextSelectionToolbar.buttonItems(
        anchors: field.contextMenuAnchors,
        buttonItems: [
          if (selected.isNotEmpty && selected.length <= 500)
            ContextMenuButtonItem(
              label: l.short('Translate', 'Tõlgi'),
              onPressed: () {
                field.hideToolbar();
                showTranslation(field.context,
                    sentence: selected,
                    word: selected.contains(RegExp(r'\s')) ? null : selected,
                    repo: repo,
                    tokens: tokens,
                    l: l,
                    nlp: nlp);
              },
            ),
          ...field.contextMenuButtonItems,
        ],
      );
    };

Future<void> showTranslation(
  BuildContext context, {
  required String sentence,
  String? english,
  String? word,
  required Repo repo,
  required RadaTokens tokens,
  required L10n l,
  TartuNlp nlp = const TartuNlp(),
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TranslationSheet(
          sentence: sentence,
          english: english,
          word: word,
          vocab: VocabRepo(repo),
          tokens: tokens,
          l: l,
          nlp: nlp),
    );

class _TranslationSheet extends StatefulWidget {
  final String sentence;
  final String? english, word;
  final VocabRepo vocab;
  final RadaTokens tokens;
  final L10n l;
  final TartuNlp nlp;
  const _TranslationSheet(
      {required this.sentence,
      required this.english,
      required this.word,
      required this.vocab,
      required this.tokens,
      required this.l,
      required this.nlp});

  @override
  State<_TranslationSheet> createState() => _TranslationSheetState();
}

class _TranslationSheetState extends State<_TranslationSheet> {
  late final _et = TextEditingController(text: widget.word);
  final _en = TextEditingController();
  late String? _english = widget.english;
  String? _error;
  VocabItem? _known;
  bool _saved = false, _saving = false;

  @override
  void initState() {
    super.initState();
    _sentence();
    _word();
  }

  @override
  void dispose() {
    _et.dispose();
    _en.dispose();
    super.dispose();
  }

  Future<void> _sentence() async {
    if (_english != null) return;
    setState(() => _error = null);
    try {
      final english = await widget.nlp.translate(widget.sentence);
      if (mounted) setState(() => _english = english);
    } catch (_) {
      if (mounted) {
        setState(() => _error = widget.l.t(
            'No translation: check your internet and try again',
            'Tõlget ei saanud: kontrolli internetti'));
      }
    }
  }

  Future<void> _word() async {
    final word = widget.word;
    if (word == null) return;
    final cards = await widget.vocab.all();
    final known = cards
        .where((c) =>
            !c.isCorrection && c.et.toLowerCase() == word.toLowerCase())
        .firstOrNull;
    if (!mounted) return;
    if (known != null) {
      // A common word whose turn may be months away can be added to come next.
      if (commonWords.contains(known.chapterId) && known.srs.isNew) {
        if (_en.text.isEmpty) setState(() => _en.text = known.en);
      } else {
        setState(() => _known = known);
      }
      return;
    }
    if (word == widget.sentence) return; // the sentence is the translation
    try {
      final english = await widget.nlp.translate(word);
      // Never over what the learner has typed meanwhile.
      if (mounted && _en.text.isEmpty) {
        setState(() => _en.text =
            english.replaceAll(RegExp(r'[.!]$'), ''));
      }
    } catch (_) {} // the sentence says that the service cannot be reached
  }

  Future<void> _save() async {
    if (_saving || _saved) return;
    _saving = true;
    final whole = widget.sentence == widget.word;
    try {
      await widget.vocab.save(
        et: _et.text,
        en: _en.text,
        exampleEt: whole ? null : widget.sentence,
        exampleEn: whole ? null : _english,
      );
    } finally {
      _saving = false;
    }
    if (mounted) setState(() => _saved = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final small = TextStyle(color: t.textSecondary, fontSize: 12);
    final known = _known;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.sentence,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: t.textPrimary)),
            const SizedBox(height: 6),
            if (_error != null)
              Row(children: [
                Expanded(
                    child: Text(_error!, style: TextStyle(color: t.warning))),
                IconButton(
                    tooltip: l.t('Try again', 'Proovi uuesti'),
                    icon: const Icon(Icons.refresh),
                    onPressed: () {
                      _sentence();
                      _word();
                    }),
              ])
            else if (_english == null)
              const LinearProgressIndicator()
            else
              Text(_english!, style: TextStyle(color: t.textPrimary)),
            if (widget.word != null) ...[
              const Divider(height: 28),
              if (known != null)
                Row(children: [
                  Icon(Icons.check_circle, size: 20, color: t.success),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${known.et}: ${known.en}')),
                  Text(l.short('In your words', 'Sinu sõnades'), style: small),
                ])
              else if (_saved)
                Row(children: [
                  Icon(Icons.check_circle, size: 20, color: t.success),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(l.t('Added to your words',
                          'Lisatud sinu sõnadesse'))),
                ])
              else ...[
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _et,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          labelText: 'Eesti',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _en,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          labelText: 'English',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 4),
                Text(
                    l.t('A word translated alone is often off. Check it against the sentence, and change it to the dictionary form if you like.',
                        'Üksiku sõna tõlge võib eksida. Võrdle lausega.'),
                    style: small),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.playlist_add, size: 18),
                    label: Text(l.short('Add to my words', 'Lisa sõnadesse')),
                    onPressed:
                        _et.text.trim().isEmpty || _en.text.trim().isEmpty
                            ? null
                            : _save,
                  ),
                ),
              ],
            ],
            // Also with the English at hand, a new word is sent on its own.
            if (widget.english == null ||
                (widget.word != null &&
                    widget.word != widget.sentence &&
                    known == null))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                    l.t('Translated by the University of Tartu, which receives this text.',
                        'Tõlgib Tartu Ülikool, kuhu see tekst saadetakse.'),
                    style: small),
              ),
          ],
        ),
      ),
    );
  }
}
