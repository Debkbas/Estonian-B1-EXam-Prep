import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';

import '../domain/corrections.dart';
import '../domain/dates.dart';
import '../domain/srs.dart';
import 'db.dart';
import 'repo.dart';

extension VocabItemSrs on VocabItem {
  SrsState get srs => SrsState(
        state: fsrsState,
        step: fsrsStep,
        stability: fsrsStability,
        difficulty: fsrsDifficulty,
        due: fsrsDue,
        lastReview: fsrsLastReview,
      );

  bool get isCorrection => prompt != null;
  bool get isOwn => chapterId == null;
}

class DeckStats {
  final int due;
  final int fresh; // new cards still offered today
  final int learned; // seen at least once
  final int mastered;
  final int total;
  final int reviewedToday;
  const DeckStats({
    required this.due,
    required this.fresh,
    required this.learned,
    required this.mastered,
    required this.total,
    required this.reviewedToday,
  });

  int get waiting => due + fresh;
}

/// What [VocabRepo.undo] needs to put a card back.
class GradedCard {
  final VocabItem before;
  final String logId;
  const GradedCard(this.before, this.logId);
}

/// Vocabulary deck: what to review now, and recording the answers.
class VocabRepo {
  final Repo repo;
  VocabRepo(this.repo);

  RadaDb get _db => repo.db;

  static const defaultNewPerDay = 10;

  Future<int> newPerDay() async =>
      int.tryParse(await repo.getSetting('vocab_new_per_day') ?? '') ??
      defaultNewPerDay;

  Future<List<VocabItem>> all() => (_db.select(_db.vocabItems)
        ..where((v) => v.deleted.equals(false))
        ..orderBy([
          (v) => OrderingTerm.asc(v.chapterId), // own cards (null) first
          (v) => OrderingTerm.asc(v.rowId),
        ]))
      .get();

  /// Starter cards open up with the course: finished chapters + current one.
  Future<Set<String>> _openChapters() async {
    final trail = await repo.loadTrail();
    return {
      ...trail.doneChapterIds,
      if (trail.currentChapter != null) trail.currentChapter!.id,
    };
  }

  Future<List<ReviewLogData>> _logs() => (_db.select(_db.reviewLog)
        ..where((r) => r.deleted.equals(false)))
      .get();

  int _introducedToday(List<ReviewLogData> logs, DateTime now) {
    final first = <String, DateTime>{};
    for (final r in logs) {
      final seen = first[r.vocabItemId];
      if (seen == null || r.reviewedAt.isBefore(seen)) {
        first[r.vocabItemId] = r.reviewedAt;
      }
    }
    final today = dayOf(now);
    return first.values.where((d) => !d.isBefore(today)).length;
  }

  Future<({List<VocabItem> due, List<VocabItem> fresh})> _pick(
      List<VocabItem> cards, List<ReviewLogData> logs, DateTime now) async {
    final due = cards.where((c) => isDue(c.srs, now)).toList()
      ..sort((a, b) => a.fsrsDue!.compareTo(b.fsrsDue!));
    final open = await _openChapters();
    final room = (await newPerDay()) - _introducedToday(logs, now);
    final fresh = cards
        .where((c) => c.srs.isNew && (c.isOwn || open.contains(c.chapterId)))
        .take(room < 0 ? 0 : room)
        .toList();
    return (due: due, fresh: fresh);
  }

  /// Today's cards: everything due, then a limited number of new ones.
  Future<List<VocabItem>> session({DateTime? now}) async {
    final p = await _pick(await all(), await _logs(), now ?? DateTime.now());
    return [...p.due, ...p.fresh];
  }

