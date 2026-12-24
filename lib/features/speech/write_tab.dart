import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../data/repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/corrections.dart';
import '../../domain/l10n.dart';
import '../../domain/mock_time.dart';
import '../../domain/study_clock.dart';
import '../../services/llm_service.dart';
import '../../theme/tokens.dart';
import 'correction_list.dart';
import 'speech_config.dart';

const _writeSystem = '''
You grade Estonian B1 exam writing (isiklik kiri / short message).
Grade against the official B1 criteria: task completion, vocabulary range,
grammar accuracy, coherence. The expected length is 80-120 words.
Answer in English with this structure:
SCORE: n/25
STRENGTHS: 1-2 bullets
CORRECTIONS: one per line, exactly like this: original → corrected (short reason)
IMPROVED VERSION: the student's letter rewritten at a strong B1 level (in Estonian)
''';

/// B1 writing task prompts modeled on the official format (isiklik kiri).
const _prompts = <(String et, String en)>[
  (
    'Kirjuta kiri sõbrale ja kutsu ta nädalavahetusel külla. Kirjuta, mida te koos teete.',
    'Write a letter to a friend inviting them to visit at the weekend. Say what you will do together.'
  ),
  (
    'Kirjuta kiri sõbrale oma uuest töökohast. Kirjelda oma tööd ja kolleege.',
    'Write a letter to a friend about your new job. Describe the work and your colleagues.'
  ),
  (
    'Kirjuta kiri sõbrale ja räägi oma viimasest reisist. Mis sulle meeldis ja mis mitte?',
    'Write a letter about your last trip. What did you like and what not?'
  ),
  (
    'Sa ei saa homme keeltekursusele tulla. Kirjuta õpetajale ja selgita, miks.',
    "You can't attend tomorrow's language course. Write to the teacher and explain why."
  ),
  (
    'Kirjuta sõbrale oma uuest korterist. Kirjelda tube ja ümbruskonda.',
    'Write to a friend about your new flat. Describe the rooms and the neighbourhood.'
  ),
];

class WriteTab extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig config;

  const WriteTab({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.config,
  });

  @override
  State<WriteTab> createState() => _WriteTabState();
}

class _WriteTabState extends State<WriteTab>
    with AutomaticKeepAliveClientMixin {
  // Switching tabs must not throw an unfinished letter away.
  @override
  bool get wantKeepAlive => true;

  int _index = Random().nextInt(_prompts.length);
  final _text = TextEditingController();
  bool _busy = false;
  String? _feedback;
  String? _error;

  /// Time spent writing; waiting for feedback does not count.
  final _clock = StudyClock();
  late final _life =
      AppLifecycleListener(onHide: _clock.hide, onShow: _shown);

  /// The optional exam clock.
  Stopwatch? _exam;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _life; // starts listening
  }

  /// Coming back only counts if a letter is under way.
  void _shown() {
    _clock.show();
    if (_text.text.isEmpty) _clock.reset();
  }

  void _toggleExam() {
    _ticker?.cancel();
    setState(() => _exam = _exam == null ? (Stopwatch()..start()) : null);
    if (_exam != null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _life.dispose();
    _ticker?.cancel();
    _text.dispose();
    super.dispose();
  }

  int get _wordCount =>
      _text.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

  Future<void> _submit() async {
    if (_wordCount < 20) return;
    final seconds = _clock.seconds;
    final started = DateTime.now().subtract(Duration(seconds: seconds));
    _exam?.stop();
    _ticker?.cancel();
    setState(() {
      _busy = true;
      _error = null;
      _feedback = null;
    });
    try {
      final reply = await widget.config.llm.chat(
        system: _writeSystem,
        messages: [
          ChatMsg('user',
              'Task: ${_prompts[_index].$1}\n\nStudent letter:\n${_text.text}'),
        ],
      );
      final mins = max(1, (seconds / 60).round());
      _clock.reset();
      await widget.repo.db.into(widget.repo.db.practiceSessions).insert(
            PracticeSessionsCompanion.insert(
              id: 'ps-${DateTime.now().microsecondsSinceEpoch}',
              mode: 'write',
              startedAt: started,
              durationS: Value(seconds),
              llmBackend: Value(widget.config.llm.backendLabel),
              payloadJson: Value(jsonEncode({
                'prompt': _prompts[_index].$1,
                'text': _text.text,
                'feedback': reply,
              })),
            ),
          );
      await widget.repo
          .logActivity(mins, 'writing', detail: {'words': _wordCount});
      if (!mounted) return;
      setState(() {
        _feedback = reply;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  Widget _examClock(RadaTokens t, L10n l) {
    final exam = _exam;
    final left =
        letterLimit.inSeconds - (exam?.elapsed.inSeconds ?? 0);
    return TextButton.icon(
      onPressed: _toggleExam,
      style: exam != null && left < 60
          ? TextButton.styleFrom(foregroundColor: t.warning)
          : null,
      icon: Icon(exam == null ? Icons.timer_outlined : Icons.timer_off_outlined,
          size: 18),
      label: Text(exam == null
          ? '${letterLimit.inMinutes} min'
          : left >= 0
              ? minutesSeconds(left)
              : '+${minutesSeconds(-left)}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = widget.tokens;
    final l = widget.l;
    final (et, en) = _prompts[_index];
    final corrections = _feedback == null
        ? const <Correction>[]
        : parseCorrections(correctionsSection(_feedback!));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            title: Text(et),
            subtitle: Text(en, style: TextStyle(color: t.textSecondary)),
            trailing: IconButton(
              tooltip: l.t('Another task', 'Teine ülesanne'),
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() {
                _index = (_index + 1) % _prompts.length;
                _feedback = null;
              }),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _text,
          maxLines: 10,
          onChanged: (_) {
            _clock.touch();
            setState(() {});
          },
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: l.t('Write your letter in Estonian (80–120 words)…',
                'Kirjuta oma kiri siia (80–120 sõna)…'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(
            spacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('$_wordCount ${l.t('words', 'sõna')}',
                  style: TextStyle(
                      color: _wordCount >= 80 && _wordCount <= 130
                          ? t.success
                          : t.textSecondary)),
              _examClock(t, l),
              FilledButton.icon(
                icon: const Icon(Icons.school),
                label: Text(l.t('Get feedback', 'Saa tagasisidet')),
                onPressed: _busy || _wordCount < 20 ? null : _submit,
              ),
            ],
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.red)),
        if (_feedback != null) ...[
          if (corrections.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.t('Corrections', 'Parandused'),
                        style: Theme.of(context).textTheme.titleSmall),
                    CorrectionList(
                      key: ValueKey(_feedback),
                      corrections: corrections,
                      vocab: VocabRepo(widget.repo),
                      tokens: t,
                      l: l,
                      verified: widget.config.llm.backendLabel == 'cloud',
                    ),
                  ],
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(_feedback!),
            ),
          ),
        ],
      ],
    );
  }
}
