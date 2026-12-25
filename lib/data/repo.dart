import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/answer_keys.dart';
import '../domain/dates.dart';
import '../domain/exam_dates.dart';
import '../domain/final_stretch.dart';
import '../domain/full_mock.dart';
import '../domain/milestones.dart';
import '../domain/readiness.dart';
import '../domain/speaking_exam.dart';
import '../domain/srs.dart' show claimRating;
import '../services/secret_store.dart';
import 'db.dart';

/// Trail view model: courses in order, chapters in order, done-status map.
class TrailData {
  final List<Course> courses;
  final Map<String, List<Chapter>> chaptersByCourse;
  final Set<String> doneChapterIds;

  TrailData(this.courses, this.chaptersByCourse, this.doneChapterIds);

  int get totalChapters =>
      chaptersByCourse.values.fold(0, (a, l) => a + l.length);
  int get doneCount => doneChapterIds.length;

  /// First not-done chapter across the whole path, or null when finished.
  Chapter? get currentChapter {
    for (final c in courses) {
      for (final ch in chaptersByCourse[c.id] ?? const <Chapter>[]) {
        if (!doneChapterIds.contains(ch.id)) return ch;
      }
    }
    return null;
  }

  Course? courseOf(Chapter ch) {
    final matches = courses.where((c) => c.id == ch.courseId).toList();
    return matches.isEmpty ? null : matches.first;
  }
}

class Repo {
  final RadaDb db;
  Repo(this.db);

  // ---- trail -------------------------------------------------------------

  Future<TrailData> loadTrail() async {
    final courses = await (db.select(db.courses)
          ..orderBy([(c) => OrderingTerm.asc(c.levelRange)]))
        .get();
    final chapters = await (db.select(db.chapters)
          ..orderBy([(c) => OrderingTerm.asc(c.index)]))
        .get();
    final progress = await (db.select(db.progressEntries)
          ..where((p) => p.status.equals('done') & p.deleted.equals(false)))
        .get();

    final byCourse = <String, List<Chapter>>{};
    for (final ch in chapters) {
      byCourse.putIfAbsent(ch.courseId, () => []).add(ch);
    }
    final done = progress
        .where((p) => p.targetType == 'chapter')
        .map((p) => p.targetId)
        .toSet();
    return TrailData(courses, byCourse, done);
  }

  Future<void> setChapterDone(String chapterId, bool done) async {
    await db.into(db.progressEntries).insert(
          ProgressEntriesCompanion.insert(
            id: 'prog-$chapterId',
            targetType: 'chapter',
            targetId: chapterId,
            status: Value(done ? 'done' : 'todo'),
            completedAt: Value(done ? DateTime.now() : null),
            updatedAt: Value(DateTime.now()),
          ),
          mode: InsertMode.insertOrReplace,
        );
  }

  // ---- activity / streak ---------------------------------------------------

  /// [always]: also under a minute, for entries that count as something done.
  Future<void> logActivity(int minutes, String kind,
      {Map<String, Object?>? detail, bool always = false}) async {
    if (minutes <= 0 && !always) return;
    final now = DateTime.now();
    await db.into(db.activityLog).insert(ActivityLogCompanion.insert(
          id: 'act-${now.microsecondsSinceEpoch}',
          date: DateTime(now.year, now.month, now.day),
          minutes: minutes,
          kind: kind,
          detailJson: Value(detail == null ? null : jsonEncode(detail)),
          updatedAt: Value(now),
        ));
  }

  /// Ten years, as far as a streak is followed.
  Future<Map<DateTime, int>> minutesByDay({int days = 3650}) async {
    final since = DateTime.now().subtract(Duration(days: days));
    final rows = await (db.select(db.activityLog)
          ..where((a) => a.date.isBiggerThanValue(since) &
              a.deleted.equals(false)))
        .get();
    final map = <DateTime, int>{};
    for (final r in rows) {
      final d = storedDay(r.date);
      map[d] = (map[d] ?? 0) + r.minutes;
    }
    return map;
  }

  // ---- settings -----------------------------------------------------------

