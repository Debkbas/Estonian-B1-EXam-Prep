import 'package:material_ui/material_ui.dart';

import '../../data/mistake_repo.dart';
import '../../data/repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/corrections.dart';
import '../../domain/l10n.dart';
import '../../domain/speaking_exam.dart';
import '../../services/llm_service.dart';
import '../../theme/tokens.dart';
import '../../services/tartu_nlp.dart';
import '../shared/tap_text.dart';
import 'correction_list.dart';
import 'exam_io.dart';
import 'exam_tab.dart' show clockText, examTitle;
import 'hub_client.dart';

/// One speaking exam afterwards: times, feedback, corrections, and every
/// answer to read and hear again. No score, because the official split of
/// points is not published and a guess could mislead.
class ExamReportScreen extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final ExamHost host;
  final ExamRecord record;

  /// Fetch feedback on opening, right after the exam.
  final bool askFeedback;

  /// What went wrong on the way, in the learner's words.
  final List<String> problems;

  const ExamReportScreen({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.host,
    required this.record,
    this.askFeedback = false,
    this.problems = const [],
  });

  @override
  State<ExamReportScreen> createState() => _ExamReportScreenState();
}

class _ExamReportScreenState extends State<ExamReportScreen> {
  final Map<String, String> _files = {};
  String? _playing;
  bool _busy = false;

  /// Answers written out so far, while that is going on.
  int? _written;
  String? _error;

  ExamRecord get _r => widget.record;

  @override
  void initState() {
    super.initState();
    _findRecordings();
    if (widget.askFeedback && _r.hasText && _r.feedback == null) _feedback();
  }

  @override
  void dispose() {
    if (_playing != null) widget.host.stopPlaying().ignore();
    super.dispose();
  }

  Future<void> _findRecordings() async {
    for (final turn in _r.mine) {
      final name = turn.audio;
      if (name == null) continue;
      final path = await widget.host.recordingPath(_r.id, name);
      if (path != null) _files[name] = path;
    }
    if (mounted) setState(() {});
  }

