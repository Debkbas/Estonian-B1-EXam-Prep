import 'package:material_ui/material_ui.dart';

import '../../data/practice_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/listening.dart';
import '../../domain/study_clock.dart';
import '../../services/tts_service.dart';
import '../../theme/tokens.dart';
import '../shared/leave_guard.dart';
import '../shared/study_watch.dart';
import '../shared/tap_text.dart';
import '../speech/speech_config.dart';
import '../speech/voice_panel.dart';
import 'exercises_screen.dart' show exerciseKind;
import 'question_view.dart';

/// One exercise as in the exam: read the questions, hear it twice, answer.
/// The text shows only afterwards.
class ListeningTaskScreen extends StatefulWidget {
  final PracticeRepo repo;
  final ListenEntry entry;
  final Speaker speaker;
  final RadaTokens tokens;
  final L10n l;

  /// Between two lines, and between the first and the second time.
  final Duration breath, between;
  final StudyClock? clock;
  const ListeningTaskScreen(
      {super.key,
      required this.repo,
      required this.entry,
      required this.speaker,
      required this.tokens,
      required this.l,
      this.breath = const Duration(milliseconds: 350),
      this.between = const Duration(seconds: 6),
      this.clock});

  @override
  State<ListeningTaskScreen> createState() => _ListeningTaskScreenState();
}

class _ListeningTaskScreenState extends State<ListeningTaskScreen> {
  late final _prep = VoicePrep(widget.speaker.tts);
  late final _clock = widget.clock ?? StudyClock();
  bool _saving = false;
  late List<int?> _given = List.filled(_task.questions.length, null);

  /// Lines ready to play; the voice may have given up.
  int _ready = 0;
  bool _gaveUp = false;

  /// 0 before, 1 and 2 while it plays or waits, 3 once heard twice.
  int _round = 0;
  bool _playing = false;

  /// Goes up whenever playing starts or stops, so that an older loop ends.
  int _run = 0;
  int? _line;
  bool _slow = false;
  bool _checked = false;
  String? _error;