  Future<String?> getSetting(String key) async {
    final row = await (db.select(db.settingsKv)
          ..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    final secrets = db.secrets;
    if (row != null || secrets == null || !secretKeys.contains(key)) {
      return row?.value;
    }
    try {
      return await secrets.read(key);
    } catch (_) {
      return null; // unreadable, e.g. after a restore: has to be entered again
    }
  }

  Future<void> setSetting(String key, String value) async {
    final secrets = db.secrets;
    if (secrets != null &&
        secretKeys.contains(key) &&
        await putSecret(secrets, key, value)) {
      await (db.delete(db.settingsKv)..where((s) => s.key.equals(key))).go();
      return;
    }
    // Also for a secret that secure storage refused: better than losing it.
    await db.into(db.settingsKv).insert(
          SettingsKvCompanion.insert(key: key, value: value),
          mode: InsertMode.insertOrReplace,
        );
  }

  Future<int> goalMinutes() async =>
      int.tryParse(await getSetting('goal_minutes') ?? '') ?? 25;

  // ---- exam plan ------------------------------------------------------------

  Future<ExamPlan?> examPlan() async {
    final rows = await (db.select(db.examPlans)
          ..where((e) => e.deleted.equals(false))
          ..orderBy([(e) => OrderingTerm.asc(e.examDate)]))
        .get();
    final plan = rows.firstOrNull;
    final consultation = plan?.consultationDate;
    return plan?.copyWith(
      examDate: storedDay(plan.examDate),
      registrationDeadline: storedDay(plan.registrationDeadline),
      consultationDate:
          Value(consultation == null ? null : storedDay(consultation)),
    );
  }

  // ---- exam vault (M2) --------------------------------------------------------

  Future<List<ExamAsset>> examAssets() async =>
      (db.select(db.examAssets)
            ..where((a) => a.deleted.equals(false))
            ..orderBy([(a) => OrderingTerm.asc(a.id)]))
          .get();

  Future<List<String>?> answerKeyFor(String assetId) async {
    final row = await (db.select(db.answerKeys)
          ..where((k) =>
              k.examAssetId.equals(assetId) & k.deleted.equals(false)))
        .getSingleOrNull();
    if (row == null) return sampleKeys[assetId]?.answers;
    return (jsonDecode(row.answersJson) as List).cast<String>();
  }

  Future<void> saveAnswerKey(String assetId, List<String> answers) async {
    await db.into(db.answerKeys).insert(
          AnswerKeysCompanion.insert(
            id: 'key-$assetId',
            examAssetId: assetId,
            answersJson: jsonEncode(answers),
            updatedAt: Value(DateTime.now()),
          ),
          mode: InsertMode.insertOrReplace,
        );
  }

  Future<void> saveMockResult({
    required String section,
    required String assetId,
    required List<String> given,
    required List<String> correct,
    required double pct,
    required int durationS,
  }) async {
    final now = DateTime.now();
    await db.into(db.mockExams).insert(MockExamsCompanion.insert(
          id: 'mock-${now.microsecondsSinceEpoch}',
          startedAt: now,
          sectionsJson: jsonEncode({
            'section': section,
            'asset_id': assetId,
            'given': given,
            'correct': correct,
            'duration_s': durationS,
          }),
          totalPct: Value(pct),
          updatedAt: Value(now),
        ));
    await logActivity((durationS / 60).round(), 'exam_prep',
        detail: {'mock': assetId, 'pct': pct});
  }

  // ---- speaking exam (spec §6.4) ---------------------------------------------

  static const speakingMode = 'speaking_exam';

  /// Saving again replaces the attempt, e.g. once feedback has arrived.
  Future<void> saveSpeakingExam(ExamRecord r) =>
      db.into(db.practiceSessions).insert(
            PracticeSessionsCompanion.insert(
              id: r.id,
              mode: speakingMode,
              startedAt: r.startedAt,
              durationS: Value(r.task1Seconds + r.task2Seconds),
              llmBackend: Value(r.backend),
              payloadJson: Value(r.toPayload()),
              updatedAt: Value(DateTime.now()),
            ),
            mode: InsertMode.insertOrReplace,
          );

  /// Newest first.
  Future<List<ExamRecord>> speakingExams() async {
    final rows = await (db.select(db.practiceSessions)
          ..where((p) => p.mode.equals(speakingMode) & p.deleted.equals(false))
          ..orderBy([(p) => OrderingTerm.desc(p.startedAt)]))
        .get();
    return [
      for (final p in rows)
        ExamRecord.fromPayload(
            p.id, p.startedAt, p.llmBackend, p.payloadJson ?? '{}'),
    ];
  }

  /// Exams that were cut off on this device. A synced one may still be going
  /// on elsewhere, so only the device it was taken on can go on with it.
  Future<List<ExamRecord>> cutExams() async {
    final here = await _openExams();
    return [
      for (final r in await speakingExams())
        if (r.rest != null && here.contains(r.id)) r
    ];
  }

  Future<void> setExamOpen(String id, bool open) async {
    final ids = await _openExams();
    if (open ? ids.add(id) : ids.remove(id)) {
      await setSetting('exams_open', ids.join(','));
    }
  }

  Future<Set<String>> _openExams() async => {
        for (final id in (await getSetting('exams_open') ?? '').split(','))
          if (id.isNotEmpty) id
      };

  // ---- milestones and postcard (spec §8.3) -------------------------------------

  /// Worked out from the synced logs, so every device shows the same.
  Future<Map<Milestone, DateTime>> milestones(int goal) async {
    final spoken = await (db.select(db.activityLog)
          ..where((a) => a.kind.equals('speech') & a.deleted.equals(false))
          ..orderBy([(a) => OrderingTerm.asc(a.date)]))
        .get();
    final replies = <DateTime, int>{};
    for (final a in spoken) {
      if (a.detailJson == null) continue;
      if ((jsonDecode(a.detailJson!) as Map)['mode'] != 'converse') continue;
      final day = storedDay(a.date);
      replies[day] = (replies[day] ?? 0) + 1;
    }
    final conversation = replies.entries
        .where((e) => e.value >= conversationReplies)
        .firstOrNull
        ?.key;

    final exam = (await speakingExams())
        .where((r) => r.mine.any((t) => t.part == ExamPart.answer))
        .lastOrNull
        ?.startedAt;
    final mock = (await mockHistory())
        .where((m) => (m.totalPct ?? 0) >= passPct)
        .lastOrNull
        ?.startedAt;

    // Kept once earned: raising the daily goal must not take it away.
    var missed = DateTime.tryParse(await getSetting('milestone_missed') ?? '');
    if (missed == null) {
      missed = firstSurvivedMiss(await minutesByDay(), goal);
      if (missed != null) {
        await setSetting('milestone_missed', missed.toIso8601String());
      }
    }
    final a2 = await _a2Done();
    final real = (await _sessions('mission').get())
        .where((p) =>
            (jsonDecode(p.payloadJson ?? '{}') as Map)['step'] == 'done')
        .firstOrNull
        ?.startedAt;
    // From the plan as well, since settings stay on the device they were made.
    final plan = await examPlan();
    final registered =
        DateTime.tryParse(await getSetting('milestone_registered') ?? '') ??
            (plan != null && plan.registered ? plan.updatedAt : null);
    return {
      if (conversation != null) Milestone.conversation: conversation,
      if (exam != null) Milestone.speakingExam: exam,
      if (mock != null) Milestone.mockPassed: mock,
      if (a2 != null) Milestone.a2: a2,
      if (missed != null) Milestone.missedDay: missed,
      if (real != null) Milestone.realLife: real,
      if (registered != null) Milestone.registered: registered,
    };
  }

  /// Oldest first.
  SimpleSelectStatement<$PracticeSessionsTable, PracticeSession> _sessions(
          String mode) =>
      db.select(db.practiceSessions)
        ..where((p) => p.mode.equals(mode) & p.deleted.equals(false))
        ..orderBy([(p) => OrderingTerm.asc(p.startedAt)]);

  Future<DateTime?> _a2Done() async {
    final chapters = await (db.select(db.chapters).join([
      innerJoin(db.courses, db.courses.id.equalsExp(db.chapters.courseId)),
    ])
          ..where(db.courses.levelRange.equals('0-A2')))
        .map((r) => r.readTable(db.chapters).id)
        .get();
    final done = await (db.select(db.progressEntries)
          ..where((p) =>
              p.status.equals('done') &
              p.deleted.equals(false) &
              p.targetId.isIn(chapters)))
        .get();
    if (chapters.isEmpty || done.length < chapters.length) return null;
    return done
        .map((p) => p.completedAt ?? p.updatedAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
  }

  Future<Postcard?> weekPostcard(int goal, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final monday = postcardMonday(at);
    final end = addDays(monday, 7);
    final first = <String, DateTime>{};
    final claimed = <String>{}; // not new to the learner
    for (final r in await (db.select(db.reviewLog)
          ..where((r) => r.deleted.equals(false))
          ..orderBy([(r) => OrderingTerm.asc(r.reviewedAt)]))
        .get()) {
      first.putIfAbsent(r.vocabItemId, () => r.reviewedAt);
      if (r.rating == claimRating) claimed.add(r.vocabItemId);
    }
    final ids = [
      for (final e in first.entries)
        if (!e.value.isBefore(monday) &&
            e.value.isBefore(end) &&
            !claimed.contains(e.key))
          e.key
    ];
    final words = await (db.select(db.vocabItems)
          ..where((v) =>
              v.id.isIn(ids) & v.deleted.equals(false) & v.prompt.isNull())
          ..orderBy([(v) => OrderingTerm.asc(v.id)]))
        .get();
    return postcard(
      now: at,
      minutesByDay: await minutesByDay(),
      goal: goal,
      newWords: [for (final w in words) (et: w.exampleEt, en: w.exampleEn)],
    );
  }

  Future<List<MockExam>> mockHistory() async =>
      (db.select(db.mockExams)
            ..where((m) => m.deleted.equals(false))
            ..orderBy([(m) => OrderingTerm.desc(m.startedAt)]))
          .get();

  Future<void> setExamDate(DateTime examDate,
      {bool registered = false, String? location}) async {
    final day = dayOf(examDate);
    final session = sessionOn(day);
    await db.into(db.examPlans).insert(
          ExamPlansCompanion.insert(
            id: 'exam-plan-1',
            examDate: day,
            // Every official B1 deadline is about five weeks before the exam.
            registrationDeadline: session?.deadline ?? addDays(day, -36),
            consultationDate: Value(session?.consultationIn(location)),
            registered: Value(registered),
            location: Value(location),
            updatedAt: Value(DateTime.now()),
          ),
          mode: InsertMode.insertOrReplace,
        );
    if (registered) {
      if (await getSetting('milestone_registered') case null || '') {
        await setSetting(
            'milestone_registered', DateTime.now().toIso8601String());
      }
    }
  }

  /// Takes back "I'm registered" after a slip of the finger.
  Future<void> undoRegistered(ExamPlan plan) async {
    await setExamDate(plan.examDate, location: plan.location);
    await setSetting('milestone_registered', '');
  }

  /// This week's exam practice, for the final 60 days.
  Future<Map<PlanTask, int>> practiceSince(DateTime from) async {
    final mocks = [
      for (final m in await mockHistory())
        if (!m.startedAt.isBefore(from)) m
    ];
    final sessions = await (db.select(db.practiceSessions)
          ..where((p) =>
              p.startedAt.isBiggerOrEqualValue(from) & p.deleted.equals(false)))
        .get();
    int section(String s) => mocks
        .where((m) => (jsonDecode(m.sectionsJson) as Map)['section'] == s)
        .length;
    int answered(String mode) => sessions
        .where((p) =>
            p.mode == mode &&
            (jsonDecode(p.payloadJson ?? '{}') as Map)['given'] != null)
        .length;
    return {
      PlanTask.listening: section('kuulamine') + answered('listen'),
      PlanTask.reading: section('lugemine') + answered('read'),
      PlanTask.writing: sessions.where((p) => p.mode == 'write').length,
      PlanTask.speaking: sessions.where((p) => p.mode == speakingMode).length,
      PlanTask.fullMock: [
        for (final m in mocks)
          FullMock.decode(m.id, m.startedAt, m.sectionsJson)
      ].nonNulls.where((m) => m.finished && m.listeningOrReading).length,
    };
  }

  // ---- full mock --------------------------------------------------------------

  Future<void> saveFullMock(FullMock m) => db.into(db.mockExams).insert(
        MockExamsCompanion.insert(
          id: m.id,
          startedAt: m.startedAt,
          sectionsJson: m.encode(),
          updatedAt: Value(DateTime.now()),
        ),
        mode: InsertMode.insertOrReplace,
      );

  /// The writing of a full mock also counts as writing practice.
  Future<void> saveMockWriting(FullMock m) async {
    final seconds = m.writingSeconds ?? 0;
    await db.into(db.practiceSessions).insert(
          PracticeSessionsCompanion.insert(
            id: 'ps-${m.id}',
            mode: 'write',
            startedAt: DateTime.now().subtract(Duration(seconds: seconds)),
            durationS: Value(seconds),
            payloadJson: Value(jsonEncode({
              'prompt': [for (final w in m.writing) w.task].join('\n'),
              'text': [for (final w in m.writing) w.text].join('\n\n'),
            })),
            updatedAt: Value(DateTime.now()),
          ),
          mode: InsertMode.insertOrReplace,
        );
    await logActivity(seconds < 60 ? 1 : (seconds / 60).round(), 'writing',
        detail: {'full_mock': m.id});
  }

  /// Newest first.
  Future<List<FullMock>> fullMocks() async => [
        for (final m in await mockHistory())
          FullMock.decode(m.id, m.startedAt, m.sectionsJson)
      ].nonNulls.toList();
}
