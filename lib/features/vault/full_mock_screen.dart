import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/repo.dart';
import '../../domain/exam_dates.dart';
import '../../domain/full_mock.dart';
import '../../domain/l10n.dart';
import '../../services/asset_service.dart';
import '../../services/export_service.dart';
import '../../theme/tokens.dart';
import '../speech/exam_io.dart';
import '../speech/exam_report_screen.dart';
import '../speech/exam_tab.dart';
import '../speech/letter_check.dart';
import '../speech/speech_config.dart';
import 'mock_run_screen.dart';
import 'mock_task.dart';
import 'writing_mock_screen.dart';

/// The whole exam as a rehearsal: writing, listening, reading and speaking in
/// the official order and times. An unfinished one can be continued later.
class FullMockScreen extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final DataFiles files;

  /// Shows this one instead of the latest unfinished one.
  final FullMock? show;

  /// Stand-ins for tests.
  final AssetService? assets;
  final ExamHost? host;

  const FullMockScreen({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    this.files = const DataFiles(),
    this.show,
    this.assets,
    this.host,
  });

  @override
  State<FullMockScreen> createState() => _FullMockScreenState();
}

class _FullMockScreenState extends State<FullMockScreen> {
  late final _assets = widget.assets ?? AssetService(widget.repo.db);
  Speaker? _speaker;
  SpeechConfig? _config;
  List<FullMock> _all = const [];
  FullMock? _mock;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _speaker?.dispose();
    super.dispose();
  }

  /// A writing part cut off by the app closing: the mock it belongs to, its
  /// tasks and texts.
  static const _draft = 'draft_writing';

  Future<Map<String, dynamic>?> _readDraft() async {
    final saved = await widget.repo.getSetting(_draft) ?? '';
    return saved.isEmpty ? null : jsonDecode(saved) as Map<String, dynamic>;
  }

  Future<void> _keepDraft(FullMock m, WritingDraft d) =>
      widget.repo.setSetting(
          _draft,
          d.texts.every((s) => s.trim().isEmpty)
              ? ''
              : jsonEncode({
                  'id': m.id,
                  'started': m.startedAt.toIso8601String(),
                  'paper': m.paper,
                  'tasks': d.tasks,
                  'texts': d.texts,
                  'seconds': d.seconds,
                }));

  Future<void> _load() async {
    final config = await SpeechConfig.load(widget.repo);
    final all = await widget.repo.fullMocks();
    final draft = await _readDraft();
    if (!mounted) return;
    setState(() {
      _config = config;
      _all = all;
      _mock = widget.show ??
          all.where((m) => !m.finished).firstOrNull ??
          (draft == null
              ? null
              : FullMock(
                  id: draft['id'] as String,
                  startedAt: DateTime.parse(draft['started'] as String),
                  paper: draft['paper'] as String));
    });
  }

  ExamHost get _host =>
      widget.host ?? LiveExamHost(_config!, _speaker ??= Speaker());

  void _begin(String paper) {
    final now = DateTime.now();
    setState(() => _mock = FullMock(
        id: 'full-${now.microsecondsSinceEpoch}', startedAt: now, paper: paper));
  }

  Future<void> _start(MockPart part) async {
    if (_busy) return;
    setState(() => _busy = true);
    final m = _mock!;
    try {
      switch (part) {
        case MockPart.writing:
          await _write(m);
        case MockPart.listening:
          await _section(m, 'kuulamine', (p) => m.listening = p);
        case MockPart.reading:
          await _section(m, 'lugemine', (p) => m.reading = p);
        case MockPart.speaking:
          await _speak(m);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _write(FullMock m) async {
    final j = await _readDraft();
    if (!mounted) return;
    final r = await Navigator.of(context).push<WritingResult>(MaterialPageRoute(
        builder: (_) => WritingMockScreen(
            tokens: widget.tokens,
            l: widget.l,
            draft: j == null || j['id'] != m.id
                ? null
                : (
                    tasks: (j['tasks'] as List).cast<int>(),
                    texts: (j['texts'] as List).cast<String>(),
                    seconds: j['seconds'] as int
                  ),
            onDraft: (d) => _keepDraft(m, d))));
    if (r == null) return widget.repo.setSetting(_draft, '');
    m.writing
      ..clear()
      ..addAll(r.texts);
    m.writingSeconds = r.seconds;
    await widget.repo.saveFullMock(m);
    await widget.repo.saveMockWriting(m);
    await widget.repo.setSetting(_draft, '');
  }

  Future<void> _section(
      FullMock m, String section, void Function(double) keep) async {
    final assets = await widget.repo.examAssets();
    if (!mounted) return;
    Future<void>? saved;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MockRunScreen(
        repo: widget.repo,
        assets: _assets,
        files: widget.files,
        tokens: widget.tokens,
        l: widget.l,
        title: section == 'kuulamine'
            ? widget.l.t('Listening', 'Kuulamine')
            : widget.l.t('Reading', 'Lugemine'),
        section: section,
        tasks: sectionTasks(m.paper, section, assets),
        // At once: the result may stay open until the app is closed.
        onResult: (pct) {
          keep(pct);
          saved = widget.repo.saveFullMock(m);
        },
      ),
    ));
    await saved;
  }

  Future<void> _speak(FullMock m) async {
    // One cut off earlier may be finished now, and then counts.
    final before = {
      for (final r in await widget.repo.speakingExams())
        if (r.complete) r.id
    };
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(widget.l.t('Speaking', 'Rääkimine'))),
        body: ExamTab(
            repo: widget.repo,
            tokens: widget.tokens,
            l: widget.l,
            host: _host),
      ),
    ));
    final fresh = (await widget.repo.speakingExams())
        // One that was stopped early is not the whole part.
        .where((r) => r.complete && !before.contains(r.id))
        .firstOrNull;
    if (fresh == null) return;
    m.speakingId = fresh.id;
    await widget.repo.saveFullMock(m);
  }

  Future<void> _skip(MockPart part) async {
    final m = _mock!;
    m.skipped.add(part);
    await widget.repo.saveFullMock(m);
    if (mounted) setState(() {});
  }

  Future<void> _openSpeaking(String id) async {
    final record =
        (await widget.repo.speakingExams()).where((r) => r.id == id).firstOrNull;
    if (record == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ExamReportScreen(
          repo: widget.repo,
          tokens: widget.tokens,
          l: widget.l,
          host: _host,
          record: record),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final m = _mock;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('Full mock exam', 'Terve proovieksam'))),
      body: _config == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: m == null ? _choose(l) : _progress(l, m),
                  ),
                ),
              ),
            ),
    );
  }

  // ---- choosing a paper --------------------------------------------------------

  List<Widget> _choose(L10n l) {
    final t = widget.tokens;
    Widget paper(String id, String title, String what) {
      final times = _all
          .where((m) => m.paper == id && m.finished && m.listeningOrReading)
          .length;
      return Card(
        child: ListTile(
          title: Text(title),
          subtitle: Text(
              times == 0
                  ? what
                  : '$what\n${l.t('Done before, so a result would run high', 'Juba tehtud: tulemus tuleb liiga hea')}',
              style: TextStyle(color: t.textSecondary, fontSize: 13)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _begin(id),
        ),
      );
    }

    return [
      Text(
          l.t('About 2 hours and 15 minutes: writing 35, listening 35, reading 50, speaking 15. Take a break between parts when you need one, or continue another day.',
              'Umbes 2 tundi ja 15 minutit. Osade vahel võid puhata või jätkata teisel päeval.'),
          style: TextStyle(color: t.textSecondary)),
      const SizedBox(height: 12),
      paper(
          'booklet',
          l.t("Harno's booklet", 'Konsultatsioonivihik'),
          l.t('A complete official exam: 30 listening and 33 reading questions',
              'Terve ametlik eksam: 30 + 33 küsimust')),
      paper(
          'samples',
          l.t("Harno's sample tasks", 'Näidisülesanded'),
          l.t('A shorter paper: 26 listening and 29 reading questions, with less time to match',
              'Lühem: 26 + 29 küsimust ja vähem aega')),
      Text(
          l.t('Writing and speaking tasks are written by Rada in the official form.',
              'Kirjutamise ja rääkimise ülesanded on Radalt.'),
          style: TextStyle(color: t.textSecondary, fontSize: 13)),
      if (_all.any((m) => m.finished)) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
          child: Text(l.t('Earlier mocks', 'Varasemad proovid'),
              style: Theme.of(context).textTheme.titleSmall),
        ),
        for (final m in _all.where((m) => m.finished))
          Card(
            child: ListTile(
              dense: true,
              title: Text(dayText(m.startedAt)),
              subtitle: Text(_summary(l, m)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => _mock = m),
            ),
          ),
      ],
    ];
  }

  static String _summary(L10n l, FullMock m) => [
        if (m.listening != null)
          '${l.mode == 'et' ? 'kuulamine' : 'listening'} ${shownPct(m.listening!)}%',
        if (m.reading != null)
          '${l.mode == 'et' ? 'lugemine' : 'reading'} ${shownPct(m.reading!)}%',
      ].join(' · ');

  // ---- one mock ----------------------------------------------------------------

  (IconData, String, String) _about(L10n l, FullMock m, MockPart p) => switch (p) {
        MockPart.writing => (
            Icons.edit_note,
            l.t('Writing', 'Kirjutamine'),
            '35 min'
          ),
        MockPart.listening => (
            Icons.headphones,
            l.t('Listening', 'Kuulamine'),
            '${sectionLimit(m.paper, 'kuulamine').inMinutes} min'
          ),
        MockPart.reading => (
            Icons.menu_book,
            l.t('Reading', 'Lugemine'),
            '${sectionLimit(m.paper, 'lugemine').inMinutes} min'
          ),
        MockPart.speaking => (
            Icons.record_voice_over,
            l.t('Speaking', 'Rääkimine'),
            '15 min'
          ),
      };

  String _outcome(L10n l, FullMock m, MockPart p) => m.skipped.contains(p)
      ? l.t('left out', 'välja jäetud')
      : switch (p) {
          MockPart.writing =>
            '${max(1, (m.writingSeconds! / 60).round())} min',
          MockPart.listening => '${shownPct(m.listening!)}%',
          MockPart.reading => '${shownPct(m.reading!)}%',
          MockPart.speaking => l.t('done', 'tehtud'),
        };

  List<Widget> _progress(L10n l, FullMock m) {
    final t = widget.tokens;
    final next = m.next;
    return [
      for (final p in MockPart.values)
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(m.done(p) ? Icons.check_circle : _about(l, m, p).$1,
                      color: m.done(p)
                          ? t.success
                          : p == next
                              ? t.accent
                              : t.textSecondary),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(_about(l, m, p).$2,
                          style: Theme.of(context).textTheme.titleMedium)),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: Text(
                        m.done(p) || m.skipped.contains(p)
                            ? _outcome(l, m, p)
                            : _about(l, m, p).$3,
                        style: TextStyle(color: t.textSecondary)),
                  ),
                  if (p == MockPart.speaking && m.speakingId != null)
                    IconButton(
                      tooltip: l.t('Report', 'Kokkuvõte'),
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => _openSpeaking(m.speakingId!),
                    ),
                ]),
                if (p == next)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 8, children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: Text(l.short('Start', 'Alusta')),
                        onPressed: _busy ? null : () => _start(p),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => _skip(p),
                        child: Text(l.short('Leave out', 'Jäta välja')),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
        ),
      if (m.finished) ..._results(l, m),
    ];
  }

  List<Widget> _results(L10n l, FullMock m) {
    final t = widget.tokens;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    return [
      const SizedBox(height: 8),
      Text(
          l.t('Listening and reading are half of the points. To pass you need 60% over all four parts, and none of them at zero. Nobody can score your writing and speaking here, so read the comments instead.',
              'Kuulamine ja lugemine on pool punktidest. Läbimiseks on vaja 60% kõigi osade peale kokku.'),
          style: small),
      for (final w in m.writing)
        if (w.text.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(w.task, style: small),
                  const SizedBox(height: 8),
                  SelectableText(w.text),
                  const SizedBox(height: 12),
                  LetterCheck(
                    repo: widget.repo,
                    tokens: t,
                    l: l,
                    config: _config!,
                    task: w.task,
                    text: w.text,
                  ),
                ],
              ),
            ),
          ),
      if (widget.show == null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              setState(() => _mock = null);
              _reload();
            },
            child: Text(l.short('Another mock', 'Uus proov')),
          ),
        ),
    ];
  }

  Future<void> _reload() async {
    final all = await widget.repo.fullMocks();
    if (mounted) setState(() => _all = all);
  }
}
