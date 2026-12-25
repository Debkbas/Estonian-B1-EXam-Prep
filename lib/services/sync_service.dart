import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/db.dart';
import '../data/mistake_repo.dart';
import '../data/repo.dart';
import '../data/seed_loader.dart' show seedTimestamp;

/// Initializes Supabase from in-app settings (settings_kv) — B1 fix: the
/// user consumes CI binaries, so configuration must live in the app.
/// Returns true when configured. Safe to call again after settings change
/// (re-initialization with new values requires an app restart; we report
/// the current state honestly).
Future<bool> initSupabaseFromSettings(Repo repo) async {
  final url = (await repo.getSetting('supabase_url') ?? '').trim();
  final key = (await repo.getSetting('supabase_key') ?? '').trim();
  if (url.isEmpty || key.isEmpty) return false;
  try {
    try {
      // Already initialized? (throws if not)
      Supabase.instance.client;
      return true;
    } catch (_) {}
    await Supabase.initialize(url: url, publishableKey: key);
    return true;
  } catch (_) {
    return false;
  }
}

/// All timestamps cross the wire as UTC ISO-8601 (B4 fix). Local DateTimes
/// are converted on push and back to local on pull so calendar-day
/// bucketing (activity_log.date) survives the round trip.
String _utc(DateTime d) => d.toUtc().toIso8601String();
DateTime _local(String iso) => DateTime.parse(iso).toLocal();

DateTime? _localOrNull(Object? iso) =>
    iso == null ? null : _local(iso as String);
String? _utcOrNull(DateTime? d) => d == null ? null : _utc(d);

typedef SyncRow = Map<String, dynamic>;

/// The server side of sync, small enough to fake in tests.
abstract class RemoteStore {
  Future<List<SyncRow>> fetchAll(String table);
  Future<void> upsert(String table, List<SyncRow> rows);
}

class SupabaseStore implements RemoteStore {
  final SupabaseClient _client;
  SupabaseStore(this._client);

  // Supabase returns at most 1000 rows per request by default.
  static const _page = 1000;

  @override
  Future<List<SyncRow>> fetchAll(String table) async {
    final rows = <SyncRow>[];
    while (true) {
      final page = await _client
          .from(table)
          .select()
          .order('id')
          .range(rows.length, rows.length + _page - 1);
      rows.addAll(page);
      if (page.length < _page) return rows;
    }
  }

  @override
  Future<void> upsert(String table, List<SyncRow> rows) async {
    for (var i = 0; i < rows.length; i += 500) {
      await _client.from(table).upsert(rows.skip(i).take(500).toList());
    }
  }
}

class SyncResult {
  final int pushed;
  final int pulled;

  /// Tables the server rejected, with its message.
  final Map<String, String> failed;
  const SyncResult(this.pushed, this.pulled, this.failed);
}

/// One synced table: how to read local rows and how to store a remote one.
class _SyncTable {
  final String name;
  final Future<List<SyncRow>> Function() read;
  final Future<void> Function(SyncRow) write;
  const _SyncTable(this.name, this.read, this.write);
}

/// Spec §9 — Supabase courier, local-first, last write wins per row on
/// updated_at. Log tables never change a row, so the same rule covers them.
class SyncService {
  final RemoteStore _remote;
  final RadaDb _db;
  final String deviceId;

  SyncService(this._remote, this._db, {required this.deviceId});

  /// A table the server rejects (typically: schema.sql is out of date) is
  /// reported and skipped. Network errors abort the whole run.
  Future<SyncResult> syncNow() async {
    var pushed = 0, pulled = 0;
    final failed = <String, String>{};
    for (final table in _tables) {
      try {
        final (up, down) = await _sync(table);
        pushed += up;
        pulled += down;
      } on PostgrestException catch (e) {
        failed[table.name] = e.message;
      }
    }
    return SyncResult(pushed, pulled, failed);
  }

