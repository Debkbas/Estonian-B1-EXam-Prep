import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import '../data/db.dart';

/// Settings that must never leave the device in an export.
const _secretSettings = {
  'anthropic_key',
  'supabase_key',
  'supabase_url',
  'hub_link',
  'hub_devices',
  'hub_id',
  'hub_self',
};

/// Local times without a zone, so a study day stays the same day anywhere.
const exportSerializer =
    ValueSerializer.defaults(serializeDateTimeValuesAsString: true);

/// Spec §9 escape hatch: everything the learner created, as readable JSON.
/// Course texts and exam files are left out because the app can recreate them.
Future<String> exportJson(RadaDb db, {DateTime? now}) async {
  Future<List<Map<String, dynamic>>> rows<T extends Table, D extends DataClass>(
          TableInfo<T, D> table) async =>
      [for (final r in await db.select(table).get()) r.toJson(serializer: exportSerializer)];

  final settings = await db.select(db.settingsKv).get();
  return const JsonEncoder.withIndent(' ').convert({
    'app': 'rada',
    'schema_version': db.schemaVersion,
    'exported_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'progress_entries': await rows(db.progressEntries),
    'activity_log': await rows(db.activityLog),
    'vocab_items': await rows(db.vocabItems),
    'review_log': await rows(db.reviewLog),
    'practice_sessions': await rows(db.practiceSessions),
    'mock_exams': await rows(db.mockExams),
    'answer_keys': await rows(db.answerKeys),
    'exam_plans': await rows(db.examPlans),
    'settings': {
      for (final s in settings)
        if (!_secretSettings.contains(s.key)) s.key: s.value,
    },
  });
}

/// Writes to Downloads on the Mac, or the app's own folder on Android.
Future<File> saveExport(String json, {DateTime? now}) async {
  final dir =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final stamp = (now ?? DateTime.now())
      .toIso8601String()
      .substring(0, 19)
      .replaceAll(':', '-');
  final file = File('${dir.path}/rada-export-$stamp.json');
  await file.create(recursive: true);
  return file.writeAsString(json);
}

/// A sound file the learner picked.
typedef SoundFile = ({String name, Uint8List bytes});

/// Where exports go and imports come from.
class DataFiles {
  const DataFiles();

  Future<String> save(String json) async => (await saveExport(json)).path;

  /// Null if the learner changed their mind.
  Future<String?> pick() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Rada',
        extensions: ['json'],
        // Android file apps often do not know what a .json file is.
        mimeTypes: ['application/json', 'text/plain', 'application/octet-stream'],
      ),
    ]);
    return file?.readAsString();
  }

  /// Null if the learner changed their mind.
  Future<SoundFile?> pickSound() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Audio',
        extensions: ['mp3', 'm4a', 'wav', 'aac', 'ogg'],
        mimeTypes: ['audio/*'],
      ),
    ]);
    return file == null
        ? null
        : (name: file.name, bytes: await file.readAsBytes());
  }
}