  Future<DeckStats> stats({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final cards = await all();
    final logs = await _logs();
    final p = await _pick(cards, logs, at);
    final today = dayOf(at);
    return DeckStats(
      due: p.due.length,
      fresh: p.fresh.length,
      learned: cards.where((c) => !c.srs.isNew).length,
      mastered: cards.where(isMastered).length,
      total: cards.length,
      reviewedToday: logs.where((r) => !r.reviewedAt.isBefore(today)).length,
    );
  }

  static bool isMastered(VocabItem c) =>
      c.srs.isKnown && c.fsrsStability >= 21;

  /// Stores [next] (one of `outcomes(card.srs, now)`) and logs the answer.
  Future<GradedCard> grade(VocabItem card, Grade grade, SrsState next) async {
    final now = next.lastReview!;
    final logId = 'rev-${now.microsecondsSinceEpoch}-${card.id}';
    await _db.transaction(() async {
      await (_db.update(_db.vocabItems)..where((v) => v.id.equals(card.id)))
          .write(VocabItemsCompanion(
        fsrsState: Value(next.state),
        fsrsStep: Value(next.step),
        fsrsStability: Value(next.stability),
        fsrsDifficulty: Value(next.difficulty),
        fsrsDue: Value(next.due),
        fsrsLastReview: Value(next.lastReview),
        updatedAt: Value(now),
      ));
      await _db.into(_db.reviewLog).insert(ReviewLogCompanion.insert(
            id: logId,
            vocabItemId: card.id,
            reviewedAt: now,
            rating: grade.name,
            createdAt: Value(now),
            updatedAt: Value(now),
          ));
    });
    return GradedCard(card, logId);
  }

  Future<void> undo(GradedCard g) async {
    // One second ahead: timestamps are stored in whole seconds, and the undo
    // must win over the answer if that was already synced.
    final now = DateTime.now().add(const Duration(seconds: 1));
    await _db.transaction(() async {
      // replace() also clears fields that were empty before the answer.
      await _db
          .update(_db.vocabItems)
          .replace(g.before.copyWith(updatedAt: now));
      await (_db.update(_db.reviewLog)..where((r) => r.id.equals(g.logId)))
          .write(ReviewLogCompanion(
              deleted: const Value(true), updatedAt: Value(now)));
    });
  }

  Future<VocabItem?> byId(String id) => (_db.select(_db.vocabItems)
        ..where((v) => v.id.equals(id)))
      .getSingleOrNull();

  Future<void> save({
    VocabItem? existing,
    required String et,
    required String en,
    String? exampleEt,
    String? exampleEn,
  }) async {
    final now = DateTime.now();
    String? blank(String? s) =>
        s == null || s.trim().isEmpty ? null : s.trim();
    if (existing != null) {
      await (_db.update(_db.vocabItems)
            ..where((v) => v.id.equals(existing.id)))
          .write(VocabItemsCompanion(
        et: Value(et.trim()),
        en: Value(en.trim()),
        exampleEt: Value(blank(exampleEt)),
        exampleEn: Value(blank(exampleEn)),
        updatedAt: Value(now),
      ));
      return;
    }
    await _db.into(_db.vocabItems).insert(VocabItemsCompanion.insert(
          id: 'v-own-${now.microsecondsSinceEpoch}',
          et: et.trim(),
          en: en.trim(),
          exampleEt: Value(blank(exampleEt)),
          exampleEn: Value(blank(exampleEn)),
          source: const Value('manual'),
          createdAt: Value(now),
          updatedAt: Value(now),
        ));
  }

  Future<void> setDeleted(VocabItem card, bool deleted) =>
      (_db.update(_db.vocabItems)..where((v) => v.id.equals(card.id))).write(
          VocabItemsCompanion(
              deleted: Value(deleted), updatedAt: Value(DateTime.now())));

  /// Same mistake → same id, so adding it twice (or on two devices) is one card.
  static String correctionId(Correction c) {
    final hash = sha256.convert(utf8.encode('${c.original}|${c.corrected}'));
    return 'v-fix-${hash.toString().substring(0, 20)}';
  }

  Future<bool> hasCorrection(Correction c) async {
    final row = await byId(correctionId(c));
    return row != null && !row.deleted;
  }

  Future<void> addCorrection(Correction c, {required bool verified}) async {
    if (await hasCorrection(c)) return;
    final now = DateTime.now();
    await _db.into(_db.vocabItems).insert(
          VocabItemsCompanion.insert(
            id: correctionId(c),
            et: c.corrected,
            en: c.reason,
            prompt: Value(c.original),
            source: Value(verified ? 'correction' : 'correction-local'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
          mode: InsertMode.insertOrReplace,
        );
  }
}
