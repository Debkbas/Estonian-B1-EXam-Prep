import 'dart:convert';

import 'package:drift/drift.dart';

import '../data/db.dart';
import '../data/mistake_repo.dart';
import '../data/word_merge.dart';
import 'export_service.dart';

enum ImportTrouble { notRada, newerVersion, damaged }

class ImportException implements Exception {
  final ImportTrouble trouble;
  const ImportException(this.trouble);
}

/// Harmless on any device. Addresses, keys and pairings are never taken from
/// a file, not even from one that was edited by hand.
const _settings = {
  'goal_minutes',
  'ui_lang',
  'theme',
  'vocab_new_per_day',
  'vocab_english_first',
  'tts_voice',
};

/// Texts not handed in yet, so that they move to a new device too.
const _drafts = {'letter_draft', 'draft_writing'};

bool _isDraft(Object? value) {
  try {
    return jsonDecode(value as String) is Map;
  } catch (_) {
    return false;
  }
}

/// What a file holds compared with this device. Nothing has been written yet.
class ImportPlan {
  final DateTime exportedAt;

  /// Entries this device lacks, and entries the file has in a newer version.
  final int added, newer;

  /// Taken over only on a device without study of its own.
  final Map<String, String> settings;
  final List<Future<void> Function()> _writes;
  final RadaDb _db;

  const ImportPlan._(this._db, this.exportedAt, this.added, this.newer,
      this.settings, this._writes);

  bool get isEmpty => added + newer + settings.length == 0;

  /// All or nothing.
  Future<void> apply() => _db.transaction(() async {
        for (final w in _writes) {
          await w();
        }
        // The file may come from a Rada that did not keep mistakes yet.
        await (_db.delete(_db.settingsKv)
              ..where((s) => s.key.equals(MistakeRepo.historyRead)))
            .go();
        for (final e in settings.entries) {
          await _db.into(_db.settingsKv).insert(
              SettingsKvCompanion.insert(key: e.key, value: e.value),
              mode: InsertMode.insertOrReplace);
        }
      });
}

/// Reads an export and works out what it would change. Newer wins per entry,
/// as in sync, and for a word separately for its text and its review state;
/// an entry the file lacks is left alone.
Future<ImportPlan> planImport(RadaDb db, String text) async {
  final Map<String, dynamic> file;
  try {
    file = jsonDecode(text) as Map<String, dynamic>;
  } catch (_) {
    throw const ImportException(ImportTrouble.notRada);
  }
  if (file['app'] != 'rada') {
    throw const ImportException(ImportTrouble.notRada);
  }
  final version = file['schema_version'];
  if (version is int && version > db.schemaVersion) {
    throw const ImportException(ImportTrouble.newerVersion);
  }

  var added = 0, newer = 0;
  final writes = <Future<void> Function()>[];

  Future<int> compare<T extends Table, D extends DataClass>(
    String name,
    TableInfo<T, D> table,
    D Function(Map<String, dynamic>) read,
    ({String id, DateTime at}) Function(D) key, [
    D? Function(D from, D into)? merge,
  ]) async {
    final here = {for (final r in await db.select(table).get()) key(r).id: r};
    for (final j in (file[name] as List? ?? const [])) {
      final row = read(j as Map<String, dynamic>);
      final k = key(row);
      final own = here[k.id];
      final mine = own == null ? null : key(own).at;
      // An untouched starter word is not something of the learner's. Its 1970
      // date is a local time and shifts between time zones.
      if (mine != null && k.at.year < 1971) continue;
      final untouched =
          name == 'vocab_items' && mine?.millisecondsSinceEpoch == 0;
      final D? next;
      if (own == null || untouched) {
        next = row;
      } else if (merge != null) {
        next = merge(row, own);
      } else {
        next = k.at.isAfter(mine!) ? row : null;
      }
      if (next == null) continue;
      final write = next as Insertable<D>;
      own == null || untouched ? added++ : newer++;
      writes.add(() => db
          .into(table)
          .insert(write, mode: InsertMode.insertOrReplace));
    }
    return here.length;
  }

  try {
    const s = exportSerializer;
    final studied = await compare('activity_log', db.activityLog,
        (j) => ActivityLogData.fromJson(j, serializer: s),
        (r) => (id: r.id, at: r.updatedAt));
    final chapters = await compare('progress_entries', db.progressEntries,
        (j) => ProgressEntry.fromJson(j, serializer: s),
        (r) => (id: r.id, at: r.updatedAt));
    await compare('vocab_items', db.vocabItems,
        (j) => VocabItem.fromJson(j, serializer: s).dated,
        (r) => (id: r.id, at: r.updatedAt),
        mergeWord);
    final reviews = await compare('review_log', db.reviewLog,
        (j) => ReviewLogData.fromJson(j, serializer: s),
        (r) => (id: r.id, at: r.updatedAt));
    await compare('practice_sessions', db.practiceSessions,
        (j) => PracticeSession.fromJson(j, serializer: s),
        (r) => (id: r.id, at: r.updatedAt));
    await compare('mock_exams', db.mockExams,
        (j) => MockExam.fromJson(j, serializer: s),
        (r) => (id: r.id, at: r.updatedAt));
    await compare('answer_keys', db.answerKeys,
        (j) => AnswerKey.fromJson(j, serializer: s),
        (r) => (id: r.id, at: r.updatedAt));
    await compare('exam_plans', db.examPlans,
        (j) => ExamPlan.fromJson(j, serializer: s),
        (r) => (id: r.id, at: r.updatedAt));

    final fresh = studied + chapters + reviews == 0;
    final settings = file['settings'] as Map<String, dynamic>? ?? const {};
    return ImportPlan._(
      db,
      DateTime.parse(file['exported_at'] as String).toLocal(),
      added,
      newer,
      {
        if (fresh)
          for (final e in settings.entries)
            if (_settings.contains(e.key) ||
                _drafts.contains(e.key) && _isDraft(e.value))
              e.key: e.value as String,
      },
      writes,
    );
  } catch (_) {
    throw const ImportException(ImportTrouble.damaged);
  }
}
