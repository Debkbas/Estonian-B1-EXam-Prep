import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/seed_loader.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/services/sync_service.dart';

/// In-memory database seeded exactly like the app does on first launch.
Future<RadaDb> seededDb() async {
  // Texts kept from an earlier test belong to its clock, which has stopped.
  rootBundle.clear();
  final db = RadaDb(NativeDatabase.memory());
  await seedSyllabus(db);
  await seedExamAssetsIfEmpty(db);
  await seedVocab(db);
  rootBundle.clear();
  return db;
}

VocabRepo vocabOf(RadaDb db) => VocabRepo(Repo(db));

String seedFile(String name) => File('assets/seed/$name').readAsStringSync();

/// Server stand-in that stores rows the way Supabase would.
class FakeRemote implements RemoteStore {
  final Map<String, Map<String, SyncRow>> tables = {};
  final Map<String, Object> failing = {};

  /// Runs once while rows of that table are on their way.
  final Map<String, Future<void> Function()> duringUpsert = {};

  @override
  Future<List<SyncRow>> fetchAll(String table) async {
    final error = failing[table];
    if (error != null) throw error;
    return [...?tables[table]?.values.map(Map.of)];
  }

  @override
  Future<void> upsert(String table, List<SyncRow> rows) async {
    await duringUpsert.remove(table)?.call();
    for (final r in rows) {
      (tables[table] ??= {})[r['id'] as String] = Map.of(r);
    }
  }
}
