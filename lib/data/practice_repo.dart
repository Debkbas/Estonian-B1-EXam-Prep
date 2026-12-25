import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../domain/listening.dart';
import '../domain/missions.dart';
import '../domain/reading.dart';
import '../services/llm_service.dart';
import 'db.dart';
import 'repo.dart';

/// Listening and reading exercises and missions, as rows of practice_sessions.
class PracticeRepo {
  final Repo repo;
  final Future<String> Function(String asset) _load;
  PracticeRepo(this.repo, [Future<String> Function(String)? load])
      : _load = load ?? rootBundle.loadString;

  RadaDb get _db => repo.db;

  /// Also the start of each row's id.
  static String modeOf(Skill s) => switch (s) {
        Skill.listening => 'listen',
        Skill.reading => 'read',
      };
  static const missionMode = 'mission';

  Future<List<PracticeSession>> _rows(String mode) =>
      (_db.select(_db.practiceSessions)
            ..where((p) => p.mode.equals(mode) & p.deleted.equals(false))
            ..orderBy([(p) => OrderingTerm.desc(p.startedAt)]))
          .get();

  Future<void> _put(String id, String mode, Map<String, Object?> payload,
          {String? backend, int seconds = 0}) =>
      _db.into(_db.practiceSessions).insert(
            PracticeSessionsCompanion.insert(
              id: id,
              mode: mode,
              startedAt: DateTime.now(),
              durationS: Value(seconds),
              llmBackend: Value(backend),
              payloadJson: Value(jsonEncode(payload)),
              updatedAt: Value(DateTime.now()),
            ),
            mode: InsertMode.insertOrReplace,
          );

  // ---- listening and reading -----------------------------------------------------

  /// The learner's own exercises first, newest on top, then the built-in ones.
  Future<List<ListenEntry>> exercises(Skill skill) async {
    final mode = modeOf(skill);
    final own = <ListenEntry>[];
    final answered = <String, ListenEntry>{};
    final builtIn =
        parseListening(await _load('assets/seed/${skill.name}.json'));
    for (final p in await _rows(mode)) {
      final j = jsonDecode(p.payloadJson ?? '{}') as Map<String, dynamic>;
      final given = (j['given'] as List?)?.cast<int?>();
      if (j['task'] case final Map<String, dynamic> task) {
        own.add(ListenEntry(ListenTask.fromJson(task),
            backend: p.llmBackend,
            given: given,
            at: p.startedAt,
            skill: skill));
      } else {
        final task = builtIn.where((t) => '$mode-${t.id}' == p.id).firstOrNull;
        if (task != null) {
          answered[task.id] = ListenEntry(task,
              given: given, at: p.startedAt, skill: skill);
        }
      }
    }
    return [...own, for (final t in builtIn) answered[t.id] ?? ListenEntry(t, skill: skill)];
  }

  /// One row per exercise, which keeps the latest answers.
  Future<void> saveExercise(ListenEntry e, List<int?>? given,
      {int seconds = 0}) async {
    final mode = modeOf(e.skill);
    await _put(
        '$mode-${e.task.id}',
        mode,
        {
          if (e.backend != null) 'task': e.task.toJson(),
          if (given != null) ...{
            'given': given,
            'right': rightAnswers(e.task, given),
          },
        },
        backend: e.backend,
        seconds: seconds);
    if (given != null) {
      await repo.logActivity(max(1, (seconds / 60).round()), 'exam_prep',
          detail: {mode: e.task.id});
    }
  }

  Future<void> deleteExercise(ListenEntry e, {bool undo = false}) =>
      (_db.update(_db.practiceSessions)
            ..where((p) => p.id.equals('${modeOf(e.skill)}-${e.task.id}')))
          .write(PracticeSessionsCompanion(
              deleted: Value(!undo), updatedAt: Value(DateTime.now())));

  /// A new exercise from the learner's model. A second try when the first
  /// reply is unusable; a dead connection is reported at once.
  Future<ListenEntry> write(LlmService llm, Skill skill, String topic,
      {Random? random, void Function(bool checking)? onStep}) async {
    final r = random ?? Random();
    final (kinds, system, parse) = switch (skill) {
      Skill.listening => (listenKinds, listenSystem, parseWritten),
      Skill.reading => (readingKinds, readingSystem, parseWrittenReading),
    };
    final earlier = [
      for (final e in await exercises(skill))
        if (e.backend != null) e.task.title
    ].take(12).toList();
    for (var attempt = 0;; attempt++) {
      try {
        onStep?.call(false);
        final kind = kinds[r.nextInt(kinds.length)];
        final id = 'own-${DateTime.now().microsecondsSinceEpoch}';
        final task = parse(
            await llm.chat(system: system, messages: [
              ChatMsg('user', listenRequest(kind, topic, earlier))
            ]),
            id,
            kind,
            r);
        onStep?.call(true);
        final checked = keepAgreed(
            task,
            await llm.chat(system: listenCheckSystem, messages: [
              ChatMsg('user', listenCheckRequest(task))
            ]));
        final entry = ListenEntry(checked, backend: llm.backendLabel, skill: skill);
        await saveExercise(entry, null);
        return entry;
      } on FormatException {
        if (attempt == 1) rethrow;
      }
    }
  }

  // ---- missions ----------------------------------------------------------------

  Future<List<MissionState>> missions() async {
    final rehearsed = <String>{};
    final reports = <String, List<MissionReport>>{};
    final own = <String, Mission>{};
    for (final p in await _rows(missionMode)) {
      final j = jsonDecode(p.payloadJson ?? '{}') as Map<String, dynamic>;
      final id = j['mission'] as String;
      if (j['situation'] case final String s) own[id] = Mission.own(id, s);
      switch (j['step']) {
        case 'rehearsed':
          rehearsed.add(id);
        case 'done':
          (reports[id] ??= []).add(MissionReport(
              p.id,
              id,
              p.startedAt,
              Outcome.values.asNameMap()[j['outcome']] ?? Outcome.managed,
              j['note'] as String? ?? ''));
      }
    }
    MissionState state(Mission m) => MissionState(
        m, rehearsed.contains(m.id), reports[m.id] ?? const []);
    return [
      for (final m in own.values) state(m),
      for (final m in parseMissions(await _load('assets/seed/missions.json')))
        state(m),
    ];
  }

  Future<Mission> addOwnMission(String situation) async {
    final id = 'own-${DateTime.now().microsecondsSinceEpoch}';
    final m = Mission.own(id, situation.trim());
    await _put('mission-$id', missionMode, _mission(m, 'planned'));
    return m;
  }

  static Map<String, Object?> _mission(Mission m, String step) => {
        'mission': m.id,
        'step': step,
        if (m.isOwn) 'situation': m.title,
      };

  Future<void> setRehearsed(Mission m) =>
      _put('mission-${m.id}-rehearsed', missionMode, _mission(m, 'rehearsed'));

  Future<void> report(Mission m, Outcome outcome, String note) => _put(
      'mission-${m.id}-${DateTime.now().microsecondsSinceEpoch}',
      missionMode,
      {..._mission(m, 'done'), 'outcome': outcome.name, 'note': note.trim()});

  /// All rows of a mission of the learner's own.
  Future<void> deleteOwnMission(Mission m, {bool undo = false}) =>
      (_db.update(_db.practiceSessions)
            ..where((p) =>
                p.id.equals('mission-${m.id}') |
                p.id.like('mission-${m.id}-%')))
          .write(PracticeSessionsCompanion(
              deleted: Value(!undo), updatedAt: Value(DateTime.now())));
}
