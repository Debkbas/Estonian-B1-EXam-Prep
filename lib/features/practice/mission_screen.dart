import 'package:material_ui/material_ui.dart';

import '../../data/practice_repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/missions.dart';
import '../../services/tartu_nlp.dart';
import '../../theme/tokens.dart';
import '../speech/converse_tab.dart';
import '../speech/speech_config.dart';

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
  bool _reporting = false;
  String? _error;

  // The report.
  Outcome? _outcome;
  final _note = TextEditingController();
  final _missing = TextEditingController();
  final _estonian = TextEditingController();
  bool _translating = false;
  bool _translated = false;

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
    final known = {for (final v in await _vocab.all()) v.et};
    if (!mounted) return;
    setState(() {
      _config = config;
      _state = state;
      _known = known;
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

  Future<void> _learn(String et, String en) async {
    await _vocab.save(et: et, en: en);
    await _load();
  }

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
    setState(() {
      _translating = true;
      _error = null;
    });
    try {
      _estonian.text = await widget.nlp.toEstonian(_missing.text.trim());
      _translated = true;
    } catch (_) {
      _error = widget.l.t(
          'No translation: check your internet and try again',
          'Tõlget ei saanud: kontrolli internetti');
    }
    if (mounted) setState(() => _translating = false);
  }

  Future<void> _addMissing() async {
    await _learn(_estonian.text.trim(), _missing.text.trim());
    if (!mounted) return;
    setState(() {
      _missing.clear();
      _estonian.clear();
      _translated = false;
    });
  }

  Future<void> _save() async {
    await widget.repo.report(_m, _outcome!, _note.text);
    _note.clear();
    _outcome = null;
    _reporting = false;
    await _load();
  }

  Future<void> _delete() async {
    await widget.repo.deleteOwnMission(_m);
    if (mounted) Navigator.pop(context);
  }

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
    return Scaffold(
      appBar: AppBar(
        title: Text(_m.title),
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
                  if (_m.act.isNotEmpty) ...[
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
        appBar: AppBar(title: Text(mission.title)),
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
