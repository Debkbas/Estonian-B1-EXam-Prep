import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/db.dart';
import '../data/mistake_repo.dart';
import '../data/repo.dart';
import '../data/seed_loader.dart' show seedTimestamp;
import '../data/word_merge.dart';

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

  /// What `into` becomes once it has seen `from`; null if nothing changes.
  final SyncRow? Function(SyncRow from, SyncRow into) merge;

  /// Columns [merge] needs. A server without them gets whole rows instead.
  final List<String> dates;
  const _SyncTable(this.name, this.read, this.write,
      {this.merge = _laterRow, this.dates = const []});
}

SyncRow? _laterRow(SyncRow from, SyncRow into) =>
    _local(from['updated_at'] as String)
            .isAfter(_local(into['updated_at'] as String))
        ? from
        : null;

/// Spec §9 — Supabase courier, local-first, last write wins per row on
/// updated_at. Log tables never change a row, so the same rule covers them.
/// A word is two parts, its text and its review state, with a date each.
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
    // The learner may not have run the latest schema.sql. An empty table does
    // not tell; then the upload does.
    final whole = remote.isNotEmpty &&
        !table.dates.every((c) => remote.any((r) => r.containsKey(c)));
    List<SyncRow> news(List<SyncRow> from, List<SyncRow> into) {
      final there = {for (final r in into) r['id']: r};
      final merge = whole ? _laterRow : table.merge;
      return [
        for (final r in from)
          there.containsKey(r['id']) ? merge(r, there[r['id']]!) : r,
      ].nonNulls.toList();
    }

    final push = news(local, remote);
    final pull = news(remote, local);

    if (push.isNotEmpty) await _upload(table, push, whole: whole);
    var pulled = 0;
    if (pull.isNotEmpty) {
      await _db.transaction(() async {
        // The learner may have gone on working while rows were on their way.
        for (final r in news(remote, await table.read())) {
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

  Future<void> _upload(_SyncTable table, List<SyncRow> rows,
      {required bool whole}) async {
    if (!whole) {
      try {
        return await _remote.upsert(table.name, rows);
      } on PostgrestException catch (e) {
        // PostgREST and Postgres for "no such column", which they name.
        final missing = e.code == 'PGRST204' || e.code == '42703';
        if (table.dates.isEmpty ||
            !(missing || table.dates.any(e.message.contains))) {
          rethrow;
        }
      }
    }
    await _remote.upsert(table.name, [
      for (final r in rows)
        {
          for (final e in r.entries)
            if (!table.dates.contains(e.key)) e.key: e.value
        }
    ]);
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

  static SyncRow _wordRow(VocabItem v) => {
        'id': v.id,
        'created_at': _utc(v.createdAt),
        'updated_at': _utc(v.updatedAt),
        'device_id': v.deviceId,
        'deleted': v.deleted,
        'et': v.et,
        'en': v.en,
        'example_et': v.exampleEt,
        'example_en': v.exampleEn,
        'source': v.source,
        'chapter_id': v.chapterId,
        'prompt': v.prompt,
        'fsrs_due': _utcOrNull(v.fsrsDue),
        'fsrs_last_review': _utcOrNull(v.fsrsLastReview),
        'fsrs_stability': v.fsrsStability,
        'fsrs_difficulty': v.fsrsDifficulty,
        'fsrs_state': v.fsrsState,
        'fsrs_step': v.fsrsStep,
        'edited_at': _utcOrNull(v.editedAt),
        'fsrs_updated_at': _utcOrNull(v.fsrsUpdatedAt),
      };

  static VocabItem _word(SyncRow r) {
    // In whole seconds, as the database stores them.
    DateTime? time(String column) {
      final at = _localOrNull(r[column]);
      return at?.copyWith(millisecond: 0, microsecond: 0);
    }

    final updated = time('updated_at')!;
    return VocabItem(
      id: r['id'] as String,
      createdAt: time('created_at') ?? updated,
      updatedAt: updated,
      deviceId: r['device_id'] as String? ?? 'remote',
      deleted: r['deleted'] as bool? ?? false,
      et: r['et'] as String,
      en: r['en'] as String,
      exampleEt: r['example_et'] as String?,
      exampleEn: r['example_en'] as String?,
      source: r['source'] as String?,
      chapterId: r['chapter_id'] as String?,
      prompt: r['prompt'] as String?,
      fsrsDue: time('fsrs_due'),
      fsrsLastReview: time('fsrs_last_review'),
      fsrsStability: (r['fsrs_stability'] as num).toDouble(),
      fsrsDifficulty: (r['fsrs_difficulty'] as num).toDouble(),
      fsrsState: r['fsrs_state'] as String,
      fsrsStep: r['fsrs_step'] as int?,
      editedAt: time('edited_at'),
      fsrsUpdatedAt: time('fsrs_updated_at'),
    );
  }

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
            _wordRow(r.copyWith(deviceId: deviceId)),
      ],
      (r) => _put(_db.vocabItems, _word(r).dated),
      dates: const ['edited_at', 'fsrs_updated_at'],
      merge: (from, into) {
        final word = mergeWord(_word(from), _word(into));
        return word == null ? null : _wordRow(word);
      },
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
