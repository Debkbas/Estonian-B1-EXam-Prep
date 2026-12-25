import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/seed_loader.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/services/sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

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

/// Leaves [n] words of the deck last seen a month ago and due since; the later
/// in the deck, the shakier.
Future<List<VocabItem>> afterBreak(VocabRepo vocab, int n,
    [DateTime? at]) async {
  final now = at ?? DateTime.now(), db = vocab.repo.db;
  final cards = (await vocab.unchecked()).take(n).toList();
  await db.batch((b) {
    for (final (i, c) in cards.indexed) {
      b.update(
          db.vocabItems,
          VocabItemsCompanion(
              fsrsState: const Value('review'),
              fsrsStability: Value(20.52 - i * 0.05),
              fsrsDifficulty: const Value(5),
              fsrsLastReview: Value(addDays(now, -30)),
              fsrsDue: Value(addDays(now, -10))),
          where: (v) => v.id.equals(c.id));
      b.insert(
          db.reviewLog,
          ReviewLogCompanion.insert(
              id: 'met-${c.id}',
              vocabItemId: c.id,
              reviewedAt: addDays(now, -40 + i % 10),
              rating: 'good'));
    }
  });
  return cards;
}

String seedFile(String name) => File('assets/seed/$name').readAsStringSync();

/// The dates of a word's two parts; Rada up to 0.10.1 does not know them.
const wordDates = ['edited_at', 'fsrs_updated_at'];

/// Server stand-in that stores rows the way Supabase would: an upsert leaves
/// columns alone that it does not mention, and unknown ones are an error.
class FakeRemote implements RemoteStore {
  final Map<String, Map<String, SyncRow>> tables = {};
  final Map<String, Object> failing = {};

  /// False: the learner has not run the latest schema.sql.
  bool hasWordDates = true;

  /// Runs once while rows of that table are on their way.
  final Map<String, Future<void> Function()> duringUpsert = {};

  @override
  Future<List<SyncRow>> fetchAll(String table) async {
    final error = failing[table];
    if (error != null) throw error;
    return [
      for (final r in tables[table]?.values ?? const <SyncRow>[])
        {
          if (table == 'vocab_items' && hasWordDates)
            for (final c in wordDates) c: null,
          ...r,
        }
    ];
  }

  @override
  Future<void> upsert(String table, List<SyncRow> rows) async {
    await duringUpsert.remove(table)?.call();
    for (final c in wordDates) {
      if (!hasWordDates && rows.any((r) => r.containsKey(c))) {
        throw PostgrestException(
            message: "Could not find the '$c' column of '$table' in the schema cache",
            code: 'PGRST204');
      }
    }
    for (final r in rows) {
      ((tables[table] ??= {})[r['id'] as String] ??= {}).addAll(r);
    }
  }
}

/// The same server as Rada 0.10.1 uses it: whole rows, no dates per part.
class OldRada implements RemoteStore {
  final RemoteStore server;
  OldRada(this.server);

  List<SyncRow> _undated(List<SyncRow> rows) => [
        for (final r in rows)
          {
            for (final e in r.entries)
              if (!wordDates.contains(e.key)) e.key: e.value
          }
      ];

  @override
  Future<List<SyncRow>> fetchAll(String table) async =>
      _undated(await server.fetchAll(table));

  @override
  Future<void> upsert(String table, List<SyncRow> rows) =>
      server.upsert(table, _undated(rows));
}