  Future<(int, int)> _sync(_SyncTable table) async {
    final remote = await _remote.fetchAll(table.name);
    final local = await table.read();
    final remoteAt = {
      for (final r in remote) r['id']: _local(r['updated_at'] as String)
    };
    final localAt = {
      for (final r in local) r['id']: _local(r['updated_at'] as String)
    };

    final push = [
      for (final r in local)
        if (remoteAt[r['id']]?.isBefore(localAt[r['id']]!) ?? true) r,
    ];
    final pull = [
      for (final r in remote)
        if (localAt[r['id']]?.isBefore(remoteAt[r['id']]!) ?? true) r,
    ];

    if (push.isNotEmpty) await _remote.upsert(table.name, push);
    var pulled = 0;
    if (pull.isNotEmpty) {
      await _db.transaction(() async {
        // The learner may have gone on working while rows were on their way.
        final nowAt = {
          for (final r in await table.read())
            r['id']: _local(r['updated_at'] as String)
        };
        for (final r in pull) {
          if (!(nowAt[r['id']]?.isBefore(remoteAt[r['id']]!) ?? true)) continue;
          await table.write(r);
          pulled++;
        }
        if (pull.any(_mayHoldMistakes)) {
          await (_db.delete(_db.settingsKv)
                ..where((s) => s.key.equals(MistakeRepo.historyRead)))
              .go();
        }
      });
    }
    return (push.length, pulled);
  }

  /// Letters, exams and correction cards; an older Rada sends no mistakes.
  static bool _mayHoldMistakes(SyncRow r) =>
      r['mode'] == 'write' ||
      r['mode'] == Repo.speakingMode ||
      r['prompt'] != null;

  SyncRow _meta(String id, DateTime created, DateTime updated, bool deleted) => {
        'id': id,
        'created_at': _utc(created),
        'updated_at': _utc(updated),
        'device_id': deviceId,
        'deleted': deleted,
      };

  static Value<DateTime> _created(SyncRow r) => r['created_at'] == null
      ? const Value.absent()
      : Value(_local(r['created_at'] as String));
  static Value<DateTime> _updated(SyncRow r) =>
      Value(_local(r['updated_at'] as String));
  static Value<String> _device(SyncRow r) =>
      Value(r['device_id'] as String? ?? 'remote');
  static Value<bool> _deleted(SyncRow r) => Value(r['deleted'] as bool? ?? false);

  Future<void> _put<T extends Table, D>(
          TableInfo<T, D> table, Insertable<D> row) =>
      _db.into(table).insert(row, mode: InsertMode.insertOrReplace);

