import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../data/repo.dart';
import '../../domain/l10n.dart';
import '../../domain/mock_time.dart';
import '../../domain/study_clock.dart';
import '../../domain/writing_tasks.dart';
import '../../services/tartu_nlp.dart';
import '../../theme/tokens.dart';
import '../shared/tap_text.dart';
import 'letter_check.dart';
import 'speech_config.dart';


class WriteTab extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig config;
  final TartuNlp nlp;

  const WriteTab({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.config,
    this.nlp = const TartuNlp(),
  });

  @override
  State<WriteTab> createState() => _WriteTabState();
}

class _WriteTabState extends State<WriteTab>
    with AutomaticKeepAliveClientMixin {
  // Switching tabs must not throw an unfinished letter away.
  @override
  bool get wantKeepAlive => true;

  int _index = Random().nextInt(letterTasks.length);
  final _text = TextEditingController();

  // This letter so far: its entry, writing time and minutes already logged.
  String? _sessionId;
  DateTime? _startedAt;
  int _seconds = 0;
  int _logged = 0;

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

  void _stopClocks() {
    _seconds += _clock.seconds;
    _clock.reset();
    _exam?.stop();
    _ticker?.cancel();
  }

  /// One entry per letter: checking it again updates that entry.
  Future<void> _save(String backend, String feedback) async {
    if (_wordCount < 20) return; // a sentence tried out is not a letter
    final now = DateTime.now();
    final id = _sessionId ??= 'ps-${now.microsecondsSinceEpoch}';
    final started = _startedAt ??= now.subtract(Duration(seconds: _seconds));
    await widget.repo.db.into(widget.repo.db.practiceSessions).insert(
          PracticeSessionsCompanion.insert(
            id: id,
            mode: 'write',
            startedAt: started,
            durationS: Value(_seconds),
            llmBackend: Value(backend),
            payloadJson: Value(jsonEncode({
              'prompt': letterTasks[_index].$1,
              'text': _text.text,
              'feedback': feedback,
            })),
            updatedAt: Value(now),
          ),
          mode: InsertMode.insertOrReplace,
        );
    final minutes = (_seconds / 60).round() - _logged;
    if (_logged == 0 || minutes > 0) {
      final add = max(1, minutes);
      _logged += add;
      await widget.repo
          .logActivity(add, 'writing', detail: {'words': _wordCount});
    }
  }

  void _newLetter() {
    _sessionId = null;
    _startedAt = null;
    _seconds = 0;
    _logged = 0;
  }

  void _nextTask() => setState(() {
        _index = (_index + 1) % letterTasks.length;
        _newLetter();
      });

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
    final (et, en) = letterTasks[_index];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            title: TapText(et,
                english: en, repo: widget.repo, tokens: t, l: l),
            subtitle: Text(en, style: TextStyle(color: t.textSecondary)),
            trailing: IconButton(
              tooltip: l.t('Another task', 'Teine ülesanne'),
              icon: const Icon(Icons.refresh),
              onPressed: _nextTask,
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _text,
          maxLines: 10,
          onChanged: (_) {
            _clock.touch();
            if (_text.text.isEmpty) _newLetter();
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
            ],
          ),
        ),
        LetterCheck(
          key: ValueKey(_index),
          repo: widget.repo,
          tokens: t,
          l: l,
          config: widget.config,
          task: et,
          text: _text.text,
          nlp: widget.nlp,
          onStart: _stopClocks,
          onDone: _save,
        ),
      ],
    );
  }
}
