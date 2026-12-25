import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../data/repo.dart';
import '../../domain/l10n.dart';
import '../../domain/speaking_exam.dart';
import '../../theme/tokens.dart';
import 'exam_controller.dart';
import 'exam_io.dart';
import 'exam_report_screen.dart';
import 'exam_screen.dart';

String clockText(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Two lines, so that a long topic is not cut off on a phone.
Widget examTitle(BuildContext context, String title, String topic) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 18)),
        Text(topic, style: Theme.of(context).textTheme.bodySmall),
      ],
    );

/// Start page of the speaking exam: what will happen, what works on this
/// device, and earlier attempts.
class ExamTab extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final ExamHost host;

  const ExamTab({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.host,
  });

  @override
  State<ExamTab> createState() => _ExamTabState();
}

class _ExamTabState extends State<ExamTab> {
  bool _typed = false;
  bool? _stt;
  bool? _llm;
  String? _error;
  bool _starting = false;
  List<ExamRecord> _past = const [];

  /// Exams that were cut off, with their tasks.
  List<(ExamRecord, ExamPaper)> _cut = const [];

  /// The next exam, drawn early so that its voices can be prepared.
  ExamPaper? _paper;
  int _voicesReady = 0, _voicesTotal = 0;
  bool _voicesDown = false;

  @override
  void initState() {
    super.initState();
    _check();
    _load();
  }