  late final List<_SyncTable> _tables = [
    _SyncTable(
      'progress_entries',
      () async => [
        for (final r in await _db.select(_db.progressEntries).get())
          {
            ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
            'target_type': r.targetType,
            'target_id': r.targetId,
            'status': r.status,
            'completed_at': _utcOrNull(r.completedAt),
            'self_score': r.selfScore,
            'note': r.note,
          }
      ],
      (r) => _put(
          _db.progressEntries,
          ProgressEntriesCompanion.insert(
            id: r['id'] as String,
            targetType: r['target_type'] as String,
            targetId: r['target_id'] as String,
            status: Value(r['status'] as String? ?? 'todo'),
            completedAt: Value(_localOrNull(r['completed_at'])),
            selfScore: Value(r['self_score'] as int?),
            note: Value(r['note'] as String?),
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
    _SyncTable(
      'activity_log',
      () async => [
        for (final r in await _db.select(_db.activityLog).get())
          {
            ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
            'date': _utc(r.date),
            'minutes': r.minutes,
            'kind': r.kind,
            'detail_json': r.detailJson,
          }
      ],
      (r) => _put(
          _db.activityLog,
          ActivityLogCompanion.insert(
            id: r['id'] as String,
            date: _local(r['date'] as String),
            minutes: r['minutes'] as int,
            kind: r['kind'] as String,
            detailJson: Value(r['detail_json'] as String?),
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
    _SyncTable(
      'mock_exams',
      () async => [
        for (final r in await _db.select(_db.mockExams).get())
          {
            ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
            'started_at': _utc(r.startedAt),
            'sections_json': r.sectionsJson,
            'total_pct': r.totalPct,
            'notes': r.notes,
          }
      ],
      (r) => _put(
          _db.mockExams,
          MockExamsCompanion.insert(
            id: r['id'] as String,
            startedAt: _local(r['started_at'] as String),
            sectionsJson: r['sections_json'] as String,
            totalPct: Value((r['total_pct'] as num?)?.toDouble()),
            notes: Value(r['notes'] as String?),
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
    _SyncTable(
      'answer_keys',
      () async => [
        for (final r in await _db.select(_db.answerKeys).get())
          {
            ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
            'exam_asset_id': r.examAssetId,
            'answers_json': r.answersJson,
          }
      ],
      (r) => _put(
          _db.answerKeys,
          AnswerKeysCompanion.insert(
            id: r['id'] as String,
            examAssetId: r['exam_asset_id'] as String,
            answersJson: r['answers_json'] as String,
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
    _SyncTable(
      'exam_plans',
      () async => [
        for (final r in await _db.select(_db.examPlans).get())
          {
            ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
            'exam_date': _utc(r.examDate),
            'registration_deadline': _utc(r.registrationDeadline),
            'consultation_date': _utcOrNull(r.consultationDate),
            'registered': r.registered,
            'location': r.location,
          }
      ],
      (r) => _put(
          _db.examPlans,
          ExamPlansCompanion.insert(
            id: r['id'] as String,
            examDate: _local(r['exam_date'] as String),
            registrationDeadline: _local(r['registration_deadline'] as String),
            consultationDate: Value(_localOrNull(r['consultation_date'])),
            registered: Value(r['registered'] as bool? ?? false),
            location: Value(r['location'] as String?),
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
    _SyncTable(
      'vocab_items',
      () async => [
        for (final r in await _db.select(_db.vocabItems).get())
          // Untouched starter cards exist on every device already.
          if (r.updatedAt.isAfter(seedTimestamp))
            {
              ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
              'et': r.et,
              'en': r.en,
              'example_et': r.exampleEt,
              'example_en': r.exampleEn,
              'source': r.source,
              'chapter_id': r.chapterId,
              'prompt': r.prompt,
              'fsrs_due': _utcOrNull(r.fsrsDue),
              'fsrs_last_review': _utcOrNull(r.fsrsLastReview),
              'fsrs_stability': r.fsrsStability,
              'fsrs_difficulty': r.fsrsDifficulty,
              'fsrs_state': r.fsrsState,
              'fsrs_step': r.fsrsStep,
            }
      ],
      (r) => _put(
          _db.vocabItems,
          VocabItemsCompanion.insert(
            id: r['id'] as String,
            et: r['et'] as String,
            en: r['en'] as String,
            exampleEt: Value(r['example_et'] as String?),
            exampleEn: Value(r['example_en'] as String?),
            source: Value(r['source'] as String?),
            chapterId: Value(r['chapter_id'] as String?),
            prompt: Value(r['prompt'] as String?),
            fsrsDue: Value(_localOrNull(r['fsrs_due'])),
            fsrsLastReview: Value(_localOrNull(r['fsrs_last_review'])),
            fsrsStability: Value((r['fsrs_stability'] as num).toDouble()),
            fsrsDifficulty: Value((r['fsrs_difficulty'] as num).toDouble()),
            fsrsState: Value(r['fsrs_state'] as String),
            fsrsStep: Value(r['fsrs_step'] as int?),
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
    _SyncTable(
      'review_log',
      () async => [
        for (final r in await _db.select(_db.reviewLog).get())
          {
            ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
            'vocab_item_id': r.vocabItemId,
            'reviewed_at': _utc(r.reviewedAt),
            'rating': r.rating,
          }
      ],
      (r) => _put(
          _db.reviewLog,
          ReviewLogCompanion.insert(
            id: r['id'] as String,
            vocabItemId: r['vocab_item_id'] as String,
            reviewedAt: _local(r['reviewed_at'] as String),
            rating: r['rating'] as String,
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
    _SyncTable(
      'practice_sessions',
      () async => [
        for (final r in await _db.select(_db.practiceSessions).get())
          {
            ..._meta(r.id, r.createdAt, r.updatedAt, r.deleted),
            'mode': r.mode,
            'started_at': _utc(r.startedAt),
            'duration_s': r.durationS,
            'llm_backend': r.llmBackend,
            'payload_json': r.payloadJson,
          }
      ],
      (r) => _put(
          _db.practiceSessions,
          PracticeSessionsCompanion.insert(
            id: r['id'] as String,
            mode: r['mode'] as String,
            startedAt: _local(r['started_at'] as String),
            durationS: Value(r['duration_s'] as int? ?? 0),
            llmBackend: Value(r['llm_backend'] as String?),
            payloadJson: Value(r['payload_json'] as String?),
            createdAt: _created(r),
            updatedAt: _updated(r),
            deviceId: _device(r),
            deleted: _deleted(r),
          )),
    ),
  ];
}
