import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../data/forms_repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/exam_dates.dart';
import '../../domain/l10n.dart';
import '../../domain/srs.dart';
import '../../domain/word_forms.dart';
import '../../domain/word_pace.dart';
import '../../theme/tokens.dart';
import '../shared/leave_guard.dart';
import '../shared/tap_text.dart' show KnownWord;
import '../speech/speech_config.dart';
import 'review_screen.dart';

enum _Filter { all, due, learning, mastered, own }

/// The deck at a glance: what is waiting, how far along, every word.
class VocabScreen extends StatefulWidget {
  final VocabRepo vocab;
  final RadaTokens tokens;
  final L10n l;

  /// Replaces the audio player in tests.
  final Future<void> Function(String text)? speak;

  const VocabScreen({
    super.key,
    required this.vocab,
    required this.tokens,
    required this.l,
    this.speak,
  });

  @override
  State<VocabScreen> createState() => _VocabScreenState();
}

class _VocabScreenState extends State<VocabScreen> {
  Speaker? _speaker;
  final _search = TextEditingController();
  List<VocabItem> _cards = [];
  DeckStats? _stats;
  late final _formsRepo = FormsRepo(widget.vocab.repo);
  Map<String, WordForms> _forms = const {};
  int _newPerDay = VocabRepo.defaultNewPerDay;
  bool _englishFirst = false;
  DateTime? _exam;
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _speaker?.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = widget.vocab.repo;
    final cards = await widget.vocab.all();
    final stats = await widget.vocab.stats();
    final forms = await _formsRepo.all();
    final perDay = await widget.vocab.newPerDay();
    final englishFirst = await repo.getSetting('vocab_english_first') == '1';
    final exam = (await repo.examPlan())?.examDate;
    if (!mounted) return;
    setState(() {
      _exam = exam;
      _cards = cards;
      _stats = stats;
      _forms = forms;
      _newPerDay = perDay;
      _englishFirst = englishFirst;
    });
  }

  Future<void> _speak(String text) async {
    final override = widget.speak;
    if (override != null) return override(text);
    final voice = await widget.vocab.repo.getSetting('tts_voice') ?? 'mari';
    await (_speaker ??= Speaker()).speak(text, voice: voice);
  }

  Future<void> _prepare(List<String> texts) async {
    if (widget.speak != null) return;
    final voice = await widget.vocab.repo.getSetting('tts_voice') ?? 'mari';
    if (!mounted) return;
    await (_speaker ??= Speaker())
        .prep
        .prepare([for (final text in texts) (text: text, voice: voice)]);
  }

  Future<void> _speakOrExplain(String text) async {
    try {
      await _speak(text);
    } catch (_) {
      _snack(widget.l.t(
          'No sound: this word needs the internet the first time.',
          'Heli puudub: esimesel korral on vaja internetti.'));
    }
  }

  void _snack(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _review() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReviewScreen(
        vocab: widget.vocab,
        tokens: widget.tokens,
        l: widget.l,
        speak: _speak,
        prepare: _prepare,
        englishFirst: _englishFirst,
      ),
    ));
    _load();
  }

  Future<void> _setPerDay(int n) async {
    await widget.vocab.repo.setSetting('vocab_new_per_day', '$n');
    _load();
  }

  Future<void> _setEnglishFirst(bool v) async {
    await widget.vocab.repo.setSetting('vocab_english_first', v ? '1' : '0');
    _load();
  }

  Future<void> _delete(VocabItem c) async {
    await widget.vocab.setDeleted(c, true);
    await _load();
    _snack(widget.l.t('Removed “${c.et}”', 'Eemaldatud: ${c.et}'),
        action: SnackBarAction(
          label: widget.l.short('Undo', 'Tagasi'),
          onPressed: () async {
            await widget.vocab.setDeleted(c, false);
            _load();
          },
        ));
  }

  Future<void> _edit([VocabItem? card]) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _CardDialog(
        l: widget.l,
        tokens: widget.tokens,
        card: card,
        known: card == null ? (et) => VocabRepo.cardFor(et, _cards) : null,
        onNext: (known) async {
          await widget.vocab.learnNext(known);
          _snack(widget.l.t('“${known.et}” comes next',
              'Järgmisena tuleb: ${known.et}'));
        },
        onSave: (et, en, exEt, exEn) => widget.vocab.save(
            existing: card, et: et, en: en, exampleEt: exEt, exampleEn: exEn),
        onDelete: card == null ? null : () => _delete(card),
      ),
    );
    _load();
  }

  Future<void> _about() {
    final l = widget.l;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('About these words', 'Nendest sõnadest')),
        content: Text([
          l.t('New words come from your course chapter first, then the most common ones: first up to level A2, then up to B1.',
              'Uued sõnad tulevad kõigepealt kursuse peatükist, siis sagedasemad sõnad: kõigepealt A2-, siis B1-taseme omad.'),
          l.t('The dates count on you learning new words every day. They say when each word has come up once; knowing it takes a few more weeks of reviews.',
              'Kuupäevad kehtivad, kui õpid uusi sõnu iga päev. Selleks ajaks on iga sõna korra ette tulnud; selgeks saab see mõne nädala kordamisega.'),
          l.t('The translations and sentences were written by AI for Rada. An automatic grammar check read them, a native speaker did not. Tap a word to correct it.',
              'Tõlked ja näitelaused kirjutas tehisintellekt. Neid on kontrollinud grammatikaprogramm, mitte emakeelne kõneleja. Vea parandamiseks puuduta sõna.'),
          'Eesti keele A1-, A2- ja B1-taseme sõnavara loend © Eesti Keele Instituut 2018 (CC BY 4.0). '
              '${l.one('Changed: Rada uses only the words, each once, and adds translations and sentences.', 'Muudetud: ainult sõnad, igaüks üks kord; tõlked ja laused on lisatud.')}',
        ].join('\n\n')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.short('Close', 'Sulge'))),
        ],
      ),
    );
  }

  List<VocabItem> get _visible {
    final q = _search.text.trim().toLowerCase();
    final now = DateTime.now();
    return _cards.where((c) {
      final keep = switch (_filter) {
        _Filter.all => true,
        _Filter.due => isDue(c.srs, now),
        _Filter.learning => !c.srs.isNew && !VocabRepo.isMastered(c),
        _Filter.mastered => VocabRepo.isMastered(c),
        _Filter.own => c.isOwn,
      };
      return keep &&
          (q.isEmpty ||
              c.et.toLowerCase().contains(q) ||
              c.en.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final stats = _stats;
    final visible = _visible;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('Words', 'Sõnad')),
        actions: [
          IconButton(
            tooltip: l.t('About these words', 'Nendest sõnadest'),
            icon: const Icon(Icons.info_outline),
            onPressed: _about,
          ),
          IconButton(
            tooltip: l.t('Add a word', 'Lisa sõna'),
            icon: const Icon(Icons.add),
            onPressed: _edit,
          ),
        ],
      ),
      body: stats == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                // The summary scrolls away with the words: with large text it
                // would leave no room for them.
                child: CustomScrollView(slivers: [
                  SliverToBoxAdapter(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: _summary(t, l, stats),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: l.t('Search', 'Otsi'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      for (final (f, en, et) in const [
                        (_Filter.all, 'All', 'Kõik'),
                        (_Filter.due, 'Due', 'Korrata'),
                        (_Filter.learning, 'Learning', 'Õpin'),
                        (_Filter.mastered, 'Mastered', 'Selged'),
                        (_Filter.own, 'Mine', 'Minu'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(l.mode == 'et' ? et : en),
                            selected: _filter == f,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                        ),
                    ]),
                  ),
                  ])),
                  if (visible.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                            child: Text(
                                l.t('No words here yet', 'Siin pole veel sõnu'),
                                style: TextStyle(color: t.textSecondary))),
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, i) => _row(t, l, visible[i]),
                    ),
                ]),
              ),
            ),
    );
  }

  Widget _summary(RadaTokens t, L10n l, DeckStats s) {
    Widget number(int n, String en, String et, Color color) => Expanded(
          child: Column(children: [
            Text('$n',
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w700, color: color)),
            Text(l.mode == 'et' ? et : en,
                style: TextStyle(fontSize: 12, color: t.textSecondary)),
          ]),
        );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Row(children: [
            number(s.due, 'due', 'korrata', s.due > 0 ? t.warning : t.success),
            number(s.fresh, 'new today', 'uut täna', t.accent),
            number(s.learned - s.mastered, 'learning', 'õpin', t.textPrimary),
            number(s.mastered, 'mastered', 'selged', t.success),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.style),
              label: Text(s.waiting == 0
                  ? l.t('All done for today', 'Tänaseks kõik')
                  : l.t(
                      'Review ${s.waiting} ${s.waiting == 1 ? 'word' : 'words'}', 'Korda ${s.waiting} sõna')),
              onPressed: s.waiting == 0 ? null : _review,
            ),
          ),
          Row(children: [
            Expanded(
              child: MergeSemantics(
                child: Row(children: [
                  Flexible(
                    child: Text(l.mode == 'et' ? 'Uut päevas' : 'New a day',
                        style: TextStyle(fontSize: 13, color: t.textSecondary)),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<int>(
                    value: _newPerDay,
                    underline: const SizedBox(),
                    items: [
                      for (final n
                          in {0, 5, 10, 15, 20, 30, _newPerDay}.toList()
                            ..sort())
                        DropdownMenuItem(value: n, child: Text('$n')),
                    ],
                    onChanged: (n) => n == null ? null : _setPerDay(n),
                  ),
                ]),
              ),
            ),
            MergeSemantics(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(l.mode == 'et' ? 'Inglise ees' : 'English first',
                    style: TextStyle(fontSize: 13, color: t.textSecondary)),
                Switch(value: _englishFirst, onChanged: _setEnglishFirst),
              ]),
            ),
          ]),
          ..._pace(t, l, s.left),
        ]),
      ),
    );
  }

  /// When all words will have come up, and what the exam date asks for.
  List<Widget> _pace(RadaTokens t, L10n l, WordsLeft left) {
    final now = DateTime.now();
    final et = l.mode == 'et';
    final style = TextStyle(fontSize: 13, color: t.textSecondary);
    if (left.b1 == 0) return const [];
    final a2 = allSeen(left.a2,
        today: left.today, perDay: _newPerDay, now: now);
    final b1 = allSeen(left.b1,
        today: left.today, perDay: _newPerDay, now: now);
    String at(DateTime d) => monthText(d, estonian: et);
    final seen = b1 == null || a2 == null
        ? l.one('No new words are coming. Choose a number above 0.',
            'Uusi sõnu ei tule. Vali nullist suurem arv.')
        : l.one(
            'All words seen: A2 ${left.a2 == 0 ? '✓' : at(a2)} · B1 ${at(b1)}',
            'Kõik sõnad nähtud: A2 ${left.a2 == 0 ? '✓' : at(a2)} · B1 ${at(b1)}');
    final exam = _exam;
    final advice = exam == null
        ? null
        : paceAdvice(left, perDay: _newPerDay, now: now, exam: exam);
    final day = exam == null ? '' : dayText(exam);
    String? text;
    if (advice != null) {
      final need = advice.need, needA2 = advice.needA2;
      text = switch (advice.kind) {
        PaceKind.onPace => l.one(
            'On pace: all of them a month before your exam ($day)',
            'Jõuad kõik läbi kuu aega enne eksamit ($day)'),
        PaceKind.faster => l.one(
            'All of them a month before your exam ($day): $need a day',
            'Kõik sõnad kuu aega enne eksamit ($day): $need uut sõna päevas'),
        PaceKind.tooLate => l.one(
            'Your exam is close ($day): reviewing now helps more than new words',
            'Eksam on lähedal ($day): kordamine aitab nüüd rohkem kui uued sõnad'),
        PaceKind.tooMany => [
            l.one(
                'All of them a month before your exam ($day) would take $need a day. That is too many, and you can pass without every word.',
                'Kõik sõnad kuu aega enne eksamit ($day) tähendaks $need uut sõna päevas. Seda on liiga palju ja eksami saab teha ka kõiki sõnu teadmata.'),
            if (left.a2 > 0)
              needA2 <= _newPerDay
                  ? l.one('Up to A2 you are on pace.', 'A2-taseme sõnad jõuad läbi.')
                  : l.one('Up to A2: $needA2 a day.', 'A2-ni: $needA2 päevas.'),
          ].join(' '),
      };
    }
    final use = advice?.use;
    return [
      Align(
          alignment: Alignment.centerLeft, child: Text(seen, style: style)),
      if (text != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(text, style: style),
              if (use != null)
                TextButton(
                  onPressed: () => _setPerDay(use),
                  child: Text(
                      l.one('Switch to $use a day', 'Vali $use päevas')),
                ),
            ],
          ),
        ),
    ];
  }

  Widget _row(RadaTokens t, L10n l, VocabItem c) {
    final now = DateTime.now();
    final srs = c.srs;
    final (label, color) = srs.isNew
        ? c.isNext
            ? (l.mode == 'et' ? 'järgmine' : 'next', t.accent)
            : (l.mode == 'et' ? 'uus' : 'new', t.textSecondary)
        : isDue(srs, now)
            ? (l.mode == 'et' ? 'korrata' : 'due', t.warning)
            : (
                intervalLabel(now, srs.due!, estonian: l.mode == 'et'),
                VocabRepo.isMastered(c) ? t.success : t.accent
              );
    return ListTile(
      dense: true,
      leading: IconButton(
        tooltip: l.t('Listen', 'Kuula'),
        icon: Icon(Icons.volume_up, size: 20, color: t.textSecondary),
        onPressed: () => _speakOrExplain(c.et),
      ),
      title: Text(c.et,
          style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.w600, color: t.textPrimary)),
      subtitle: Text(
          c.isCorrection
              ? '× ${c.prompt}${c.en.isEmpty ? '' : ' · ${c.en}'}'
              : [c.en, if (_forms[c.et] case final f?) f.line].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: t.textSecondary)),
      trailing: Text(label, style: TextStyle(color: color, fontSize: 12)),
      onTap: () => _edit(c),
    );
  }
}

