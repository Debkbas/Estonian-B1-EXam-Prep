import 'package:material_ui/material_ui.dart';

import '../../data/db.dart' show VocabItem;
import '../../data/practice_repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/missions.dart';
import '../../services/tartu_nlp.dart';
import '../../theme/tokens.dart';
import '../shared/leave_guard.dart';
import '../shared/tap_text.dart' show KnownWord;
import '../speech/converse_tab.dart';
import '../speech/speech_config.dart';

String missionTitle(Mission m, L10n l) =>
    m.isOwn ? m.title : l.t(m.en, m.title);

/// One mission from top to bottom: phrases, rehearsal, and how it went.
class MissionScreen extends StatefulWidget {
  final PracticeRepo repo;
  final Mission mission;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig? config;
  final Speaker? speaker;
  final TartuNlp nlp;
  const MissionScreen(
      {super.key,
      required this.repo,
      required this.mission,
      required this.tokens,
      required this.l,
      this.config,
      this.speaker,
      this.nlp = const TartuNlp()});

  @override
  State<MissionScreen> createState() => _MissionScreenState();
}

class _MissionScreenState extends State<MissionScreen> {
  late final Speaker _speaker = widget.speaker ?? Speaker();
  late final _vocab = VocabRepo(widget.repo.repo);
  SpeechConfig? _config;
  MissionState? _state;

  /// Estonian sides of cards the learner already has.
  Set<String> _known = {};
  List<VocabItem> _cards = [];
  bool _reporting = false;
  String? _error;

  // The report.
  Outcome? _outcome;
  final _note = TextEditingController();
  final _missing = TextEditingController();
  final _estonian = TextEditingController();
  bool _translating = false;
  bool _translated = false;
  bool _busy = false;