  @override
  void dispose() {
    widget.host.stopPreparing();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() => _stt = _llm = null);
    widget.host.sttReady().then((ok) {
      if (!mounted) return;
      setState(() => _stt = ok);
      _prepare();
    });
    widget.host.llmReady().then((ok) {
      if (!mounted) return;
      setState(() => _llm = ok);
      _prepare();
    });
  }

  Future<void> _load() async {
    final past = await widget.repo.speakingExams();
    final cut = await widget.repo.cutExams();
    final bank = SpeakingBank.parse(
        await rootBundle.loadString('assets/seed/speaking.json'));
    if (!mounted) return;
    setState(() {
      _cut = [
        for (final r in cut)
          if (ExamPaper.of(bank, r) case final paper?) (r, paper)
      ];
      final ids = {for (final (r, _) in _cut) r.id};
      _past = [
        for (final r in past)
          if (!ids.contains(r.id)) r
      ];
    });
    // The same draw until it has been used: opening this page often must not
    // fetch new voices each time.
    var seed = int.tryParse(await widget.repo.getSetting(_seedKey) ?? '');
    if (seed == null) {
      seed = Random().nextInt(1 << 30);
      await widget.repo.setSetting(_seedKey, '$seed');
    }
    if (!mounted) return;
    setState(() => _paper = ExamPaper.draw(bank, Random(seed),
        avoid: {...?past.firstOrNull?.taskIds}));
    _prepare();
  }

  static const _seedKey = 'exam_next_seed';

  bool get _dialogue =>
      (_typed || (_stt ?? false)) && (_llm ?? false);

  void _prepare() {
    final paper = _paper;
    if (paper == null || _stt == null || _llm == null) return;
    final lines = ExamScript(paper).lines(dialogue: _dialogue);
    setState(() {
      _voicesReady = 0;
      _voicesTotal = lines.toSet().length;
      _voicesDown = false;
    });
    widget.host.prepareVoices(lines, (ready, gaveUp) {
      if (mounted) {
        setState(() {
          _voicesReady = ready;
          _voicesDown = gaveUp;
        });
      }
    });
  }

  Future<void> _start([(ExamRecord, ExamPaper)? cut]) async {
    final typed = cut?.$1.typed ?? _typed;
    setState(() {
      _starting = true;
      _error = null;
    });
    if (!typed && !await widget.host.micAllowed()) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = widget.l.t(
            'The microphone is not allowed. Allow it in your system settings, or type your answers.',
            'Mikrofoni luba puudub. Luba see seadetes või kirjuta vastused.');
      });
      return;
    }
    final paper = cut?.$2 ?? _paper!;
    if (cut == null) {
      await widget.repo.setSetting(_seedKey, '');
    } else {
      widget.host.prepareVoices(
          ExamScript(paper)
              .lines(dialogue: (typed || _stt!) && _llm!),
          (ready, gaveUp) {});
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ExamScreen(
        repo: widget.repo,
        tokens: widget.tokens,
        l: widget.l,
        host: widget.host,
        paper: paper,
        typed: typed,
        canTranscribe: _stt!,
        canChat: _llm!,
        cut: cut?.$1,
      ),
    ));
    if (!mounted) return;
    setState(() => _starting = false);
    _load();
  }

  /// Ends a cut-off exam where it is; it counts as study like any other that
  /// was stopped early.
  Future<void> _finish(ExamRecord r) async {
    setState(() {
      _starting = true;
      _cut = [
        for (final c in _cut)
          if (c.$1 != r) c
      ];
    });
    final minutes = max(1, (r.rest!.spentSeconds / 60).round());
    r.rest = null;
    await widget.repo.saveSpeakingExam(r);
    await widget.repo.setExamOpen(r.id, false);
    await widget.repo.logActivity(minutes, 'speech',
        detail: {'mode': 'speaking_exam'});
    if (!mounted) return;
    setState(() => _starting = false);
    await _open(r, askFeedback: _llm ?? false);
  }

  Future<void> _open(ExamRecord r, {bool askFeedback = false}) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ExamReportScreen(
          repo: widget.repo,
          tokens: widget.tokens,
          l: widget.l,
          host: widget.host,
          record: r,
          askFeedback: askFeedback),
    ));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final ready = _stt != null && _llm != null && _paper != null;
    final dialogue = _dialogue;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final c in _cut) _cutCard(t, l, c, ready),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.t('B1 speaking exam', 'B1 rääkimiseksam'),
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    _step(t, '1', '7 min',
                        l.t('Questions on a topic, then plan something together',
                            'Küsimused ja ühine otsus')),
                    _step(t, '2', '5 min',
                        l.t('A phone call from a card: first ask, then answer',
                            'Rollimäng kaardi järgi')),
                    const SizedBox(height: 8),
                    Text(
                      l.t('About 15 minutes. No corrections until the end, as in the real exam. The tasks were written by AI for Rada, not by Harno.',
                          'Umbes 15 minutit. Parandused tulevad lõpus. Ülesanded kirjutas tehisintellekt, mitte Harno.'),
                      style: TextStyle(color: t.textSecondary, fontSize: 13),
                    ),
                    const Divider(height: 24),
                    Wrap(spacing: 8, children: [
                      ChoiceChip(
                        avatar: const Icon(Icons.mic, size: 18),
                        showCheckmark: false,
                        label: Text(l.short('Speak', 'Räägin')),
                        selected: !_typed,
                        onSelected: (_) {
                          setState(() => _typed = false);
                          _prepare();
                        },
                      ),
                      ChoiceChip(
                        avatar: const Icon(Icons.keyboard, size: 18),
                        showCheckmark: false,
                        label: Text(l.short('Type', 'Kirjutan')),
                        selected: _typed,
                        onSelected: (_) {
                          setState(() => _typed = true);
                          _prepare();
                        },
                      ),
                    ]),
                    const SizedBox(height: 8),
                    if (!_typed)
                      _status(
                          t,
                          _stt,
                          l.t('Your speech becomes text', 'Kõne tekstiks'),
                          l.t('Whisper cannot be reached: answers are only recorded. You can turn them into text later.',
                              'Whisper ei vasta: vastused salvestatakse, teksti saab hiljem.')),
                    _status(
                        t,
                        ready ? dialogue : null,
                        l.t('The other candidate reacts to you',
                            'Teine eksamineeritav vastab sulle'),
                        l.t('The other candidate cannot react: you plan alone, and the phone call follows the card',
                            'Teine eksamineeritav ei vasta: planeerid üksi')),
                    _status(
                        t,
                        ready ? dialogue : null,
                        l.t('Feedback at the end', 'Tagasiside lõpus'),
                        l.t('No feedback at the end', 'Tagasisidet ei tule')),
                    _status(
                        t,
                        _voicesDown
                            ? false
                            : ready && _voicesReady >= _voicesTotal
                                ? true
                                : null,
                        _voicesReady < _voicesTotal
                            ? l.t(
                                'Voices ready: $_voicesReady of $_voicesTotal. You can start already',
                                'Hääled: $_voicesReady/$_voicesTotal')
                            : l.t('Voices ready', 'Hääled valmis'),
                        l.t('The voice service is not answering: some lines will only be text',
                            'Hääleteenus ei vasta: osa repliike on ainult tekstina')),
                    const SizedBox(height: 12),
                    Row(children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: Text(l.short('Start exam', 'Alusta')),
                        onPressed: ready && !_starting ? () => _start() : null,
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: l.t('Check again', 'Kontrolli uuesti'),
                        icon: const Icon(Icons.refresh),
                        onPressed: ready ? _check : null,
                      ),
                    ]),
                    if (_error != null && _cut.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_error!,
                            style: TextStyle(color: t.error)),
                      ),
                  ],
                ),
              ),
            ),
            if (_past.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
                child: Text(l.t('Earlier attempts', 'Varasemad katsed'),
                    style: Theme.of(context).textTheme.titleSmall),
              ),
              for (final r in _past)
                Card(
                  child: ListTile(
                    dense: true,
                    title: Text(r.title),
                    subtitle: Text(
                        '${_date(r.startedAt)} · 1: ${clockText(r.task1Seconds)} · 2: ${clockText(r.task2Seconds)}${r.rest == null ? '' : ' · ${l.t('not finished', 'pooleli')}'}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(r),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cutCard(RadaTokens t, L10n l, (ExamRecord, ExamPaper) cut,
      bool ready) {
    final (r, _) = cut;
    final part = r.mine.last.part;
    final task2 = r.rest!.discussed ||
        part == ExamPart.ask ||
        part == ExamPart.answer;
    final left = max(
        0,
        task2
            ? task2Limit.inSeconds - r.task2Seconds
            : task1Limit.inSeconds - r.task1Seconds);
    final n = r.mine.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.t('This exam was cut off', 'See eksam jäi pooleli'),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
              '${r.title} · ${_date(r.startedAt)} · ${l.short('Task', 'Ülesanne')} ${task2 ? 2 : 1}'),
          const SizedBox(height: 4),
          Text(
              l.t('${n == 1 ? '1 answer is' : '$n answers are'} saved, and ${clockText(left)} of this task is left. It goes on right after your last answer.',
                  'Vastuseid on salvestatud $n, aega on selles ülesandes ${clockText(left)}. Eksam jätkub sealt, kus see katkes.'),
              style: TextStyle(color: t.textSecondary, fontSize: 13)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: Text(l.short('Continue', 'Jätka')),
              onPressed: ready && !_starting ? () => _start(cut) : null,
            ),
            TextButton(
              onPressed: _starting ? null : () => _finish(r),
              child: Text(l.t('Finish and see report', 'Lõpeta')),
            ),
          ]),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child:
                  Text(_error!, style: TextStyle(color: t.error)),
            ),
        ]),
      ),
    );
  }

  static String _date(DateTime d) => '${d.day}.${d.month}.${d.year}';

  Widget _step(RadaTokens t, String n, String time, String what) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 20,
                child: Text(n,
                    style: TextStyle(
                        color: t.accent, fontWeight: FontWeight.w700))),
            SizedBox(
                width: 52,
                child: Text(time, style: TextStyle(color: t.textSecondary))),
            Expanded(child: Text(what)),
          ],
        ),
      );

  Widget _status(RadaTokens t, bool? ok, String yes, String no) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
                ok == null
                    ? Icons.hourglass_empty
                    : ok
                        ? Icons.check_circle
                        : Icons.info_outline,
                size: 16,
                color: ok == true ? t.success : t.textSecondary),
            const SizedBox(width: 8),
            Expanded(
                child: Text(ok == false ? no : yes,
                    style: TextStyle(color: t.textSecondary, fontSize: 13))),
          ],
        ),
      );
}
