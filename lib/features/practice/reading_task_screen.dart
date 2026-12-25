import 'package:material_ui/material_ui.dart';

import '../../data/practice_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/listening.dart';
import '../../domain/study_clock.dart';
import '../../theme/tokens.dart';
import '../shared/leave_guard.dart';
import '../shared/study_watch.dart';
import '../shared/tap_text.dart';
import 'exercises_screen.dart' show exerciseKind;
import 'question_view.dart';

/// Read, answer, check. Words can be looked up only after checking, so that
/// the answers come from reading the text as a whole.
class ReadingTaskScreen extends StatefulWidget {
  final PracticeRepo repo;
  final ListenEntry entry;
  final RadaTokens tokens;
  final L10n l;
  final StudyClock? clock;
  const ReadingTaskScreen(
      {super.key,
      required this.repo,
      required this.entry,
      required this.tokens,
      required this.l,
      this.clock});

  @override
  State<ReadingTaskScreen> createState() => _ReadingTaskScreenState();
}

class _ReadingTaskScreenState extends State<ReadingTaskScreen> {
  late final _clock = widget.clock ?? StudyClock();
  bool _saving = false;
  final _scroll = ScrollController();
  late List<int?> _given = List.filled(_task.questions.length, null);
  bool _checked = false;

  ListenTask get _task => widget.entry.task;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_saving || _checked) return;
    _saving = true;
    try {
      await widget.repo
          .saveExercise(widget.entry, _given, seconds: _clock.seconds);
    } finally {
      _saving = false;
    }
    if (!mounted) return;
    setState(() => _checked = true);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _again() => setState(() {
        _given = List.filled(_task.questions.length, null);
        _checked = false;
        _clock
          ..reset()
          ..touch();
      });

  @override
  Widget build(BuildContext context) => LeaveGuard(
        unsaved: !_checked && _given.any((g) => g != null),
        l: widget.l,
        child: StudyWatch(clock: _clock, child: _page()),
      );

  Widget _page() => Scaffold(
        appBar: AppBar(title: Text(_task.title)),
        body: LayoutBuilder(builder: (context, box) {
          // Side by side where there is room, so that nothing scrolls away.
          if (box.maxWidth >= 840) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                      child: ListView(
                          primary: false,
                          padding: const EdgeInsets.all(20),
                          children: _text())),
                  const VerticalDivider(width: 1),
                  Expanded(
                      child: ListView(
                          controller: _scroll,
                          padding: const EdgeInsets.all(20),
                          children: [..._result(), ..._questions()])),
                ]),
              ),
            );
          }
          return ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                ..._result(),
                ..._text(),
                const Divider(height: 24),
                ..._questions(),
              ]);
        }),
      );

  List<Widget> _result() => [
        if (_checked) ...[
          ResultView(
              task: _task,
              given: _given,
              tokens: widget.tokens,
              l: widget.l,
              onAgain: _again),
          const Divider(height: 24),
        ],
      ];

  List<Widget> _text() {
    final t = widget.tokens;
    final l = widget.l;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    const reading = TextStyle(fontSize: 16, height: 1.5);
    return [
      Text(
          _checked
              ? l.t('Tap a word for its meaning.', 'Puuduta sõna.')
              : exerciseKind(_task.kind, l),
          style: small),
      if (widget.entry.backend == 'local')
        Text(
            l.t('Written by a local model: the Estonian may contain mistakes.',
                'Kohaliku mudeli tekst võib sisaldada vigu.'),
            style: TextStyle(color: t.warning, fontSize: 13)),
      const SizedBox(height: 8),
      for (final p in _task.lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _checked
              ? TapText(p.text,
                  style: reading, repo: widget.repo.repo, tokens: t, l: l)
              : Text(p.text, style: reading),
        ),
    ];
  }

  List<Widget> _questions() => [
        for (final (i, q) in _task.questions.indexed)
          QuestionView(
            number: i + 1,
            question: q,
            given: _given[i],
            checked: _checked,
            tokens: widget.tokens,
            l: widget.l,
            onPick: (n) => setState(() => _given[i] = n),
          ),
        if (!_checked)
          FilledButton(
            onPressed: _given.contains(null) ? null : _check,
            child: Text(widget.l.short('Check', 'Kontrolli')),
          ),
      ];
}
