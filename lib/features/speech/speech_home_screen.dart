import 'package:material_ui/material_ui.dart';

import '../../data/repo.dart';
import '../../domain/l10n.dart';
import '../../domain/writing_tasks.dart';
import '../../services/llm_service.dart';
import '../../theme/tokens.dart';
import 'converse_tab.dart';
import 'exam_io.dart';
import 'exam_tab.dart';
import 'hub_panel.dart';
import 'hub_server.dart';
import 'pronounce_tab.dart';
import 'speech_config.dart';
import 'voice_panel.dart';
import 'write_tab.dart';

/// Speech studio hub (spec §6): pronunciation, conversation, writing.
class SpeechHomeScreen extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;

  /// Which tab to open: 0 pronounce, 1 converse, 2 write, 3 exam.
  final int tab;

  /// What to write first; null: a letter.
  final WritingKind? writing;
  const SpeechHomeScreen(
      {super.key,
      required this.repo,
      required this.tokens,
      required this.l,
      this.tab = 0,
      this.writing});

  @override
  State<SpeechHomeScreen> createState() => _SpeechHomeScreenState();
}

class _SpeechHomeScreenState extends State<SpeechHomeScreen> {
  SpeechConfig? _config;
  final Speaker _speaker = Speaker();

  // One host for the life of the screen: it owns a microphone.
  late final ExamHost _examHost = LiveExamHost(_config!, _speaker);
  int _settingsVersion = 0;

  @override
  void initState() {
    super.initState();
    SpeechConfig.load(widget.repo).then((c) {
      if (mounted) setState(() => _config = c);
    });
  }

  @override
  void dispose() {
    _speaker.dispose();
    super.dispose();
  }

  Future<void> _openConfig() async {
    final c = _config!;
    final l = widget.l;
    final sttCtl = TextEditingController(text: c.sttUrl);
    final lmUrlCtl = TextEditingController(text: c.lmstudioUrl);
    final lmModelCtl = TextEditingController(text: c.lmstudioModel);
    final keyCtl = TextEditingController(text: c.anthropicKey);
    final modelCtl = TextEditingController(text: c.anthropicModel);
    var mode = c.llmMode;
    var voice = c.ttsVoice;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(l.t('Speech settings', 'Kõne seaded')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.t('Corrections brain', 'Paranduste mootor'),
                      style: Theme.of(ctx).textTheme.titleSmall),
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                      label: const Text('Claude (cloud)'),
                      selected: mode == 'cloud',
                      onSelected: (_) => setD(() => mode = 'cloud'),
                    ),
                    ChoiceChip(
                      label: const Text('LM Studio (local)'),
                      selected: mode == 'local',
                      onSelected: (_) => setD(() => mode = 'local'),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  if (mode == 'cloud') ...[
                    TextField(
                      controller: keyCtl,
                      obscureText: true,
                      decoration: const InputDecoration(
                          labelText: 'Anthropic API key',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: modelCtl,
                      decoration: const InputDecoration(
                          labelText: 'Model',
                          helperText:
                              '$defaultClaude (quality) · claude-haiku-5-5 (cheap)',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ] else ...[
                    TextField(
                      controller: lmUrlCtl,
                      decoration: const InputDecoration(
                          labelText: 'LM Studio URL',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: lmModelCtl,
                      decoration: const InputDecoration(
                          labelText: 'Model',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(l.t('Speech to text', 'Kõne tekstiks'),
                      style: Theme.of(ctx).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  if (macHub case final hub?)
                    HubServerPanel(hub: hub, tokens: widget.tokens, l: l)
                  else
                    HubClientPanel(
                        repo: widget.repo,
                        config: c,
                        tokens: widget.tokens,
                        l: l),
                  const SizedBox(height: 12),
                  TextField(
                    controller: sttCtl,
                    decoration: InputDecoration(
                        labelText: l.t('Whisper server URL (STT)',
                            'Whisperi serveri URL'),
                        helperMaxLines: 3,
                        helperText: macHub != null
                            ? 'whisper-server -m ggml-model.bin '
                                '--port 8090 --language et'
                            : l.t('Leave as it is to use your paired Mac',
                                'Ära muuda, kui kasutad Maci'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 12),
                  Text(l.t('Voice', 'Hääl'),
                      style: Theme.of(ctx).textTheme.titleSmall),
                  Wrap(spacing: 6, children: [
                    for (final (v, name) in studioVoices)
                      ChoiceChip(
                        label: Text(name),
                        selected: voice == v,
                        onSelected: (_) => setD(() => voice = v),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  VoicePanel(tokens: widget.tokens, l: l),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l.t('Cancel', 'Loobu'))),
            FilledButton(
              onPressed: () async {
                c
                  ..sttUrl = sttCtl.text.trim()
                  ..llmMode = mode
                  ..lmstudioUrl = lmUrlCtl.text.trim()
                  ..lmstudioModel = lmModelCtl.text.trim()
                  ..anthropicKey = keyCtl.text.trim()
                  ..anthropicModel = modelCtl.text.trim().isEmpty
                      ? defaultClaude
                      : modelCtl.text.trim()
                  ..ttsVoice = voice;
                await c.save(widget.repo);
                if (ctx.mounted) Navigator.pop(ctx);
                setState(() {});
              },
              child: Text(l.short('Save', 'Salvesta')),
            ),
          ],
        ),
      ),
    );
    // Pairing takes effect without Save, so look again in any case.
    if (mounted) setState(() => _settingsVersion++);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final config = _config;
    if (config == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return DefaultTabController(
      length: 4,
      initialIndex: widget.tab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.t('Speech studio', 'Kõnestuudio')),
          actions: [
            IconButton(
              tooltip: l.t('Speech settings', 'Kõne seaded'),
              icon: const Icon(Icons.settings_voice),
              onPressed: _openConfig,
            ),
          ],
          bottom: TabBar(
              isScrollable: MediaQuery.sizeOf(context).width < 600,
              tabs: [
            Tab(text: l.t('Pronounce', 'Hääldus')),
            Tab(text: l.t('Converse', 'Vestlus')),
            Tab(text: l.t('Write', 'Kirjutamine')),
            Tab(text: l.t('Exam', 'Eksam')),
          ]),
        ),
        body: TabBarView(children: [
          PronounceTab(
              repo: widget.repo,
              tokens: widget.tokens,
              l: l,
              config: config,
              speaker: _speaker),
          ConverseTab(
              repo: widget.repo,
              tokens: widget.tokens,
              l: l,
              config: config,
              speaker: _speaker),
          WriteTab(
              repo: widget.repo,
              tokens: widget.tokens,
              l: l,
              config: config,
              kind: widget.writing ?? WritingKind.letter),
          ExamTab(
              repo: widget.repo,
              tokens: widget.tokens,
              l: l,
              // New settings may have made Whisper or the model reachable.
              key: ValueKey(_settingsVersion),
              host: _examHost),
        ]),
      ),
    );
  }
}
