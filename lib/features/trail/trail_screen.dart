import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/db.dart';
import '../../data/day_plan_repo.dart';
import '../../data/dictation_repo.dart';
import '../../data/forms_repo.dart';
import '../../data/mistake_repo.dart';
import '../../data/practice_repo.dart';
import '../../data/progress_repo.dart';
import '../../data/repo.dart';
import '../../data/verb_case_repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/dates.dart';
import '../../domain/day_plan.dart';
import '../../domain/exam_dates.dart';
import '../../domain/final_stretch.dart';
import '../../domain/full_mock.dart' show shownPct;
import '../../domain/l10n.dart';
import '../../domain/listening.dart';
import '../../domain/milestones.dart';
import '../../domain/missions.dart';
import '../../domain/mistakes.dart';
import '../../domain/official_words.dart';
import '../../domain/readiness.dart';
import '../../domain/reminder.dart';
import '../../domain/streak.dart';
import '../../domain/writing_tasks.dart';
import '../../services/day_status.dart';
import '../../services/export_service.dart';
import '../../services/import_service.dart';
import '../../services/sync_service.dart';
import '../../theme/themes.dart';
import '../../theme/tokens.dart';
import '../course/course_webview_screen.dart';
import '../practice/dictation_screen.dart';
import '../practice/exercises_screen.dart';
import '../practice/missions_screen.dart';
import '../practice/mistakes_screen.dart';
import '../practice/verb_cases_screen.dart';
import '../speech/hub_server.dart';
import '../speech/speech_home_screen.dart';
import '../vault/full_mock_screen.dart';
import '../vault/vault_screen.dart';
import '../vocab/forms_screen.dart';
import '../vocab/vocab_screen.dart';
import 'day_settings.dart';
import 'exam_card.dart';
import 'exam_sheet.dart';
import 'import_dialog.dart';
import 'milestones_card.dart';
import 'plan_card.dart';
import 'practice_card.dart';
import 'progress_screen.dart';

/// The Trail — signature home screen (spec §8.2).
class TrailScreen extends StatefulWidget {
  final RadaDb db;
  final RadaTokens tokens;
  final bool syncConfigured;
  final ValueChanged<RadaTokens> onThemeChanged;
  final ValueChanged<bool> onSyncConfigured;
  final StreakBar? menuBar;
  final Reminders? reminders;
  final DataFiles files;

  const TrailScreen({
    super.key,
    required this.db,
    required this.tokens,
    required this.syncConfigured,
    required this.onThemeChanged,
    required this.onSyncConfigured,
    this.menuBar,
    this.reminders,
    this.files = const DataFiles(),
  });

  @override
  State<TrailScreen> createState() => _TrailScreenState();
}