class _CardDialog extends StatefulWidget {
  final L10n l;
  final RadaTokens tokens;
  final VocabItem? card;

  /// For a new word: the card that has it already.
  final VocabItem? Function(String et)? known;
  final Future<void> Function(VocabItem known) onNext;
  final Future<void> Function(String et, String en, String exEt, String exEn)
      onSave;
  final Future<void> Function()? onDelete;
  const _CardDialog(
      {required this.l,
      required this.tokens,
      this.card,
      this.known,
      required this.onNext,
      required this.onSave,
      this.onDelete});

  @override
  State<_CardDialog> createState() => _CardDialogState();
}

class _CardDialogState extends State<_CardDialog> {
  late final _et = TextEditingController(text: widget.card?.et);
  late final _en = TextEditingController(text: widget.card?.en);
  late final _exEt = TextEditingController(text: widget.card?.exampleEt);
  late final _exEn = TextEditingController(text: widget.card?.exampleEn);

  @override
  void dispose() {
    for (final c in [_et, _en, _exEt, _exEn]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _saving = false;

  bool get _changed =>
      _et.text != (widget.card?.et ?? '') ||
      _en.text != (widget.card?.en ?? '') ||
      _exEt.text != (widget.card?.exampleEt ?? '') ||
      _exEn.text != (widget.card?.exampleEn ?? '');

  Future<void> _save() => _close(
      () => widget.onSave(_et.text, _en.text, _exEt.text, _exEn.text));

  Future<void> _close(Future<void> Function() save) async {
    if (_saving) return;
    _saving = true;
    try {
      await save();
      if (mounted) Navigator.pop(context);
    } finally {
      _saving = false;
    }
  }

  // A correction may come without a reason; a word needs its meaning.
  bool get _valid =>
      _et.text.trim().isNotEmpty &&
      (_en.text.trim().isNotEmpty || (widget.card?.isCorrection ?? false));

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final known = widget.known?.call(_et.text);
    Widget field(TextEditingController c, String label, {bool focus = false}) =>
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TextField(
            controller: c,
            autofocus: focus,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
                isDense: true),
          ),
        );
    // A tap beside the window must not throw the text away.
    return LeaveGuard(
      unsaved: _changed,
      text: true,
      l: l,
      child: AlertDialog(
        title: Text(widget.card == null
            ? l.t('Add a word', 'Lisa sõna')
            : l.t('Edit word', 'Muuda sõna')),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              field(_et, 'Eesti', focus: widget.card == null),
              if (known != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: KnownWord(
                      card: known,
                      tokens: widget.tokens,
                      l: l,
                      onNext: () => _close(() => widget.onNext(known))),
                ),
              field(
                  _en,
                  widget.card?.isCorrection ?? false
                      ? l.t('Why', 'Miks')
                      : 'English'),
              field(_exEt, l.t('Example (Estonian)', 'Näide (eesti)')),
              field(_exEn, l.t('Example (English)', 'Näide (inglise)')),
            ]),
          ),
        ),
        actions: [
          if (widget.onDelete != null)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                widget.onDelete!();
              },
              child: Text(l.short('Remove', 'Eemalda')),
            ),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.short('Cancel', 'Loobu'))),
          FilledButton(
            onPressed: _valid ? _save : null,
            child: Text(known == null
                ? l.short('Save', 'Salvesta')
                : l.short('Save my own', 'Salvesta oma')),
          ),
        ],
      ),
    );
  }
}