  Mission get _m => widget.mission;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.speaker == null) {
      _speaker.dispose();
    } else {
      _speaker.stop().ignore();
    }
    _note.dispose();
    _missing.dispose();
    _estonian.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config =
        _config ?? widget.config ?? await SpeechConfig.load(widget.repo.repo);
    final state = (await widget.repo.missions())
        .where((s) => s.mission.id == _m.id)
        .firstOrNull;
    final cards = await _vocab.all();
    final known = {for (final v in cards) v.et};
    if (!mounted) return;
    setState(() {
      _config = config;
      _state = state;
      _known = known;
      _cards = cards;
    });
  }

  Future<void> _speak(String text) async {
    setState(() => _error = null);
    try {
      await _speaker.speak(text, voice: _config?.ttsVoice ?? 'mari');
    } catch (_) {
      if (mounted) {
        setState(() => _error = widget.l.t(
            'The voice did not answer. The speech studio settings offer an offline one.',
            'Hääl ei vastanud. Kõnestuudio seadetes on võrguta hääl.'));
      }
    }
  }

  /// A second tap must not save the same thing again.
  Future<void> _once(Future<void> Function() save) async {
    if (_busy) return;
    _busy = true;
    try {
      await save();
    } finally {
      _busy = false;
    }
  }

  Future<void> _learn(String et, String en) => _once(() async {
        await _vocab.save(et: et, en: en);
        await _load();
      });

  Future<void> _rehearse() async {
    await _speaker.stop();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => RehearsalScreen(
            repo: widget.repo,
            mission: _m,
            tokens: widget.tokens,
            l: widget.l,
            config: _config!,
            speaker: _speaker)));
    await _load();
  }

  Future<void> _translate() async {
    final english = _missing.text.trim();
    setState(() {
      _translating = true;
      _error = null;
    });
    try {
      final estonian = await widget.nlp.toEstonian(english);
      if (!mounted) return;
      // Changed meanwhile: this is the translation of something else.
      if (_missing.text.trim() == english) {
        _estonian.text = estonian;
        _translated = true;
      }
    } catch (_) {
      _error = widget.l.t(
          'No translation: check your internet and try again',
          'Tõlget ei saanud: kontrolli internetti');
    }
    if (mounted) setState(() => _translating = false);
  }

  Future<void> _addMissing() => _once(() async {
        if (!_translated) return;
        final card = VocabRepo.cardFor(_estonian.text, _cards);
        if (card == null) {
          await _vocab.save(
              et: _estonian.text.trim(), en: _missing.text.trim());
        } else {
          await _vocab.learnNext(card);
        }
        if (!mounted) return;
        _missing.clear();
        _estonian.clear();
        _translated = false;
        await _load();
      });

  Future<void> _save() => _once(() async {
        final outcome = _outcome;
        if (outcome == null) return;
        await widget.repo.report(_m, outcome, _note.text);
        if (!mounted) return;
        _note.clear();
        _outcome = null;
        _reporting = false;
        await _load();
      });

  Future<void> _delete() => _once(() async {
        await widget.repo.deleteOwnMission(_m);
        if (mounted) Navigator.pop(context, true);
      });

  String _outcomeName(Outcome o) => switch (o) {
        Outcome.well =>
          widget.l.t('All in Estonian', 'Kõik eesti keeles'),
        Outcome.managed =>
          widget.l.t('Managed, with gaps', 'Sain hakkama'),
        Outcome.english =>
          widget.l.t('Switched to English', 'Inglise keeles'),
      };

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    final state = _state;
    return LeaveGuard(
      unsaved: _reporting &&
          (_note.text + _missing.text).trim().isNotEmpty,
      text: true,
      l: l,
      child: _page(t, l, small, state),
    );
  }

  Widget _page(RadaTokens t, L10n l, TextStyle small, MissionState? state) {
    return Scaffold(
      appBar: AppBar(
        title: Text(missionTitle(_m, l)),
        actions: [
          if (_m.isOwn)
            IconButton(
                tooltip: l.t('Delete', 'Kustuta'),
                icon: const Icon(Icons.delete_outline),
                onPressed: _delete),
        ],
      ),
      body: _config == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  // There is no Estonian for this; the goals below say the same.
                  if (_m.act.isNotEmpty && l.mode != 'et') ...[
                    Text(_m.act),
                    const SizedBox(height: 4),
                  ],
                  for (final g in _m.goals)
                    Text('• ${l.t(g.en, g.et)}', style: small),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!, style: TextStyle(color: t.warning)),
                    ),
                  if (_m.phrases.isNotEmpty) ...[
                    _title('1. ${l.t('Useful phrases', 'Kasulikud laused')}'),
                    for (final p in _m.phrases) _phrase(t, l, p),
                  ],
                  _title('${_m.isOwn ? 1 : 2}. ${l.t('Rehearse', 'Harjuta')}'),
                  Text(
                      l.t('Your model plays the other person and corrects you.',
                          'Mudel mängib teist inimest ja parandab sind.'),
                      style: small),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.forum_outlined, size: 18),
                      label: Text(l.short('Rehearse', 'Harjuta')),
                      onPressed: _rehearse,
                    ),
                  ),
                  _title('${_m.isOwn ? 2 : 3}. ${l.t('For real', 'Päriselt')}'),
                  if (!_reporting)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.flag_outlined, size: 18),
                        label: Text(l.short('I did it', 'Tegin ära')),
                        onPressed: () => setState(() => _reporting = true),
                      ),
                    )
                  else
                    ..._report(t, l),
                  if (state != null)
                    for (final r in state.reports)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.check_circle,
                                  size: 18, color: t.success),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                    '${r.at.day}.${r.at.month}.${r.at.year} · '
                                    '${_outcomeName(r.outcome)}'
                                    '${r.note.isEmpty ? '' : '\n${r.note}'}'),
                              ),
                            ]),
                      ),
                  const SizedBox(height: 24),
                ]),
              ),
            ),
    );
  }

  Widget _title(String s) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 6),
        child: Text(s, style: Theme.of(context).textTheme.titleMedium),
      );

  Widget _phrase(RadaTokens t, L10n l, Phrase p) {
    final known = _known.contains(p.et);
    return Row(children: [
      IconButton(
        tooltip: l.t('Listen', 'Kuula'),
        icon: Icon(Icons.volume_up_outlined, size: 20, color: t.accent),
        onPressed: () => _speak(p.et),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text.rich(TextSpan(children: [
            TextSpan(
                text: p.et,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(
                text: '\n${p.en}',
                style: TextStyle(color: t.textSecondary, fontSize: 13)),
          ])),
        ),
      ),
      IconButton(
        tooltip: known
            ? l.t('In your words', 'Sinu sõnades')
            : l.t('Add to my words', 'Lisa minu sõnadesse'),
        icon: Icon(known ? Icons.check : Icons.playlist_add,
            size: 20, color: known ? t.success : t.accent),
        onPressed: known ? null : () => _learn(p.et, p.en),
      ),
    ]);
  }

  List<Widget> _report(RadaTokens t, L10n l) => [
        Text(l.t('How did it go?', 'Kuidas läks?')),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final o in Outcome.values)
            ChoiceChip(
              label: Text(_outcomeName(o)),
              selected: _outcome == o,
              onSelected: (_) => setState(() => _outcome = o),
            ),
        ]),
        const SizedBox(height: 12),
        Text(l.t('What happened? (optional)', 'Mis juhtus?')),
        const SizedBox(height: 6),
        TextField(
          controller: _note,
          onChanged: (_) => setState(() {}),
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(
              border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 12),
        Text(l.t('What couldn’t you say? Write it in English.',
            'Mida sa ei osanud öelda? Kirjuta inglise keeles.')),
        const SizedBox(height: 6),
        TextField(
          controller: _missing,
          onChanged: (_) => setState(() => _translated = false),
          decoration: const InputDecoration(
              border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 6),
        if (_translating)
          const LinearProgressIndicator()
        else if (!_translated)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.translate, size: 18),
              label: Text(l.short('In Estonian', 'Eesti keeles')),
              onPressed: _missing.text.trim().isEmpty ? null : _translate,
            ),
          )
        else ...[
          TextField(
            controller: _estonian,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
                labelText: 'Eesti',
                border: OutlineInputBorder(),
                isDense: true),
          ),
          if (VocabRepo.cardFor(_estonian.text, _cards) case final known?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child:
                  KnownWord(card: known, tokens: t, l: l, onNext: _addMissing),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.playlist_add, size: 18),
                label: Text(l.short('Add to my words', 'Lisa sõnadesse')),
                onPressed: _estonian.text.trim().isEmpty ? null : _addMissing,
              ),
            ),
        ],
        Text(
            l.t('Translated by the University of Tartu, which receives this text.',
                'Tõlgib Tartu Ülikool, kuhu see tekst saadetakse.'),
            style: TextStyle(color: t.textSecondary, fontSize: 12)),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
              onPressed: _outcome == null ? null : _save,
              child: Text(l.short('Save', 'Salvesta'))),
        ),
      ];
}

/// The conversation with somebody else's role in it.
class RehearsalScreen extends StatelessWidget {
  final PracticeRepo repo;
  final Mission mission;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig config;
  final Speaker speaker;
  const RehearsalScreen(
      {super.key,
      required this.repo,
      required this.mission,
      required this.tokens,
      required this.l,
      required this.config,
      required this.speaker});

  /// So many replies make a rehearsal.
  static const enough = 3;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(missionTitle(mission, l))),
        body: ConverseTab(
          repo: repo.repo,
          tokens: tokens,
          l: l,
          config: config,
          speaker: speaker,
          system: mission.system,
          opening: mission.opening,
          source: 'mission',
          hint: mission.goals.isEmpty
              ? l.t('Start the conversation as you would there.',
                  'Alusta vestlust nii, nagu teeksid seal.')
              : [for (final g in mission.goals) '• ${l.t(g.en, g.et)}']
                  .join('\n'),
          onReply: (n) {
            if (n == enough) repo.setRehearsed(mission);
          },
        ),
      );
}