  Future<void> _feedback() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reply = await widget.host
          .chat(feedbackSystem, [ChatMsg('user', transcriptForFeedback(_r))]);
      _r
        ..feedback = withoutScore(reply)
        ..backend = widget.host.backendLabel;
      await widget.repo.saveSpeakingExam(_r);
      await MistakeRepo(widget.repo).collect(
          parseCorrections(correctionsSection(_r.feedback!)),
          source: 'exam',
          verified: _r.backend == 'cloud');
    } catch (e) {
      _error = hubMessage(e, widget.l);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Answers recorded without Whisper that can still become text.
  List<ExamTurn> get _unwritten => [
        for (final t in _r.mine)
          if (t.text == null && _files.containsKey(t.audio)) t
      ];

  Future<void> _writeOut() async {
    final turns = _unwritten;
    setState(() {
      _written = 0;
      _error = null;
    });
    try {
      for (final turn in turns) {
        turn.text = (await widget.host.transcribe(_files[turn.audio]!)).trim();
        // Saved one by one: walking out of Wi-Fi loses nothing.
        await widget.repo.saveSpeakingExam(_r);
        if (!mounted) return;
        setState(() => _written = _written! + 1);
      }
    } catch (e) {
      _error = hubMessage(e, widget.l);
    }
    if (mounted) setState(() => _written = null);
  }

  Future<void> _play(String name) async {
    if (_playing == name) {
      setState(() => _playing = null);
      await widget.host.stopPlaying();
      return;
    }
    setState(() => _playing = name);
    try {
      await widget.host.play(_files[name]!);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted && _playing == name) setState(() => _playing = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final feedback = _r.feedback;
    final corrections = feedback == null
        ? const <Correction>[]
        : parseCorrections(correctionsSection(feedback));
    // Corrections get their own card, so do not print them twice.
    final comments = feedback == null || corrections.isEmpty
        ? feedback
        : feedback
            .substring(
                0,
                (RegExp(r'^[\s*#]*CORRECTIONS',
                                multiLine: true, caseSensitive: false)
                            .firstMatch(feedback) ??
                        RegExp(r'CORRECTIONS', caseSensitive: false)
                            .firstMatch(feedback))!
                    .start)
            .trim();

    return Scaffold(
      appBar: AppBar(
          title: examTitle(
              context, l.short('Report', 'Kokkuvõte'), _r.title)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _card([
                _time(t, l, 1, _r.task1Seconds, '6–7 min'),
                _time(t, l, 2, _r.task2Seconds, '4–5 min'),
                const SizedBox(height: 4),
                Text(
                    l.t('In the real exam two candidates share this time, so you would speak less.',
                        'Päris eksamil jagavad seda aega kaks inimest.'),
                    style: TextStyle(color: t.textSecondary, fontSize: 13)),
                for (final p in widget.problems)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(p, style: TextStyle(color: t.warning)),
                  ),
              ]),
              _card([
                _title(l.t('Feedback', 'Tagasiside')),
                if (_busy) ...[
                  Text(l.t('Reading your answers…', 'Loen vastuseid…')),
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ] else if (comments != null && _written == null) ...[
                  SelectableText(comments,
                      contextMenuBuilder: translateMenu(
                          widget.repo, t, l, const TartuNlp())),
                  const SizedBox(height: 8),
                  Text(
                      _r.backend == 'cloud'
                          ? l.t('Written by Claude from the text; it did not hear you, so pronunciation is not judged.',
                              'Claude hindas teksti, mitte hääldust.')
                          : l.t('Written by a local model from the text; not verified. Pronunciation is not judged.',
                              'Kohalik mudel, kontrollimata. Hääldust ei hinnatud.'),
                      style: TextStyle(color: t.textSecondary, fontSize: 13)),
                  if (_unwritten.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _writeButton(l),
                  ],
                ] else if (_written != null) ...[
                  Text(l.t(
                      'Turning your answers into text… $_written of ${_written! + _unwritten.length}',
                      'Kirjutan vastuseid…')),
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ] else if (_unwritten.isNotEmpty) ...[
                  Text(
                      l.t('Your answers were only recorded. Once Whisper can be reached, they can become text and get feedback.',
                          'Vastused on ainult salvestatud.'),
                      style: TextStyle(color: t.textSecondary)),
                  const SizedBox(height: 8),
                  _writeButton(l),
                ] else if (!_r.hasText)
                  Text(
                      l.t('There is no text to comment on. Listen to your answers below: did you answer in full sentences, and give a reason?',
                          'Teksti ei ole. Kuula oma vastuseid.'),
                      style: TextStyle(color: t.textSecondary))
                else
                  FilledButton.icon(
                    icon: const Icon(Icons.school),
                    label: Text(l.t('Get feedback', 'Saa tagasisidet')),
                    onPressed: _feedback,
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!,
                        style: const TextStyle(color: Colors.red)),
                  ),
              ]),
              if (corrections.isNotEmpty)
                _card([
                  _title(l.t('Corrections', 'Parandused')),
                  CorrectionList(
                    corrections: corrections,
                    vocab: VocabRepo(widget.repo),
                    tokens: t,
                    l: l,
                    verified: _r.backend == 'cloud',
                  ),
                ]),
              _card([
                _title(l.t('What was said', 'Mida räägiti')),
                for (final turn in _r.turns) _turn(t, l, turn),
                if (_r.mine.any((x) => x.audio != null))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        l.t('Recordings stay on this device; the last $keptRecordings exams are kept.',
                            'Salvestised jäävad sellesse seadmesse; alles on $keptRecordings viimast.'),
                        style:
                            TextStyle(color: t.textSecondary, fontSize: 13)),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _writeButton(L10n l) => FilledButton.icon(
        icon: const Icon(Icons.subject),
        label: Text(l.short('Turn into text', 'Tee tekstiks')),
        onPressed: _writeOut,
      );

  Widget _card(List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children),
        ),
      );

  Widget _title(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(s, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _time(RadaTokens t, L10n l, int n, int seconds, String official) =>
      Row(children: [
        Expanded(child: Text('${l.short('Task', 'Ülesanne')} $n')),
        Text(clockText(seconds),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('  / $official', style: TextStyle(color: t.textSecondary)),
      ]);

  Widget _turn(RadaTokens t, L10n l, ExamTurn turn) {
    final mine = turn.who == ExamVoice.you;
    final file = turn.audio;
    final text = turn.text;
    return Container(
      margin: EdgeInsets.only(left: mine ? 24 : 0, bottom: 6),
      padding: mine
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
          : EdgeInsets.zero,
      decoration: mine
          ? BoxDecoration(
              color: t.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(t.radius))
          : null,
      child: Row(children: [
        Expanded(
          child: text != null && text.isNotEmpty
              ? TapText(text,
                  style: TextStyle(
                      color: mine ? t.textPrimary : t.textSecondary),
                  repo: widget.repo,
                  tokens: t,
                  l: l)
              : Text(
            text == null
                ? l.t('Recorded, not written down', 'Salvestatud, tekstita')
                : l.t('No answer', 'Vastust ei ole'),
            style: TextStyle(color: t.textSecondary),
          ),
        ),
        if (mine && turn.seconds > 0)
          Text(' ${turn.seconds} s',
              style: TextStyle(color: t.textSecondary, fontSize: 12)),
        if (file != null && _files.containsKey(file))
          IconButton(
            tooltip: l.t('Listen', 'Kuula'),
            icon: Icon(_playing == file ? Icons.stop : Icons.play_arrow),
            onPressed: () => _play(file),
          ),
      ]),
    );
  }
}