class _TrailScreenState extends State<TrailScreen>
    with WidgetsBindingObserver {
  late final Repo _repo = Repo(widget.db);
  late final VocabRepo _vocab = VocabRepo(_repo);
  late final MistakeRepo _mistakes = MistakeRepo(_repo);
  late final PracticeRepo _exercises = PracticeRepo(_repo);
  late final FormsRepo _forms = FormsRepo(_repo);
  late final VerbCaseRepo _verbs = VerbCaseRepo(_repo);
  late final DayPlanRepo _dayPlans =
      DayPlanRepo(_repo, practice: _exercises, forms: _forms, verbs: _verbs);
  late final DictationRepo _dictation = DictationRepo(_repo);
  List<PlanOption> _today = const [];
  PracticeSummary? _summary;

  TrailData? _trail;
  Map<DateTime, int> _minutes = {};
  int _goal = 25;
  int _streak = 0;
  ExamPlan? _plan;
  Map<PlanTask, int> _practice = const {};
  String _syncMsg = '';
  L10n _l = const L10n('both');
  DeckStats? _deck;
  Readiness? _ready;
  Map<Milestone, DateTime> _milestones = const {};
  Postcard? _postcard;
  bool _syncing = false;
  DateTime? _lastSync;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.menuBar?.onRefresh = _refresh;
    macHub?.addListener(_tellOutside);
    _refresh().then((_) {
      // B8: auto-sync on launch when configured (quiet; errors shown inline)
      if (widget.syncConfigured) _syncNow();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    macHub?.removeListener(_tellOutside);
    super.dispose();
  }

  /// Coming back to the app: the day may have changed, and the other device
  /// may have new work.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving from another screen: the reminder must know today's minutes.
    if (state == AppLifecycleState.hidden) _refresh();
    if (state != AppLifecycleState.resumed) return;
    _refresh();
    _autoSync();
  }

  void _autoSync() {
    final last = _lastSync;
    final recent = last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 1);
    if (widget.syncConfigured && !recent) _syncNow();
  }

  /// Opens a screen, then picks up whatever was done there.
  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    await _refresh();
    _autoSync();
  }

  Future<void> _openVault() => _open(VaultScreen(
      repo: _repo, tokens: widget.tokens, l: _l, files: widget.files));

  Future<void> _openFullMock() => _open(FullMockScreen(
      repo: _repo, tokens: widget.tokens, l: _l, files: widget.files));

  void _openTask(PlanTask task) => switch (task) {
        PlanTask.fullMock => _openFullMock(),
        PlanTask.listening || PlanTask.reading => _openVault(),
        PlanTask.writing => _openStudio(2),
        PlanTask.speaking => _openStudio(3),
      };

  void _openPlan(PlanKind kind) => switch (kind) {
        PlanKind.mistakes => _openMistakes(),
        PlanKind.sentences => _openStudio(0),
        PlanKind.listening => _openExercises(Skill.listening),
        PlanKind.reading => _openExercises(Skill.reading),
        PlanKind.forms => _openForms(),
        PlanKind.verbs => _openVerbs(),
        PlanKind.dictation => _openDictation(),
        PlanKind.message => _openStudio(2, writing: WritingKind.message),
        PlanKind.writing => _openStudio(2),
        PlanKind.speakingExam => _openStudio(3),
      };

  void _openStudio(int tab, {WritingKind? writing}) => _open(SpeechHomeScreen(
      repo: _repo, tokens: widget.tokens, l: _l, tab: tab, writing: writing));

  void _openMistakes() =>
      _open(MistakesScreen(repo: _mistakes, tokens: widget.tokens, l: _l));

  void _openExercises(Skill skill) => _open(ExercisesScreen(
      skill: skill, repo: _exercises, tokens: widget.tokens, l: _l));

  void _openForms() =>
      _open(FormsScreen(repo: _forms, tokens: widget.tokens, l: _l));

  void _openVerbs() =>
      _open(VerbCasesScreen(repo: _verbs, tokens: widget.tokens, l: _l));

  void _openDictation() =>
      _open(DictationScreen(repo: _dictation, tokens: widget.tokens, l: _l));

  void _openVocab() =>
      _open(VocabScreen(vocab: _vocab, tokens: widget.tokens, l: _l));

  Future<void> _refresh() async {
    final trail = await _repo.loadTrail();
    final minutes = await _repo.minutesByDay();
    final goal = await _repo.goalMinutes();
    final plan = await _repo.examPlan();
    final lang = await _repo.getSetting('ui_lang') ?? 'both';
    final deck = await _vocab.stats();
    final mocks = await _repo.mockHistory();
    final ready = readiness(
      chaptersDone: trail.doneCount,
      chaptersTotal: trail.totalChapters,
      wordsMastered: deck.official,
      wordsTotal: OfficialWords.list.upToB1,
      mocks: [
        for (final m in mocks)
          if (m.totalPct != null)
            (
              section: (jsonDecode(m.sectionsJson) as Map)['section'] as String,
              pct: m.totalPct!
            ),
      ],
    );
    final milestones = await _repo.milestones(goal);
    final postcard = await _repo.weekPostcard(goal);
    final practice = await _practiced(plan);
    final summary = await _summarize();
    final today = await _dayPlans.load(
        goal: goal, courseLeft: trail.currentChapter != null);
    if (!mounted) return;
    setState(() {
      _trail = trail;
      _minutes = minutes;
      _goal = goal;
      _streak = currentStreak(minutes, goal);
      _plan = plan;
      _l = L10n(lang);
      _deck = deck;
      _ready = ready;
      _milestones = milestones;
      _postcard = postcard;
      _practice = practice;
      _summary = summary;
      _today = today;
    });
    await _tellOutside();
  }

  Future<PracticeSummary> _summarize() async {
    final now = DateTime.now();
    final monday = mondayOf(now);
    final mistakes = await _mistakes.all();
    return (
      mistakes: mistakes.length,
      mistakesDue: todaysDrills(mistakes, now).length,
      listened: await _answeredSince(Skill.listening, monday),
      read: await _answeredSince(Skill.reading, monday),
      formsDue: (await _forms.today(now: now)).length,
      verbsDue: (await _verbs.today(now: now)).length,
      toHear: (await _dictation.today(now: now)).length,
      mission: nextMission(await _exercises.missions()),
    );
  }

  Future<int> _answeredSince(Skill skill, DateTime from) async =>
      (await _exercises.exercises(skill))
          .where((e) => e.given != null && !e.at!.isBefore(from))
          .length;

  Future<Map<PlanTask, int>> _practiced(ExamPlan? plan) async {
    final now = DateTime.now();
    final phase = plan == null
        ? null
        : stretchPhase(daysBetween(now, plan.examDate));
    if (phase == null) return const {};
    final week = await _repo.practiceSince(mondayOf(now));
    final since =
        await _repo.practiceSince(phaseStart(phase, plan!.examDate));
    return {...week, PlanTask.fullMock: since[PlanTask.fullMock]!};
  }

  Future<void> _outside = Future.value();

  /// Menu bar and reminders. One update at a time, so that two refreshes
  /// cannot mix their reminders.
  Future<void> _tellOutside() => _outside = _outside.then((_) async {
        if (!mounted || _deck == null) return;
        try {
          await _updateMenuBar();
          await _planReminders();
        } catch (e) {
          debugPrint('Menu bar or reminders: $e');
        }
      });

  Future<void> _updateMenuBar() async {
    final bar = widget.menuBar;
    if (bar == null) return;
    if (await _repo.getSetting('menu_bar') == '0') return bar.hide();
    final et = _l.mode == 'et';
    await bar.show(
      title: '$_streak',
      lines: [
        et
            ? 'Täna $_todayMinutes/$_goal minutit'
            : '$_todayMinutes of $_goal minutes today',
        _deck!.waiting == 0
            ? (et ? 'Tänased sõnad tehtud' : 'Words done for today')
            : wordsWaiting(_l, _deck!.waiting),
        if (_registerLine(et) case final line?) line,
      ],
      open: et ? 'Ava Rada' : 'Open Rada',
      quit: et ? 'Välju' : 'Quit Rada',
      keepAwake: macHub?.running ?? false,
    );
  }

  Future<void> _planReminders() async {
    final reminders = widget.reminders;
    if (reminders == null) return;
    final at = parseClock(await _repo.getSetting('reminder'));
    final now = DateTime.now();
    final plan = _plan;
    // Choosing an exam asked for permission; the daily reminder is separate.
    final exam = plan != null &&
            (at != null || await _repo.getSetting('exam_reminders') == '1')
        ? examReminders(_l,
            now: now,
            exam: plan.examDate,
            deadline: deadlineFor(plan.examDate),
            registered: plan.registered,
            consultation: plan.consultationDate)
        : const <Reminder>[];
    if (at == null) return reminders.plan(exam);
    await reminders.plan([
      ...exam,
      for (final time
          in reminderTimes(now, at, goalMet: _todayMinutes >= _goal))
        (
          at: time,
          text: dayLine(_l,
              minutes: daysBetween(now, time) == 0 ? _todayMinutes : 0,
              goal: _goal,
              words: (await _vocab.stats(now: time)).waiting),
        ),
    ]);
  }

  /// The Mac has no notifications here, so the deadline sits in its menu bar.
  String? _registerLine(bool et) {
    final plan = _plan;
    if (plan == null) return null;
    final deadline = deadlineFor(plan.examDate);
    if (deadline == null) return null;
    return switch (registrationStage(
        now: DateTime.now(),
        exam: plan.examDate,
        deadline: deadline,
        registered: plan.registered)) {
      RegistrationStage.open || RegistrationStage.lastDays => et
          ? 'Registreeru eksamile kuni ${shortDay(deadline)}'
          : 'Register for the exam until ${shortDay(deadline)}',
      _ => null,
    };
  }

  int get _todayMinutes {
    final now = DateTime.now();
    return _minutes[DateTime(now.year, now.month, now.day)] ?? 0;
  }

  Future<void> _openCourse(Course course, {String? fragment}) async {
    // B7: webview returns elapsed seconds; we log here *before* refreshing
    Future<void> log(int seconds) =>
        _repo.logActivity((seconds / 60).round().clamp(1, 600), 'course',
            detail: {'course': course.slug});
    final seconds = await Navigator.of(context).push<int>(MaterialPageRoute(
      builder: (_) => CourseWebviewScreen(
        title: course.title,
        l: _l,
        url: fragment == null ? course.baseUrl : '${course.baseUrl}$fragment',
        save: (seconds) async {
          await log(seconds);
          await _refresh();
        },
      ),
    ));
    if (seconds != null && seconds >= 45) await log(seconds);
    await _refresh();
  }

  Future<void> _syncNow() async {
    if (!widget.syncConfigured) {
      setState(() => _syncMsg = _l.t('Sync is not set up yet — see Settings',
          'Sünk pole seadistatud — vaata seadeid'));
      return;
    }
    if (_syncing) return;
    _syncing = true;
    _lastSync = DateTime.now();
    setState(() => _syncMsg = _l.t('syncing…', 'sünkimine…'));
    try {
      final sync = SyncService(SupabaseStore(Supabase.instance.client), widget.db,
          deviceId: Platform.operatingSystem);
      final result = await sync.syncNow();
      if (!mounted) return;
      setState(() => _syncMsg = result.failed.isEmpty
          ? '${_l.t('Synced', 'Sünkitud')} · ↑${result.pushed} ↓${result.pulled}'
          : _l.t(
              'Could not sync ${result.failed.keys.join(', ')}. Run the latest supabase/schema.sql in your project, then sync again.',
              'Sünkimata: ${result.failed.keys.join(', ')}. Käivita uus supabase/schema.sql ja proovi uuesti.'));
      await _refresh();
    } catch (e) {
      if (mounted) {
        setState(() => _syncMsg = '${_l.t('Sync failed', 'Sünk ebaõnnestus')}: $e');
      }
    } finally {
      _syncing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final trail = _trail;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rada'),
        actions: [
          IconButton(
            tooltip: _l.t('Words', 'Sõnad'),
            icon: const Icon(Icons.style_outlined),
            onPressed: _openVocab,
          ),
          IconButton(
            tooltip: _l.t('Speech studio', 'Kõnestuudio'),
            icon: const Icon(Icons.mic_none),
            onPressed: () => _open(
                SpeechHomeScreen(repo: _repo, tokens: widget.tokens, l: _l)),
          ),
          IconButton(
            tooltip: _l.t('Exam vault', 'Eksami varamu'),
            icon: const Icon(Icons.library_books_outlined),
            onPressed: () =>
                _openVault(),
          ),
          IconButton(
            tooltip: _l.t('Sync', 'Sünki'),
            icon: const Icon(Icons.sync),
            onPressed: _syncNow,
          ),
          IconButton(
            tooltip: _l.t('Settings', 'Seaded'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: trail == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _statusRow(t, trail),
                  const SizedBox(height: 12),
                  if (_plan case final plan?
                      when ExamCard.needed(plan, DateTime.now())) ...[
                    ExamCard(
                      plan: plan,
                      now: DateTime.now(),
                      done: _practice,
                      readiness: _ready,
                      tokens: t,
                      l: _l,
                      onRegistered: () => _saveExam((
                        date: plan.examDate,
                        city: plan.location,
                        registered: true
                      )),
                      onChange: _pickExamDate,
                      onFullMock: _openFullMock,
                      onTask: _openTask,
                    ),
                    const SizedBox(height: 12),
                  ],
                  _planCard(t, trail),
                  const SizedBox(height: 12),
                  if (_summary case final summary?) ...[
                    PracticeCard(
                      data: summary,
                      tokens: t,
                      l: _l,
                      onMistakes: _openMistakes,
                      onListening: () => _openExercises(Skill.listening),
                      onReading: () => _openExercises(Skill.reading),
                      onForms: _openForms,
                      onVerbs: _openVerbs,
                      onDictation: _openDictation,
                      onMissions: () => _open(MissionsScreen(
                          repo: _exercises, tokens: widget.tokens, l: _l)),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _readinessCard(t),
                  const SizedBox(height: 12),
                  MilestonesCard(
                      earned: _milestones,
                      postcard: _postcard,
                      tokens: t,
                      l: _l),
                  const SizedBox(height: 12),
                  _heatmapCard(t),
                  if (_syncMsg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_syncMsg,
                          style: TextStyle(color: t.textSecondary)),
                    ),
                  const SizedBox(height: 16),
                  for (final course in trail.courses) ...[
                    _courseHeader(t, course, trail),
                    for (final ch in trail.chaptersByCourse[course.id] ??
                        const <Chapter>[])
                      _waypoint(t, trail, course, ch),
                  ],
                  _examFlag(t, trail),
                  const SizedBox(height: 32),
                ],
              ),
            ),
    );
  }

  // ---- header row: streak · progress · exam countdown -----------------------

  Widget _statusRow(RadaTokens t, TrailData trail) {
    final exam = _plan?.examDate;
    final daysLeft = exam == null ? null : daysBetween(DateTime.now(), exam);
    // Wraps on a phone: a cut-off countdown would hide its number.
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _chip(t, Icons.local_fire_department,
            _l.short(_streak == 1 ? '1 day' : '$_streak days',
                _streak == 1 ? '1 päev' : '$_streak päeva'),
            _streak > 0 ? t.warning : t.textSecondary),
        _chip(t, Icons.flag_outlined,
            '${trail.doneCount}/${trail.totalChapters}', t.accent),
        InkWell(
            onTap: _pickExamDate,
            borderRadius: BorderRadius.circular(t.radius),
            // The chip is lower than a finger needs.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(widthFactor: 1, heightFactor: 1, child: _chip(
                t,
                Icons.event,
                daysLeft == null
                    ? _l.t('set exam date', 'vali eksami kuupäev')
                    : daysLeft < 0
                        ? _l.t('exam was ${shortDay(exam!)}',
                            'eksam oli ${shortDay(exam)}')
                        : daysLeft == 0
                            ? _l.t('exam today', 'eksam täna')
                            : _l.t(
                                'exam in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}',
                                'eksamini $daysLeft ${daysLeft == 1 ? 'päev' : 'päeva'}'),
                daysLeft != null && daysLeft >= 0 && daysLeft < 60
                    ? t.warning
                    : t.textSecondary)),
            ),
        ),
      ],
    );
  }

  Widget _chip(RadaTokens t, IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(t.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _planCard(RadaTokens t, TrailData trail) {
    final next = trail.currentChapter;
    final course = next == null ? null : trail.courseOf(next);
    return PlanCard(
      minutes: _todayMinutes,
      goal: _goal,
      deck: _deck,
      plan: _today,
      next: next == null || course == null
          ? null
          : '${course.title} ${next.index} — ${_chapterTitle(next)}',
      tokens: t,
      l: _l,
      onAddMinutes: () async {
        await _repo.logActivity(15, 'course', detail: {'manual': true});
        _refresh();
      },
      onWords: _openVocab,
      onCourse: () => _openCourse(course!, fragment: next!.urlFragment),
      onPlan: _openPlan,
    );
  }

  // ---- readiness (spec §8.3) -------------------------------------------------

  Widget _readinessCard(RadaTokens t) {
    final r = _ready;
    if (r == null) return const SizedBox();
    final mock = r.mockPct;

    final (String verdict, Color color) = mock == null
        ? (
            _l.t('No mock exam yet — take one to see where you stand',
                'Proovieksamit pole veel — tee üks, et näha oma taset'),
            t.textSecondary
          )
        : r.weakestPct! < lockoutPct
            ? (
                _l.t('One section is below 45%', 'Üks osa on alla 45%'),
                t.warning
              )
            : mock < passPct
                ? (_l.t('Below the 60% pass line', 'Alla 60% lävendi'), t.warning)
                : (_l.t('Above the 60% pass line', 'Üle 60% lävendi'), t.success);

    Widget bar(String label, String value, double fraction, Color color,
            {List<double> marks = const []}) =>
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            SizedBox(
                width: 84,
                child: Text(label,
                    style: TextStyle(fontSize: 13, color: t.textSecondary))),
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) => SizedBox(
                  height: 14,
                  child: Stack(children: [
                    Positioned.fill(
                      top: 3,
                      bottom: 3,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                            value: fraction.clamp(0.0, 1.0),
                            color: color,
                            backgroundColor: t.surface),
                      ),
                    ),
                      for (final p in marks)
                        Positioned(
                          left: box.maxWidth * p / 100 - 1,
                          top: 0,
                          bottom: 0,
                          child: Container(
                              width: 2,
                              color: p == marks.last
                                  ? t.textPrimary
                                  : t.textSecondary),
                        ),
                  ]),
                ),
              ),
            ),
            SizedBox(
                width: 64,
                child: Text(value,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 13, color: t.textPrimary))),
          ]),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(_l.t('Exam readiness', 'Eksamivalmidus'),
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              TextButton.icon(
                icon: const Icon(Icons.show_chart, size: 18),
                label: Text(_l.short('Progress', 'Areng')),
                onPressed: () => _open(ProgressScreen(
                    repo: ProgressRepo(_repo), tokens: widget.tokens, l: _l)),
              ),
            ]),
            const SizedBox(height: 4),
            Text(verdict, style: TextStyle(color: color)),
            bar(
                _l.mode == 'et' ? 'Proovid' : 'Mocks',
                mock == null ? '—' : '${shownPct(mock)}%',
                (mock ?? 0) / 100,
                color,
                marks: const [lockoutPct, passPct]),
            bar(
                _l.mode == 'et' ? 'Peatükid' : 'Chapters',
                '${_trail!.doneCount}/${_trail!.totalChapters}',
                r.chapters,
                t.accent),
            bar(_l.mode == 'et' ? 'Sõnad' : 'Words',
                '${r.wordsMastered}/${r.wordsTotal}', r.words, t.accent,
                marks: [
                  if (r.wordsTotal > 0)
                    OfficialWords.list.upToA2 / r.wordsTotal * 100
                ]),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  _l.t('Words: mastered ones out of the official B1 list. The line marks A2.',
                      'Sõnad: selged sõnad B1-taseme ametlikust loendist. Joon näitab A2-taset.'),
                  style: TextStyle(fontSize: 12, color: t.textSecondary)),
            ),
            if (mock != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    r.bothSectionsTested
                        ? _l.t(
                            'Listening and reading only; writing and speaking are not scored here.',
                            'Ainult kuulamine ja lugemine; kirjutamist ja rääkimist siin ei hinnata.')
                        : _l.t(
                            'Based on one section only (${r.sectionsTested.first == 'kuulamine' ? 'listening' : 'reading'}).',
                            'Põhineb ainult ühel osal (${r.sectionsTested.first}).'),
                    style: TextStyle(fontSize: 12, color: t.textSecondary)),
              ),
          ],
        ),
      ),
    );
  }

  // ---- heat-map (last 15 weeks) ----------------------------------------------

  Widget _heatmapCard(RadaTokens t) {
    const weeks = 15;
    final today = dayOf(DateTime.now());
    // grid: columns = weeks, rows = mon..sun
    final firstMonday =
        addDays(today, -((weeks - 1) * 7 + (today.weekday - 1)));

    Color cell(int m) {
      if (m <= 0) return t.surface;
      if (m < _goal ~/ 2) return t.accent.withValues(alpha: 0.25);
      if (m < _goal) return t.accent.withValues(alpha: 0.55);
      return t.accent;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_l.t('Last $weeks weeks', 'Viimased $weeks nädalat'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var w = 0; w < weeks; w++)
                  Column(
                    children: [
                      for (var d = 0; d < 7; d++)
                        Builder(builder: (_) {
                          final day = addDays(firstMonday, w * 7 + d);
                          final m = day.isAfter(today)
                              ? -1
                              : (_minutes[day] ?? 0);
                          return Container(
                            width: 14,
                            height: 14,
                            margin: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: m < 0 ? Colors.transparent : cell(m),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          );
                        }),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---- trail waypoints ---------------------------------------------------------

  Widget _courseHeader(RadaTokens t, Course course, TrailData trail) {
    final chapters = trail.chaptersByCourse[course.id] ?? const <Chapter>[];
    final done =
        chapters.where((c) => trail.doneChapterIds.contains(c.id)).length;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text('${course.title}  ·  ${course.levelRange}',
                style: Theme.of(context).textTheme.titleMedium),
          ),
          Text('$done/${chapters.length}',
              style: TextStyle(color: t.textSecondary)),
          IconButton(
            tooltip: _l.t('Open course', 'Ava kursus'),
            icon: Icon(Icons.open_in_new, size: 18, color: t.accent),
            onPressed: () => _openCourse(course),
          ),
        ],
      ),
    );
  }

  /// Keeleklikk only publishes English titles ("Peatükk 4" is just a number),
  /// so those show English in every language mode.
  String _chapterTitle(Chapter ch) {
    final en = ch.titleEn;
    if (en == null) return ch.titleEt;
    if (ch.titleEt.startsWith('Peatükk ')) return en;
    return _l.t(en, ch.titleEt);
  }

  Widget _waypoint(RadaTokens t, TrailData trail, Course course, Chapter ch) {
    final done = trail.doneChapterIds.contains(ch.id);
    final isCurrent = trail.currentChapter?.id == ch.id;
    // A finger needs rows of 48, a mouse does not.
    final line =
        Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded
            ? 14.0
            : 8.0;

    return InkWell(
      onTap: () => _chapterSheet(course, ch, done),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: Column(
                children: [
                  Container(width: 2, height: line, color: t.surfaceAlt),
                  Container(
                    width: isCurrent ? 22 : 16,
                    height: isCurrent ? 22 : 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done ? t.accent : t.surfaceAlt,
                      border: isCurrent
                          ? Border.all(color: t.accentAlt, width: 3)
                          : null,
                    ),
                    child: done
                        ? const Icon(Icons.check, size: 12, color: Colors.white)
                        : null,
                  ),
                  Container(width: 2, height: line, color: t.surfaceAlt),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${ch.index} · ${_chapterTitle(ch)}',
                style: TextStyle(
                  color: done
                      ? t.textSecondary
                      : (isCurrent ? t.textPrimary : t.textSecondary),
                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            if (isCurrent)
              Icon(Icons.person_pin_circle, color: t.accentAlt, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _examFlag(RadaTokens t, TrailData trail) {
    final allDone = trail.doneCount >= trail.totalChapters;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Icon(Icons.flag,
                color: allDone ? t.success : t.textSecondary, size: 28),
          ),
          const SizedBox(width: 8),
          Text('B1 eksam',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: allDone ? t.success : t.textSecondary)),
        ],
      ),
    );
  }

  // ---- sheets & dialogs ------------------------------------------------------

  Future<void> _chapterSheet(Course course, Chapter ch, bool done) async {
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                  '${course.title} ${ch.index} — ${_chapterTitle(ch)}'),
              subtitle: Text(done
                  ? _l.t('Done', 'Tehtud')
                  : _l.t('Not done', 'Tegemata')),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text(_l.t('Open course', 'Ava kursus')),
              onTap: () {
                Navigator.pop(ctx);
                _openCourse(course, fragment: ch.urlFragment);
              },
            ),
            ListTile(
              leading: Icon(done ? Icons.undo : Icons.check_circle_outline),
              title: Text(done
                  ? _l.t('Mark not done', 'Märgi tegemata')
                  : _l.t('Mark done', 'Märgi tehtuks')),
              onTap: () async {
                Navigator.pop(ctx);
                await _repo.setChapterDone(ch.id, !done);
                _refresh();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickExamDate() async {
    final choice = await showModalBottomSheet<ExamChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ExamSheet(plan: _plan, tokens: widget.tokens, l: _l),
    );
    if (choice != null) await _saveExam(choice);
  }

  Future<void> _saveExam(ExamChoice c) async {
    final messenger = ScaffoldMessenger.of(context);
    final before = _plan;
    if (before != null &&
        before.registered &&
        !c.registered &&
        dayOf(before.examDate) == dayOf(c.date)) {
      await _repo.undoRegistered(before);
    }
    await _repo.setExamDate(c.date,
        registered: c.registered, location: c.city);
    final reminders = widget.reminders;
    if (reminders != null) {
      final ok = await reminders.allowed();
      await _repo.setSetting('exam_reminders', ok ? '1' : '0');
      if (!ok) {
        messenger.showSnackBar(SnackBar(
            content: Text(_l.t(
                'Notifications are blocked, so Rada can only remind you here',
                'Teavitused on keelatud: meeldetuletus on ainult siin'))));
      }
    }
    await _refresh();
  }

  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final json = await exportJson(widget.db);
      final path = await widget.files.save(json);
      messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 12),
        content: Text('${_l.t('Saved', 'Salvestatud')}: $path'),
        action: SnackBarAction(
          label: _l.short('Copy data', 'Kopeeri'),
          onPressed: () => Clipboard.setData(ClipboardData(text: json)),
        ),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text(
              '${_l.t('Export failed', 'Eksport ebaõnnestus')}: $e')));
    }
  }

  Future<void> _import() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final text = await widget.files.pick();
      if (text == null || !mounted) return;
      final done = await showDialog<ImportPlan>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ImportDialog(
            db: widget.db, l: _l, text: text, files: widget.files),
      );
      if (done == null || !mounted) return;
      final theme =
          allThemes.where((t) => t.name == done.settings['theme']).firstOrNull;
      if (theme != null) widget.onThemeChanged(theme);
      await _refresh();
      messenger.showSnackBar(SnackBar(
          content: Text(_l.t('Your data is here', 'Andmed on imporditud'))));
      _autoSync();
    } catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text(
              '${_l.t('Import failed', 'Import ebaõnnestus')}: $e')));
    }
  }

  Future<void> _openSettings() async {
    final goalCtl = TextEditingController(text: '$_goal');
    final sbUrlCtl = TextEditingController(
        text: await _repo.getSetting('supabase_url') ?? '');
    final sbKeyCtl = TextEditingController(
        text: await _repo.getSetting('supabase_key') ?? '');
    if (!mounted) return;
    var saving = false;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_l.t('Settings', 'Seaded'),
                style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(_l.t('App language', 'Rakenduse keel'),
                style: Theme.of(ctx).textTheme.titleSmall),
            Wrap(
              spacing: 8,
              children: [
                for (final m in L10n.modes)
                  ChoiceChip(
                    label: Text(L10n.modeLabel(m)),
                    selected: _l.mode == m,
                    onSelected: (_) async {
                      if (saving) return;
                      saving = true;
                      await _repo.setSetting('ui_lang', m);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _refresh();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(_l.t('Theme', 'Teema'),
                style: Theme.of(ctx).textTheme.titleSmall),
            Wrap(
              spacing: 8,
              children: [
                for (final theme in allThemes)
                  ChoiceChip(
                    label: Text(theme.name),
                    selected: widget.tokens.name == theme.name,
                    onSelected: (_) {
                      widget.onThemeChanged(theme);
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: goalCtl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText:
                    _l.t('Daily goal (minutes)', 'Päevane siht (minutit)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            DaySettings(
              repo: _repo,
              l: _l,
              reminders: widget.reminders,
              menuBar: widget.menuBar,
              onChanged: _refresh,
            ),
            const SizedBox(height: 8),
            Text(_l.t('Sync (Supabase)', 'Sünk (Supabase)'),
                style: Theme.of(ctx).textTheme.titleSmall),
            const SizedBox(height: 6),
            TextField(
              controller: sbUrlCtl,
              decoration: const InputDecoration(
                labelText: 'Supabase URL',
                hintText: 'https://xxxx.supabase.co',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: sbKeyCtl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: _l.t('Publishable / anon key', 'Avalik võti'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.syncConfigured
                  ? _l.t('Sync active', 'Sünk töötab')
                  : _l.t(
                      'Run supabase/schema.sql in your project, paste URL + key, save. Restart if changing existing values.',
                      'Käivita supabase/schema.sql, kleebi URL ja võti, salvesta.'),
              style: TextStyle(
                  color: widget.syncConfigured
                      ? widget.tokens.success
                      : widget.tokens.textSecondary,
                  fontSize: 12),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () async {
                    if (saving) return;
                    saving = true;
                    final v = int.tryParse(goalCtl.text);
                    if (v != null && v > 0) {
                      await _repo.setSetting('goal_minutes', '$v');
                    }
                    await _repo.setSetting(
                        'supabase_url', sbUrlCtl.text.trim());
                    await _repo.setSetting(
                        'supabase_key', sbKeyCtl.text.trim());
                    final ok = await initSupabaseFromSettings(_repo);
                    widget.onSyncConfigured(ok);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _refresh();
                    if (ok) _syncNow();
                  },
                  child: Text(_l.short('Save', 'Salvesta')),
                ),
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _pickExamDate();
                  },
                  child: Text(_l.t('Exam date', 'Eksami kuupäev')),
                ),
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _export();
                  },
                  child: Text(_l.t('Export my data', 'Ekspordi andmed')),
                ),
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _import();
                  },
                  child: Text(_l.t('Import my data', 'Impordi andmed')),
                ),
              ],
            ),
          ],
          ),
        ),
      ),
    );
  }
}
