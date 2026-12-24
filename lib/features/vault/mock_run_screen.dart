import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/repo.dart';
import '../../domain/answer_keys.dart';
import '../../domain/l10n.dart';
import '../../domain/mock_time.dart';
import '../../services/asset_service.dart';
import '../../services/export_service.dart';
import '../../theme/tokens.dart';
import 'audio_player_widget.dart';
import 'mock_task.dart';

/// Timed listening or reading (spec §7), one task or a whole section: the PDF
/// opens alongside, recordings play here, and answers are graded against the
/// key.
class MockRunScreen extends StatefulWidget {
  final Repo repo;
  final AssetService assets;
  final DataFiles files;
  final RadaTokens tokens;
  final L10n l;
  final String title;
  final String section;
  final List<MockTask> tasks;

  /// Told the percentage once it has been saved.
  final void Function(double pct)? onResult;

  /// Replaces the sound player in tests.
  final Widget Function(String path, void Function(bool ok) onLoaded)? player;

  const MockRunScreen({
    super.key,
    required this.repo,
    required this.assets,
    this.files = const DataFiles(),
    required this.tokens,
    required this.l,
    required this.title,
    required this.section,
    required this.tasks,
    this.onResult,
    this.player,
  });

  @override
  State<MockRunScreen> createState() => _MockRunScreenState();
}

class _Task {
  final MockTask task;
  final List<TextEditingController> answers;
  String? audioPath;
  bool failed = false;
  bool loaded = false;
  bool leftOut = false;
  _Task(this.task)
      : answers = [for (final _ in task.key.answers) TextEditingController()];

  bool get ready => leftOut || task.audio == null || loaded;
}

class _MockRunScreenState extends State<MockRunScreen> {
  late final List<_Task> _tasks = [for (final t in widget.tasks) _Task(t)];
  Iterable<_Task> get _counted => _tasks.where((t) => !t.leftOut);

  /// Official time, shared out by question.
  int get _limitS => mockLimit(widget.section,
          _counted.fold(0, (n, t) => n + t.answers.length))
      .inSeconds;

