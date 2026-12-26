import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show AppExitResponse;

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

  /// Where to start, unless an unfinished text waits.
  final WritingKind kind;

  const WriteTab({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.config,
    this.nlp = const TartuNlp(),
    this.kind = WritingKind.letter,
  });

  @override
  State<WriteTab> createState() => _WriteTabState();
}

/// One letter: its entry, writing time and minutes already logged.
class _Letter {
  String? sessionId;
  DateTime? startedAt;
  int seconds = 0;
  int logged = 0;

  /// The text in that entry.
  String saved = '';
}

class _WriteTabState extends State<WriteTab>
    with AutomaticKeepAliveClientMixin {
  // Switching tabs must not throw an unfinished letter away.
  @override
  bool get wantKeepAlive => true;

  late WritingKind _kind = widget.kind;
  late int _index = Random().nextInt(writingTasks(_kind).length);
  WritingTask get _task => writingTasks(_kind)[_index];

  /// Tasks written before, by their Estonian text.
  Set<String> _written = const {};
  final _text = TextEditingController();

  _Letter _letter = _Letter();
  String? _left;

  /// Time spent writing; waiting for feedback does not count.
  final _clock = StudyClock();
  late final _life = AppLifecycleListener(
      onHide: () {
        _clock.hide();
        _keepDraft().ignore();
      },
      onShow: _shown,
      onExitRequested: () async {
        try {
          await _keepDraft();
        } catch (_) {}
        return AppExitResponse.exit;
      });

  /// The optional exam clock.
  Stopwatch? _exam;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _life; // starts listening
    _begin().ignore();
  }

  static const _draftKey = 'letter_draft';

  /// A letter that is in no entry yet must survive leaving this screen.
  Future<void> _keepDraft() {
    final text = _text.text;
    return widget.repo.setSetting(
        _draftKey,
        text.trim().isEmpty || text == _letter.saved
            ? ''
            : jsonEncode({
                'prompt': _task.et,
                'text': text,
                'id': _letter.sessionId,
                'started': _letter.startedAt?.toIso8601String(),
                'seconds': _letter.seconds + _clock.seconds,
                'logged': _letter.logged,
              }));
  }

  Future<void> _begin() async {
    final rows = await (widget.repo.db.select(widget.repo.db.practiceSessions)
          ..where((p) => p.mode.equals('write') & p.deleted.equals(false)))
        .get();
    _written = {
      for (final p in rows)
        // A mock holds both of its tasks.
        ...?(jsonDecode(p.payloadJson ?? '{}')['prompt'] as String?)?.split('\n')
    };
    if (!mounted) return;
    if (_text.text.isEmpty) setState(_pick);
    await _findDraft();
  }

  /// One not written yet, as long as there are any.
  void _pick() {
    final all = writingTasks(_kind);
    final open = [
      for (final (i, t) in all.indexed)
        if (!_written.contains(t.et)) i
    ];
    _index = open.isEmpty
        ? Random().nextInt(all.length)
        : open[Random().nextInt(open.length)];
  }

  Future<void> _findDraft() async {
    final draft = await widget.repo.getSetting(_draftKey) ?? '';
    if (draft.isEmpty || !mounted || _text.text.isNotEmpty) return;
    final j = jsonDecode(draft) as Map<String, dynamic>;
    final kind = WritingKind.values
        .where((k) => writingTasks(k).any((t) => t.et == j['prompt']))
        .firstOrNull;
    if (kind == null) return;
    setState(() {
      _kind = kind;
      _index = writingTasks(kind).indexWhere((t) => t.et == j['prompt']);
      _text.text = j['text'] as String;
      _letter
        ..sessionId = j['id'] as String?
        ..startedAt = DateTime.tryParse(j['started'] as String? ?? '')
        ..seconds = j['seconds'] as int
        ..logged = j['logged'] as int;
    });
  }

  TabController? _tabs;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabs?.removeListener(_turn);
    _tabs = DefaultTabController.maybeOf(context)?..addListener(_turn);
  }

  /// Time on another tab is not writing time. Typing goes on counting.
  void _turn() {
    if (_tabs?.index != 2) _clock.rest();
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
    _left = _text.text;
    _keepDraft().ignore();
    _tabs?.removeListener(_turn);
    _life.dispose();
    _ticker?.cancel();
    _text.dispose();
    super.dispose();
  }

  int get _wordCount => _count(_text.text);

  static int _count(String text) =>
      text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

  void _stopClocks() {
    _letter.seconds += _clock.seconds;
    _clock.reset();
    _exam?.stop();
    _ticker?.cancel();
  }

  /// One entry per letter: checking it again updates that entry.
  Future<void> _save(_Letter letter, String task, String text, String backend,
      String feedback) async {
    if (_count(text) < 20) return; // a sentence tried out is not a letter
    final now = DateTime.now();
    final id = letter.sessionId ??= 'ps-${now.microsecondsSinceEpoch}';
    final started = letter.startedAt ??=
        now.subtract(Duration(seconds: letter.seconds));
    await widget.repo.db.into(widget.repo.db.practiceSessions).insert(
          PracticeSessionsCompanion.insert(
            id: id,
            mode: 'write',
            startedAt: started,
            durationS: Value(letter.seconds),
            llmBackend: Value(backend),
            payloadJson: Value(jsonEncode({
              'prompt': task,
              'text': text,
              'feedback': feedback,
            })),
            updatedAt: Value(now),
          ),
          mode: InsertMode.insertOrReplace,
        );
    letter.saved = text;
    if (mounted) setState(() => _written = {..._written, task});
    final minutes = (letter.seconds / 60).round() - letter.logged;
    if (letter.logged == 0 || minutes > 0) {
      final add = max(1, minutes);
      letter.logged += add;
      await widget.repo
          .logActivity(add, 'writing', detail: {'words': _count(text)});
    }
    // Left before the answer came: the draft has become this entry.
    if (!mounted && _left == text) await widget.repo.setSetting(_draftKey, '');
  }

  void _newLetter() => _letter = _Letter();

  void _nextTask([WritingKind? kind]) => setState(() {
        if (kind == null) {
          _index = (_index + 1) % writingTasks(_kind).length;
        } else {
          _kind = kind;
          _pick();
        }
        final saved = _letter.saved;
        _newLetter();
        _letter.saved = saved; // the text stays, and is in the last entry
      });

  Widget _examClock(RadaTokens t, L10n l) {
    final exam = _exam;
    final limit = _kind == WritingKind.letter ? letterLimit : messageLimit;
    final left = limit.inSeconds - (exam?.elapsed.inSeconds ?? 0);
    return TextButton.icon(
      onPressed: _toggleExam,
      style: exam != null && left < 60
          ? TextButton.styleFrom(foregroundColor: t.warning)
          : null,
      icon: Icon(exam == null ? Icons.timer_outlined : Icons.timer_off_outlined,
          size: 18),
      label: Text(exam == null
          ? '${limit.inMinutes} min'
          : left >= 0
              ? minutesSeconds(left)
              : '+${minutesSeconds(-left)}'),
    );
  }

  Widget _phrases(RadaTokens t, L10n l, WritingTask task) => ExpansionTile(
        key: PageStorageKey('phrases ${task.et}'),
        shape: const Border(),
        leading: Icon(Icons.lightbulb_outline, color: t.accent),
        title: Text(l.t('Useful phrases', 'Kasulikud väljendid')),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (et, en) in task.phrases) ...[
            Text(et),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(en,
                  style: TextStyle(color: t.textSecondary, fontSize: 13)),
            ),
          ],
        ],
      );

  /// Opens only after an attempt: reading it first would spoil the exercise.
  Widget _sample(RadaTokens t, L10n l, WritingTask task) {
    final need = _kind.words ~/ 2;
    final open = _wordCount >= need || _written.contains(task.et);
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    final title = Text(l.t('Sample answer', 'Näidisvastus'));
    if (!open) {
      return ListTile(
        leading: Icon(Icons.lock_outline, color: t.textSecondary),
        title: title,
        subtitle: Text(l.t('Opens once you have written $need words',
            'Avaneb, kui oled kirjutanud $need sõna')),
      );
    }
    return ExpansionTile(
      key: PageStorageKey('sample ${task.et}'),
      shape: const Border(),
      leading: Icon(Icons.article_outlined, color: t.accent),
      title: title,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final part in task.sample.split('\n'))
          if (part.isEmpty)
            const SizedBox(height: 10)
          else
            TapText(part, repo: widget.repo, tokens: t, l: l),
        const SizedBox(height: 8),
        Text(
            l.t('One way to do it. AI wrote it and a grammar check read it, a native speaker did not.',
                'Üks võimalus. Selle kirjutas tehisintellekt ja seda kontrollis grammatikaprogramm, mitte emakeelne kõneleja.'),
            style: small),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = widget.tokens;
    final l = widget.l;
    final task = _task;
    final et = task.et, en = task.en;
    final done =
        writingTasks(_kind).where((x) => _written.contains(x.et)).length;
    final letter = _letter, text = _text.text;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(spacing: 8, children: [
              for (final k in WritingKind.values)
                ChoiceChip(
                  label: Text(k == WritingKind.message
                      ? l.short('Message', 'Sõnum')
                      : l.short('Letter', 'Kiri')),
                  selected: _kind == k,
                  onSelected: (_) {
                    if (k != _kind) _nextTask(k);
                  },
                ),
            ]),
            Text(
                l.t('$done of ${writingTasks(_kind).length} written',
                    'Kirjutatud $done/${writingTasks(_kind).length}'),
                style: TextStyle(color: t.textSecondary, fontSize: 13)),
          ],
        ),
        const SizedBox(height: 8),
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
        _phrases(t, l, task),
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
            hintText: _kind == WritingKind.letter
                ? l.t('Write your letter in Estonian (80–120 words)…',
                    'Kirjuta oma kiri siia (80–120 sõna)…')
                : l.t('Write your message in Estonian (about 50 words)…',
                    'Kirjuta oma sõnum siia (umbes 50 sõna)…'),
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
                      color: _kind.fits(_wordCount)
                          ? t.success
                          : t.textSecondary)),
              _examClock(t, l),
            ],
          ),
        ),
        LetterCheck(
          key: ValueKey(et),
          repo: widget.repo,
          tokens: t,
          l: l,
          config: widget.config,
          task: et,
          text: text,
          nlp: widget.nlp,
          onStart: _stopClocks,
          onDone: (backend, feedback) =>
              _save(letter, et, text, backend, feedback),
        ),
        const SizedBox(height: 8),
        _sample(t, l, task),
      ],
    );
  }
}
