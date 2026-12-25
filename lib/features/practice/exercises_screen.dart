import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/practice_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/listening.dart';
import '../../theme/tokens.dart';
import '../speech/speech_config.dart';
import '../speech/voice_panel.dart';
import 'listening_task_screen.dart';
import 'reading_task_screen.dart';

String exerciseKind(String kind, L10n l) => switch (kind) {
      'announcement' => l.short('Announcement', 'Teadaanne'),
      'interview' => l.short('Interview', 'Intervjuu'),
      'phone call' => l.short('Phone call', 'Telefonikõne'),
      'notice' => l.short('Notice', 'Teade'),
      'email' => l.short('Email', 'E-kiri'),
      'advert' => l.short('Advert', 'Kuulutus'),
      'article' => l.short('Article', 'Artikkel'),
      _ => l.short('Dialogue', 'Dialoog'),
    };

/// All exercises of one skill, and new ones from the learner's own model.
class ExercisesScreen extends StatefulWidget {
  final Skill skill;
  final PracticeRepo repo;
  final RadaTokens tokens;
  final L10n l;

  /// Loaded from the settings unless given.
  final SpeechConfig? config;
  final Speaker? speaker;
  const ExercisesScreen(
      {super.key,
      required this.skill,
      required this.repo,
      required this.tokens,
      required this.l,
      this.config,
      this.speaker});

  @override
  State<ExercisesScreen> createState() => _ExercisesScreenState();
}

class _ExercisesScreenState extends State<ExercisesScreen> {
  late final Speaker _speaker = widget.speaker ?? Speaker();
  SpeechConfig? _config;
  List<ListenEntry>? _all;

  /// Null: any topic.
  int? _topic;
  String? _step;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.speaker == null) _speaker.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config =
        _config ?? widget.config ?? await SpeechConfig.load(widget.repo.repo);
    final all = await widget.repo.exercises(widget.skill);
    if (mounted) {
      setState(() {
        _config = config;
        _all = all;
      });
    }
  }

  Future<void> _write() async {
    final l = widget.l;
    final writing = l.t('Writing a new exercise… this can take a minute',
        'Kirjutan uut ülesannet…');
    setState(() {
      _error = null;
      _step = writing;
    });
    try {
      if (!await _config!.llmReady()) {
        throw l.t(
            'No model can be reached. Add a Claude key or start LM Studio, in the speech studio settings.',
            'Mudelit ei leitud. Vaata kõnestuudio seadeid.');
      }
      final topic =
          listenTopics[_topic ?? Random().nextInt(listenTopics.length)].en;
      final entry = await widget.repo.write(_config!.llm, widget.skill, topic,
          onStep: (checking) {
        if (!mounted) return;
        setState(() => _step = checking
            ? l.t('Checking the questions…', 'Kontrollin küsimusi…')
            : writing);
      });
      await _load();
      if (!mounted) return;
      setState(() => _step = null);
      // Not over whatever the learner has opened meanwhile.
      if (ModalRoute.of(context)?.isCurrent ?? true) await _open(entry);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _step = null;
        _error = e is FormatException
            ? l.t('The model did not write a usable exercise. Try again, or use a stronger model.',
                'Mudel ei kirjutanud sobivat ülesannet. Proovi uuesti.')
            : '$e';
      });
    }
  }

  Future<void> _open(ListenEntry e) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => widget.skill == Skill.reading
            ? ReadingTaskScreen(
                repo: widget.repo,
                entry: e,
                tokens: widget.tokens,
                l: widget.l)
            : ListeningTaskScreen(
                repo: widget.repo,
                entry: e,
                speaker: _speaker,
                tokens: widget.tokens,
                l: widget.l)));
    await _load();
  }

  Future<void> _delete(ListenEntry e) async {
    await widget.repo.deleteExercise(e);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(widget.l.t('Removed “${e.task.title}”', 'Eemaldatud: ${e.task.title}')),
        action: SnackBarAction(
          label: widget.l.short('Undo', 'Tagasi'),
          onPressed: () async {
            await widget.repo.deleteExercise(e, undo: true);
            await _load();
          },
        ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final all = _all;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    return Scaffold(
      appBar: AppBar(title: Text(widget.skill == Skill.reading
          ? l.t('Reading', 'Lugemine')
          : l.t('Listening', 'Kuulamine'))),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  Text(l.t('New exercise about', 'Uus ülesanne teemal')),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int?>(
                    initialValue: _topic,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        border: OutlineInputBorder(), isDense: true),
                    items: [
                      DropdownMenuItem(
                          value: null,
                          child: Text(l.t('Any topic', 'Ükskõik mis'))),
                      for (final (i, x) in listenTopics.indexed)
                        DropdownMenuItem(
                            value: i,
                            child: Text(l.t(x.en, x.et),
                                overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged:
                        _step != null ? null : (v) => setState(() => _topic = v),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.auto_awesome, size: 18),
                      label: Text(l.short('Write one', 'Kirjuta')),
                      onPressed: _step != null ? null : _write,
                    ),
                  ),
                  if (_step != null) ...[
                    const SizedBox(height: 8),
                    Text(_step!, style: small),
                    const SizedBox(height: 4),
                    const LinearProgressIndicator(),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!, style: TextStyle(color: t.warning)),
                    ),
                  const SizedBox(height: 4),
                  Text(
                      l.t('Your own model writes it (Claude or LM Studio). The ones that come with Rada need no model: AI wrote them, a grammar check read them, a native speaker did not.',
                          'Kirjutab sinu mudel. Rada enda ülesanded ei vaja mudelit: need kirjutas tehisintellekt ja neid on kontrollinud grammatikaprogramm, mitte emakeelne kõneleja.'),
                      style: small),
                  const SizedBox(height: 12),
                  if (widget.skill == Skill.listening) ...[
                    VoicePanel(tokens: t, l: l, onlyIfMissing: true),
                    const SizedBox(height: 4),
                  ],
                  for (final e in all) _tile(t, l, e),
                ]),
              ),
            ),
    );
  }

  Widget _tile(RadaTokens t, L10n l, ListenEntry e) {
    final given = e.given;
    return Card(
      child: ListTile(
        leading: Icon(
            switch (e.task.kind) {
              'announcement' => Icons.campaign_outlined,
              'phone call' => Icons.call_outlined,
              'interview' => Icons.mic_none,
              'notice' => Icons.push_pin_outlined,
              'email' => Icons.mail_outline,
              'advert' => Icons.sell_outlined,
              'article' => Icons.article_outlined,
              _ => Icons.forum_outlined,
            },
            color: t.accent),
        title: Text(e.task.title),
        subtitle: Text([
          exerciseKind(e.task.kind, l),
          if (e.backend == 'cloud') 'Claude',
          if (e.backend == 'local') l.short('local model', 'kohalik mudel'),
        ].join(' · ')),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (given != null)
            Text('${e.right}/${e.task.questions.length}',
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: e.right * 10 >= e.task.questions.length * 6
                        ? t.success
                        : t.warning)),
          if (e.backend != null)
            IconButton(
              tooltip: l.t('Delete', 'Kustuta'),
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => _delete(e),
            ),
        ]),
        onTap: () => _open(e),
      ),
    );
  }
}