  /// Runs once there is something to work on: listening waits for its
  /// recordings.
  final _watch = Stopwatch();
  Timer? _ticker;
  bool _submitting = false;
  double? _resultPct;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
      if (_watch.isRunning && _watch.elapsed.inSeconds >= _limitS) {
        _submit();
      }
    });
    for (final t in _tasks) {
      _prepareAudio(t);
    }
  }

  void _maybeStart() {
    if (_resultPct == null && _counted.isNotEmpty && _tasks.every((t) => t.ready)) {
      _watch.start();
    }
  }

  Future<void> _prepareAudio(_Task t) async {
    final audio = t.task.audio;
    if (audio == null) {
      _maybeStart();
      return;
    }
    setState(() => t.failed = false);
    try {
      final path = await widget.assets.ensureDownloaded(audio);
      if (mounted) setState(() => t.audioPath = path);
    } catch (_) {
      if (mounted) setState(() => t.failed = true);
    }
  }

  Future<void> _audioLoaded(_Task t, bool ok) async {
    if (ok) {
      t.loaded = true;
      _maybeStart();
      return;
    }
    await widget.assets.discard(t.audioPath!);
    if (!mounted) return;
    setState(() {
      t.audioPath = null;
      t.failed = true;
    });
  }

  Future<void> _ownFile(_Task t) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final sound = await widget.files.pickSound();
      if (sound == null) return;
      final path = await widget.assets.useOwnFile(t.task.audio!, sound);
      if (!mounted) return;
      setState(() {
        t.failed = false;
        t.audioPath = path;
      });
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    for (final t in _tasks) {
      for (final c in t.answers) {
        c.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _openPdf(MockTask t) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (Platform.isAndroid) {
        await launchUrl(Uri.parse(t.sheet.remoteUrl),
            mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(Uri.file(await widget.assets.ensureDownloaded(t.sheet)));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    _submitting = true;
    _watch.stop();
    _ticker?.cancel();
    final counted = _counted.toList();
    final given = [for (final t in counted) ...t.answers.map((c) => c.text)];
    final keys = [for (final t in counted) ...t.task.key.answers];
    var correct = 0;
    for (var i = 0; i < keys.length; i++) {
      if (answerFits(given[i], keys[i])) correct++;
    }
    final pct = 100.0 * correct / keys.length;
    await widget.repo.saveMockResult(
      section: widget.section,
      assetId: [for (final t in counted) t.task.sheet.id].join('+'),
      given: given,
      correct: keys,
      pct: pct,
      durationS: _watch.elapsed.inSeconds,
    );
    widget.onResult?.call(pct);
    if (mounted) setState(() => _resultPct = pct);
  }

  Future<void> _askToLeave() async {
    final l = widget.l;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.t('Leave without a result?', 'Kas lahkud tulemuseta?')),
        content: Text(l.t('Your answers will be lost.', 'Vastused kaovad.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l.short('Leave', 'Lahku'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.short('Keep going', 'Jätka'))),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final left = max(0, _limitS - _watch.elapsed.inSeconds);
    final started = _resultPct == null &&
        _tasks.any((t) => t.answers.any((c) => c.text.isNotEmpty));

    return PopScope(
      canPop: !started,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _askToLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            if (_resultPct == null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Text(minutesSeconds(left),
                      style: TextStyle(
                          color: left < 60 ? t.warning : t.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 18)),
                ),
              ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_resultPct != null) _resultCard(t, l),
                  for (final task in _tasks) ..._taskView(t, l, task),
                  const SizedBox(height: 12),
                  if (_resultPct == null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.check),
                        label: Text(l.t('Submit', 'Esita')),
                        // Without the recording a result would mean nothing.
                        onPressed: _watch.isRunning ? _submit : null,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _taskView(RadaTokens t, L10n l, _Task task) {
    final hint = task.task.hint;
    final several = _tasks.length > 1;
    return [
      if (several)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(MockTask.groupOf(task.task.sheet),
              style: Theme.of(context).textTheme.titleMedium),
        ),
      if (task.leftOut)
        Text(l.t('Left out: it does not count', 'Välja jäetud, ei loe'),
            style: TextStyle(color: t.textSecondary))
      else ...[
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(l.t('Open task PDF', 'Ava ülesande PDF')),
            onPressed: () => _openPdf(task.task),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
              hint != null
                  ? l.t(hint.$1, hint.$2)
                  : l.t('The answers are printed at the end of the same PDF: stop before them.',
                      'Vastused on sama PDF-i lõpus: ära neid vaata.'),
              style: TextStyle(color: t.textSecondary, fontSize: 13)),
        ),
        if (task.task.audio != null) _audioCard(l, task, several),
        const SizedBox(height: 8),
        for (final (i, c) in task.answers.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: TextField(
              controller: c,
              enabled: _resultPct == null,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: '${task.task.key.first + i}',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
      ],
    ];
  }

  Widget _audioCard(L10n l, _Task task, bool several) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: task.failed
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.t(
                        'The recording could not be loaded. The clock is waiting.',
                        'Heli ei saanud laadida. Kell ootab.')),
                    Wrap(children: [
                      TextButton.icon(
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(l.short('Try again', 'Proovi uuesti')),
                        onPressed: () => _prepareAudio(task),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.audio_file_outlined, size: 18),
                        label: Text(l.t('Use my own file', 'Kasuta oma faili')),
                        onPressed: () => _ownFile(task),
                      ),
                      if (several && !_watch.isRunning)
                        TextButton(
                          onPressed: () => setState(() {
                            task.leftOut = true;
                            _maybeStart();
                          }),
                          child: Text(l.short('Leave out', 'Jäta välja')),
                        ),
                    ]),
                  ],
                )
              : task.audioPath == null
                  ? const LinearProgressIndicator()
                  : widget.player?.call(
                          task.audioPath!, (ok) => _audioLoaded(task, ok)) ??
                      AudioPlayerWidget(
                          key: ValueKey(task.audioPath),
                          filePath: task.audioPath!,
                          title: task.task.audio!.title,
                          onLoaded: (ok) => _audioLoaded(task, ok)),
        ),
      );

  Widget _resultCard(RadaTokens t, L10n l) {
    final pct = _resultPct!;
    final color = pct >= 60 ? t.success : (pct >= 45 ? t.warning : Colors.red);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${pct.toStringAsFixed(0)}%',
                style: Theme.of(context)
                    .textTheme
                    .displaySmall
                    ?.copyWith(color: color, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(pct >= 60
                ? l.t('Above the 60% pass line', 'Üle 60% lävendi')
                : pct >= 45
                    ? l.t('Below pass (60%), above retake lockout (45%)',
                        'Alla lävendi (60%), üle 45%')
                    : l.t('Below 45% — on the real exam this triggers a 6-month retake lockout',
                        'Alla 45% — päris eksamil 6-kuuline ootekord')),
            const SizedBox(height: 8),
            for (final task in _counted)
              for (final (i, key) in task.task.key.answers.indexed)
                if (!answerFits(task.answers[i].text, key))
                  Text(
                      '${task.task.key.first + i}: ${task.answers[i].text.isEmpty ? "—" : task.answers[i].text} → $key',
                      style: TextStyle(color: t.textSecondary)),
          ],
        ),
      ),
    );
  }
}