  ListenTask get _task => widget.entry.task;
  Set<ListenLine> get _lines => _task.lines.toSet();

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _run++;
    _prep.cancel();
    widget.speaker.stop().ignore();
    super.dispose();
  }

  void _prepare() {
    setState(() {
      _ready = 0;
      _gaveUp = false;
    });
    _prep.prepare([
      for (final x in _task.lines) (text: x.text, voice: _task.speaker(x))
    ], onProgress: (ready, gaveUp) {
      if (!mounted) return;
      setState(() {
        _ready = ready;
        _gaveUp = gaveUp;
      });
    });
  }

  bool get _allReady => _ready >= _lines.length;

  Future<void> _say(ListenLine line) async {
    _clock.touch(sound: true);
    final path = await widget.speaker.tts.synthesize(line.text,
        voice: _task.speaker(line), speed: _slow ? 0.8 : 1.0);
    if (mounted) await widget.speaker.playFile(path);
  }

  /// Both times in a row, as in the exam.
  Future<void> _play() async {
    final run = ++_run;
    setState(() {
      _playing = true;
      _error = null;
      _slow = false;
    });
    try {
      for (_round = _round == 2 ? 2 : 1; _round <= 2; _round++) {
        if (mounted) setState(() {});
        for (final line in _task.lines) {
          await _say(line);
          if (!mounted || run != _run) return;
          await Future<void>.delayed(widget.breath);
          if (!mounted || run != _run) return;
        }
        if (_round == 1) {
          await Future<void>.delayed(widget.between);
          if (!mounted || run != _run) return;
        }
      }
    } catch (_) {
      if (!mounted || run != _run) return;
      _error = widget.l.t('The voice did not answer. Try again.',
          'Hääl ei vastanud. Proovi uuesti.');
      if (_round > 2) _round = 2;
    }
    if (mounted) setState(() => _playing = false);
  }

  Future<void> _stop() async {
    _run++;
    setState(() {
      _playing = false;
      _line = null;
    });
    await widget.speaker.stop();
  }

  Future<void> _playLine(int i) async {
    if (_line == i) return _stop();
    final run = ++_run;
    setState(() {
      _playing = false;
      _line = i;
      _error = null;
    });
    try {
      await _say(_task.lines[i]);
    } catch (_) {
      if (mounted) {
        _error = widget.l.t('The voice did not answer. Try again.',
            'Hääl ei vastanud. Proovi uuesti.');
      }
    }
    if (mounted && run == _run) setState(() => _line = null);
  }

  Future<void> _check() async {
    if (_saving || _checked) return;
    _saving = true;
    await _stop();
    try {
      await widget.repo
          .saveExercise(widget.entry, _given, seconds: _clock.seconds);
    } finally {
      _saving = false;
    }
    if (mounted) setState(() => _checked = true);
  }

  void _again() => setState(() {
        _given = List.filled(_task.questions.length, null);
        _checked = false;
        _round = 0;
        _clock
          ..reset()
          ..touch();
      });

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    return LeaveGuard(
      unsaved: !_checked && _given.any((g) => g != null),
      l: l,
      child: StudyWatch(clock: _clock, child: _page(t, l)),
    );
  }

  Widget _page(RadaTokens t, L10n l) {
    return Scaffold(
      appBar: AppBar(title: Text(_task.title)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SizedBox(
                  width: double.infinity,
                  child: _checked
                      ? ResultView(
                          task: _task,
                          given: _given,
                          tokens: t,
                          l: l,
                          onAgain: _again)
                      : _player(t, l)),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(_error!, style: TextStyle(color: t.warning)),
              ),
            const Divider(height: 1),
            Expanded(
              child: ListView(padding: const EdgeInsets.all(16), children: [
                for (final (i, q) in _task.questions.indexed)
                  QuestionView(
                    number: i + 1,
                    question: q,
                    given: _given[i],
                    checked: _checked,
                    tokens: t,
                    l: l,
                    onPick: (n) => setState(() => _given[i] = n),
                  ),
                if (!_checked)
                  FilledButton(
                    onPressed: _given.contains(null) || _round == 0
                        ? null
                        : _check,
                    child: Text(l.short('Check', 'Kontrolli')),
                  )
                else
                  ..._transcript(t, l),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _player(RadaTokens t, L10n l) {
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    if (_gaveUp && !_allReady) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(
                  l.t('The voice service does not answer right now.',
                      'Kõneteenus ei vasta praegu.'),
                  style: TextStyle(color: t.warning))),
          IconButton(
              tooltip: l.t('Try again', 'Proovi uuesti'),
              icon: const Icon(Icons.refresh),
              onPressed: _prepare),
        ]),
        VoicePanel(
            tokens: t, l: l, onlyIfMissing: true, onInstalled: _prepare),
      ]);
    }
    final (label, detail) = switch (_round) {
      _ when !_allReady => (
          l.t('Preparing the voices… $_ready/${_lines.length}',
              'Valmistan hääli… $_ready/${_lines.length}'),
          ''
        ),
      0 => (
          exerciseKind(_task.kind, l),
          l.t('Read the questions first. You will hear it twice.',
              'Loe enne küsimusi. Kuuled teksti kaks korda.')
        ),
      1 || 2 => (
          l.t('Listening $_round of 2', 'Kuulamine $_round/2'),
          _playing ? '' : l.t('Paused; it starts this round again', 'Peatatud')
        ),
      _ => (
          l.t('Heard twice', 'Kuulatud kaks korda'),
          l.t('Answer the rest and check', 'Vasta ja kontrolli')
        ),
    };
    return Row(children: [
      if (_round <= 2)
        IconButton.filled(
          iconSize: 28,
          tooltip: _playing ? l.t('Stop', 'Peata') : l.t('Play', 'Mängi'),
          icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
          onPressed: !_allReady ? null : (_playing ? _stop : _play),
        )
      else
        Icon(Icons.check_circle, size: 32, color: t.success),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label),
          if (detail.isNotEmpty) Text(detail, style: small),
        ]),
      ),
    ]);
  }

  List<Widget> _transcript(RadaTokens t, L10n l) => [
        const Divider(),
        Row(children: [
          Expanded(
            child: Text(l.t('Text', 'Tekst'),
                style: Theme.of(context).textTheme.titleSmall),
          ),
          FilterChip(
            label: Text(l.short('Slower', 'Aeglasemalt')),
            selected: _slow,
            onSelected: (v) => setState(() => _slow = v),
          ),
        ]),
        Text(
            l.t('Tap a word for its meaning, or play a line again.',
                'Puuduta sõna või kuula rida uuesti.'),
            style: TextStyle(color: t.textSecondary, fontSize: 13)),
        if (widget.entry.backend == 'local')
          Text(
              l.t('Written by a local model: the Estonian may contain mistakes.',
                  'Kohaliku mudeli tekst võib sisaldada vigu.'),
              style: TextStyle(color: t.warning, fontSize: 13)),
        for (final (i, line) in _task.lines.indexed)
          Row(children: [
            IconButton(
              tooltip: l.t('Listen', 'Kuula'),
              icon: Icon(_line == i ? Icons.stop : Icons.volume_up_outlined,
                  size: 20, color: t.accent),
              onPressed: () => _playLine(i),
            ),
            Expanded(
              child: TapText(line.text,
                  repo: widget.repo.repo, tokens: t, l: l),
            ),
          ]),
      ];
}
