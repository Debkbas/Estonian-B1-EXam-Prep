import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../data/repo.dart';
import '../../domain/l10n.dart';
import '../../domain/speaking_exam.dart';
import '../../theme/tokens.dart';
import 'exam_controller.dart';
import 'exam_io.dart';
import 'exam_report_screen.dart';
import 'exam_tab.dart' show clockText, examTitle;

/// The speaking exam while it runs.
class ExamScreen extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final ExamHost host;
  final ExamPaper paper;
  final bool typed, canTranscribe, canChat;

  /// An exam that was cut off, to go on with.
  final ExamRecord? cut;

  const ExamScreen({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.host,
    required this.paper,
    required this.typed,
    required this.canTranscribe,
    required this.canChat,
    this.cut,
  });

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> {
  late final ExamController _exam = switch (widget.cut) {
    null => ExamController(
        paper: widget.paper,
        io: widget.host,
        typed: widget.typed,
        canTranscribe: widget.canTranscribe,
        canChat: widget.canChat,
        onAnswer: _keep,
      ),
    final cut => ExamController.resume(
        cut,
        paper: widget.paper,
        io: widget.host,
        canTranscribe: widget.canTranscribe,
        canChat: widget.canChat,
        onAnswer: _keep,
      ),
  };
  late final AppLifecycleListener _life;
  final _input = TextEditingController();
  bool _showText = false;
  bool _showTask = false;
  bool _leaving = false;
  int _turnsSeen = 0;

  @override
  void initState() {
    super.initState();
    _exam.addListener(_changed);
    _life = AppLifecycleListener(
      onHide: () => _exam.setAsleep(true),
      onShow: () => _exam.setAsleep(false),
    );
    _run();
  }

  @override
  void dispose() {
    _life.dispose();
    _exam
      ..removeListener(_changed)
      ..dispose();
    _input.dispose();
    super.dispose();
  }

  void _changed() {
    final mine = _exam.turns.where((t) => t.who == ExamVoice.you).length;
    if (mine != _turnsSeen) {
      _turnsSeen = mine;
      _showText = false;
      _input.clear();
    }
    if (mounted) setState(() {});
  }

  late bool _kept = widget.cut != null;
  Future<void> _saving = Future.value();

  void _keep(ExamRecord soFar) {
    _kept = true;
    _saving = _saving
        .then((_) async {
          await widget.repo.saveSpeakingExam(soFar);
          await widget.repo.setExamOpen(soFar.id, soFar.rest != null);
        })
        .catchError((_) {}); // tried again with the next answer
  }

  Future<void> _forget() async {
    await _saving;
    if (_kept) {
      final db = widget.repo.db;
      await (db.update(db.practiceSessions)
            ..where((p) => p.id.equals(_exam.id)))
          .write(PracticeSessionsCompanion(
              payloadJson: const Value(null),
              deleted: const Value(true),
              updatedAt: Value(DateTime.now())));
      await widget.repo.setExamOpen(_exam.id, false);
    }
    await widget.host.deleteRecordings(_exam.id);
  }

  Future<void> _run() async {
    final record = await _exam.run();
    if (record == null) {
      if (_exam.discarded || !_kept) await _forget();
      if (mounted) _leave(null);
      return;
    }
    await _saving;
    await widget.repo.saveSpeakingExam(record);
    await widget.repo.setExamOpen(record.id, false);
    final seconds = _exam.spent.inSeconds;
    await widget.repo.logActivity(max(1, (seconds / 60).round()), 'speech',
        detail: {'mode': 'speaking_exam'});
    await widget.host.pruneRecordings();
    if (mounted) _leave(record);
  }

  void _leave(ExamRecord? record) {
    setState(() => _leaving = true); // lets PopScope through
    final nav = Navigator.of(context);
    // The "stop the exam?" question may still be open on top.
    nav.popUntil((r) => r is! DialogRoute);
    if (record == null) {
      nav.pop();
      return;
    }
    nav.pushReplacement(MaterialPageRoute(
      builder: (_) => ExamReportScreen(
        repo: widget.repo,
        tokens: widget.tokens,
        l: widget.l,
        host: widget.host,
        record: record,
        askFeedback: widget.canChat,
        problems: [
          if (_exam.micFailed)
            widget.l.t('The microphone stopped working, so you typed.',
                'Mikrofon ei töötanud, seega kirjutasid.'),
          if (_exam.transcriptFailed)
            widget.l.t('Some answers could not be turned into text.',
                'Mõnda vastust ei saanud tekstiks teha.'),
          if (_exam.partnerFailed)
            widget.l.t(
                'The other candidate stopped answering, so the rest followed the card.',
                'Teine eksamineeritav ei vastanud enam.'),
        ],
      ),
    ));
  }

  Future<void> _askToStop() async {
    final l = widget.l;
    final answered = _exam.turns.any((t) => t.who == ExamVoice.you);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.t('Stop the exam?', 'Kas lõpetad eksami?')),
        content: Text(l.t('The clock keeps running until you choose.',
            'Kell käib edasi, kuni valid.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: Text(l.short('Discard', 'Kustuta'))),
          if (answered)
            TextButton(
                onPressed: () => Navigator.pop(ctx, 'finish'),
                child: Text(l.t('Finish and see report', 'Lõpeta'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.short('Keep going', 'Jätka'))),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    _exam.end(discard: choice == 'discard');
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final e = _exam;

    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _askToStop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: switch (e.part) {
            ExamPart.warmup => Text(l.t('Warm-up', 'Sissejuhatus')),
            ExamPart.questions ||
            ExamPart.discussion =>
              _title(1, widget.paper.topic.title),
            ExamPart.ask => _title(2, widget.paper.askCard.title),
            ExamPart.answer => _title(2, widget.paper.answerCard.title),
          },
          actions: [if (e.limit != null) _clock(t, l)],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _promptCard(t, l),
                      const SizedBox(height: 8),
                      ..._paper(t, l),
                    ],
                  ),
                ),
                _answerBar(t, l),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(int task, String topic) => examTitle(
      context, '${widget.l.short('Task', 'Ülesanne')} $task', topic);

  Widget _clock(RadaTokens t, L10n l) {
    final left = max(0, (_exam.left.inMilliseconds / 1000).ceil());
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Row(children: [
        Icon(_exam.clockRunning ? Icons.timer_outlined : Icons.pause,
            size: 18, color: t.textSecondary),
        const SizedBox(width: 4),
        Text(clockText(left),
            style: TextStyle(
                fontSize: 18,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: FontWeight.w600,
                color: left <= 30 ? t.warning : t.textPrimary)),
      ]),
    );
  }

  Widget _promptCard(RadaTokens t, L10n l) {
    final e = _exam;
    final examiner = e.promptBy == ExamVoice.examiner;
    final visible = _showText || e.soundFailed;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(examiner ? Icons.record_voice_over : Icons.person,
                  size: 20, color: t.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    examiner
                        ? l.t('Examiner', 'Eksamineerija')
                        : e.part == ExamPart.discussion
                            ? l.t('Other candidate', 'Teine eksamineeritav')
                            : e.part == ExamPart.ask
                                ? l.t('Employee', 'Töötaja')
                                : l.t('Caller', 'Helistaja'),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              if (e.stage == ExamStage.playing || e.replaying)
                Icon(Icons.volume_up, size: 20, color: t.accent),
            ]),
            const SizedBox(height: 8),
            if (e.prompt.isEmpty)
              const LinearProgressIndicator()
            else if (visible)
              Text(e.prompt.join('\n'), style: const TextStyle(fontSize: 17))
            else
              Text(
                  e.stage == ExamStage.yourTurn && !e.replaying
                      ? l.t('Now answer.', 'Nüüd vasta.')
                      : l.t('Listen…', 'Kuula…'),
                  style: TextStyle(color: t.textSecondary, fontSize: 17)),
            if (e.soundFailed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    l.t('No sound: check your connection. Read instead.',
                        'Heli puudub: kontrolli ühendust. Loe teksti.'),
                    style: TextStyle(color: t.warning, fontSize: 13)),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              TextButton.icon(
                icon: const Icon(Icons.replay, size: 18),
                label: Text(_exam.typed
                    ? l.short('Repeat', 'Korda')
                    : l.t('Repeat (restarts your answer)',
                        'Korda (vastus algab uuesti)')),
                onPressed: e.stage == ExamStage.yourTurn && !e.replaying
                    ? e.replay
                    : null,
              ),
              if (!visible)
                TextButton.icon(
                  icon: const Icon(Icons.subject, size: 18),
                  label: Text(l.short('Show text', 'Näita teksti')),
                  onPressed: e.prompt.isEmpty
                      ? null
                      : () => setState(() => _showText = true),
                ),
            ]),
          ],
        ),
      ),
    );
  }

  List<Widget> _paper(RadaTokens t, L10n l) {
    final e = _exam;
    switch (e.part) {
      case ExamPart.warmup:
      case ExamPart.questions:
        return const [];
      case ExamPart.discussion:
        return [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.t('Ideas (you need not use them)', 'Ideekaart'),
                      style: TextStyle(color: t.textSecondary, fontSize: 13)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final i in widget.paper.topic.ideas)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: t.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(t.radius),
                        ),
                        child: Text(i),
                      ),
                  ]),
                  if (_showTask)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(widget.paper.topic.situation),
                    )
                  else
                    TextButton.icon(
                      icon: const Icon(Icons.assignment_outlined, size: 18),
                      label: Text(l.short('Show the task', 'Ülesanne')),
                      onPressed: () => setState(() => _showTask = true),
                    ),
                  if (!e.dialogue)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                          l.t('Nobody will reply here: say your whole plan in one answer.',
                              'Keegi ei vasta: räägi kogu plaan ühe korraga.'),
                          style: TextStyle(
                              color: t.textSecondary, fontSize: 13)),
                    ),
                ],
              ),
            ),
          ),
        ];
      case ExamPart.ask:
      case ExamPart.answer:
        final asking = e.part == ExamPart.ask;
        final card = asking ? widget.paper.askCard : widget.paper.answerCard;
        return [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(card.title,
                      style: Theme.of(context).textTheme.titleMedium),
                  Text(
                      asking
                          ? l.t('You are calling. Ask in full sentences.',
                              'Sina helistad. Küsi täislausetega.')
                          : l.t('You work here. Answer from the card.',
                              'Sina töötad siin. Vasta kaardi järgi.'),
                      style: TextStyle(color: t.textSecondary, fontSize: 13)),
                  const SizedBox(height: 8),
                  for (final (i, item) in card.items.indexed)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      // Which line answers the question is yours to find.
                      color: asking && e.activeItem == i
                          ? t.accent.withValues(alpha: 0.15)
                          : null,
                      child: asking
                          ? Text(item.cue)
                          : Text.rich(TextSpan(children: [
                              TextSpan(
                                  text: '${item.cue.replaceAll('?', '')}: ',
                                  style: TextStyle(color: t.textSecondary)),
                              TextSpan(text: item.info),
                            ])),
                    ),
                ],
              ),
            ),
          ),
        ];
    }
  }

  Widget _answerBar(RadaTokens t, L10n l) {
    final e = _exam;
    final myTurn = e.stage == ExamStage.yourTurn && !e.replaying;
    // Offer an ending once the other candidate has said something.
    final canAgree = e.part == ExamPart.discussion &&
        e.dialogue &&
        e.turns.any((x) =>
            x.part == ExamPart.discussion && x.who == ExamVoice.partner);

    void done({bool lastWord = false}) =>
        e.finishAnswer(_input.text, lastWord: lastWord);

    final String status;
    if (e.limit == null && e.stage == ExamStage.thinking && e.prompt.isEmpty) {
      status = e.turns.isEmpty
          ? l.t('Starting…', 'Algab…')
          : l.t('Writing down your answers…', 'Vastused kirja…');
    } else if (!myTurn) {
      status = e.stage == ExamStage.thinking
          ? l.t('One moment…', 'Üks hetk…')
          : l.t('Listen', 'Kuula');
    } else if (e.timeUp) {
      status = l.t('Time is up: finish your sentence', 'Aeg läbi: lõpeta lause');
    } else {
      status = e.typed
          ? l.t('Your turn: type', 'Sinu kord: kirjuta')
          : l.t('Your turn: speak', 'Sinu kord: räägi');
    }

    return Material(
      color: t.surfaceAlt,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(
                  !myTurn
                      ? Icons.hearing
                      : e.typed
                          ? Icons.keyboard
                          : Icons.fiber_manual_record,
                  size: 18,
                  color: myTurn && !e.typed ? Colors.red : t.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(status,
                      style: TextStyle(
                          color: myTurn && e.timeUp
                              ? t.warning
                              : t.textPrimary))),
            ]),
            if (e.typed) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _input,
                enabled: myTurn,
                autofocus: true,
                minLines: 1,
                maxLines: 4,
                onChanged: e.draft,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  hintText: l.t('Type in Estonian', 'Kirjuta eesti keeles'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton(
                  // A new key per answer moves the focus back here, so Space
                  // and Enter work on a keyboard.
                  key: ValueKey('done-$_turnsSeen-$myTurn'),
                  autofocus: !e.typed,
                  onPressed: myTurn ? done : null,
                  child: Text(l.short('Done', 'Valmis')),
                ),
              ),
              if (canAgree) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: myTurn ? () => done(lastWord: true) : null,
                    child: Text(l.short('Done, we agree', 'Kokku lepitud'),
                        textAlign: TextAlign.center),
                  ),
                ),
              ],
            ]),
          ],
        ),
      ),
    );
  }
}
