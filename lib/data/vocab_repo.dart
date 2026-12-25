import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';

import '../domain/corrections.dart';
import '../domain/dates.dart';
import '../domain/official_words.dart';
import '../domain/srs.dart';
import '../domain/word_pace.dart';
import 'db.dart';
import 'repo.dart';
import 'seed_loader.dart' show commonWords;

const nextSource = 'next';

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

  /// One of Rada's words that the learner asked for before its turn. Kept in
  /// `source`, which syncs with the text.
  bool get isNext => source == nextSource && srs.isNew;

  /// One of Rada's words that has not come up yet and may not for months.
  bool get isWaiting => !isOwn && srs.isNew && !isNext;
}

class DeckStats {
  final int due;
  final int fresh; // new cards still offered today
  final int learned; // seen at least once
  final int mastered;
  /// Mastered words of the official list up to B1.
  final int official;
  final int reviewedToday;
  final WordsLeft left;
  const DeckStats({
    required this.due,
    required this.fresh,
    required this.learned,
    required this.mastered,
    required this.official,
    required this.reviewedToday,
    required this.left,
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
  /// Common words fill what is left of the day's new ones.
  Future<Set<String>> _openChapters() async {
    final trail = await repo.loadTrail();
    return {
      ...trail.doneChapterIds,
      if (trail.currentChapter != null) trail.currentChapter!.id,
      ...commonWords,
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

  Future<({List<VocabItem> due, List<VocabItem> fresh, WordsLeft left})> _pick(
      List<VocabItem> cards, List<ReviewLogData> logs, DateTime now) async {
    final due = cards.where((c) => isDue(c.srs, now)).toList()
      ..sort((a, b) => a.fsrsDue!.compareTo(b.fsrsDue!));
    final open = await _openChapters();
    final room = (await newPerDay()) - _introducedToday(logs, now);
    final own = {
      for (final c in cards)
        if (c.isOwn && !c.isCorrection) c.et.trim().toLowerCase()
    };
    final coming = [
      for (final c in cards)
        if (c.srs.isNew &&
            // Added by the learner before Rada had it.
            (!commonWords.contains(c.chapterId) ||
                !own.contains(c.et.toLowerCase())))
          c
    ];
    final asked = coming.where((c) => c.isNext).toList()
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    final today = room < 0 ? 0 : room;
    final fresh = [
      ...asked,
      ...coming.where((c) =>
          !c.isNext && (c.isOwn || open.contains(c.chapterId))),
    ].take(today).toList();
    final left = WordsLeft(
      // Keeleklikk's words come before the common ones, whatever their level.
      a2: coming
          .where((c) =>
              c.isOwn ||
              c.isNext ||
              c.chapterId!.startsWith('kk') ||
              OfficialWords.list.isA2(c.et))
          .length,
      b1: coming.length,
      today: today,
    );
    return (due: due, fresh: fresh, left: left);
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
      official: {
        for (final c in cards)
          if (isMastered(c) && !c.isCorrection && OfficialWords.list.contains(c.et))
            c.et.trim().toLowerCase()
      }.length,
      reviewedToday: logs.where((r) => !r.reviewedAt.isBefore(today)).length,
      left: p.left,
    );
  }

  static bool isMastered(VocabItem c) =>
      c.srs.isKnown && c.fsrsStability >= 21;

  /// A moment later than the card's last change, in the whole seconds that are
  /// stored: a change must win over the one it was made on.
  static DateTime _after(VocabItem? card, DateTime now) {
    final next = card?.updatedAt.add(const Duration(seconds: 1));
    return next == null || now.isAfter(next) ? now : next;
  }

  Future<void> _setReview(String id, SrsState s, DateTime now) async {
    final at = _after(await byId(id), now);
    await (_db.update(_db.vocabItems)..where((v) => v.id.equals(id)))
        .write(VocabItemsCompanion(
      fsrsState: Value(s.state),
      fsrsStep: Value(s.step),
      fsrsStability: Value(s.stability),
      fsrsDifficulty: Value(s.difficulty),
      fsrsDue: Value(s.due),
      fsrsLastReview: Value(s.lastReview),
      fsrsUpdatedAt: Value(at),
      updatedAt: Value(at),
    ));
  }

  /// Stores [next] (one of `outcomes(card.srs, now)`) and logs the answer.
  Future<GradedCard> grade(VocabItem card, Grade grade, SrsState next) async {
    final now = next.lastReview!;
    final logId = 'rev-${now.microsecondsSinceEpoch}-${card.id}';
    await _db.transaction(() async {
      await _setReview(card.id, next, now);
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
      await _setReview(g.before.id, g.before.srs, now);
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
    DateTime? now,
  }) async {
    now ??= DateTime.now();
    String? blank(String? s) =>
        s == null || s.trim().isEmpty ? null : s.trim();
    if (existing != null) {
      final at = _after(await byId(existing.id), now);
      await (_db.update(_db.vocabItems)
            ..where((v) => v.id.equals(existing.id)))
          .write(VocabItemsCompanion(
        et: Value(et.trim()),
        en: Value(en.trim()),
        exampleEt: Value(blank(exampleEt)),
        exampleEn: Value(blank(exampleEn)),
        editedAt: Value(at),
        updatedAt: Value(at),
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
          editedAt: Value(now),
          updatedAt: Value(now),
        ));
  }

  /// The card for a word, if there is one: the learner's own before Rada's.
  static VocabItem? cardFor(String word, List<VocabItem> cards) {
    final w = word.trim().toLowerCase();
    if (w.isEmpty) return null;
    return cards
        .where((c) => !c.isCorrection && c.et.trim().toLowerCase() == w)
        .firstOrNull;
  }

  /// Offers one of Rada's words before all other new ones.
  Future<void> learnNext(VocabItem card, {DateTime? now}) async {
    final at = _after(await byId(card.id), now ?? DateTime.now());
    await (_db.update(_db.vocabItems)..where((v) => v.id.equals(card.id)))
        .write(VocabItemsCompanion(
            source: const Value(nextSource),
            editedAt: Value(at),
            updatedAt: Value(at)));
  }

  Future<void> setDeleted(VocabItem card, bool deleted, {DateTime? now}) async {
    final at = _after(await byId(card.id), now ?? DateTime.now());
    await (_db.update(_db.vocabItems)..where((v) => v.id.equals(card.id)))
        .write(VocabItemsCompanion(
            deleted: Value(deleted),
            editedAt: Value(at),
            updatedAt: Value(at)));
  }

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
    final removed = await byId(correctionId(c));
    if (removed != null && !removed.deleted) return;
    final now = _after(removed, DateTime.now());
    await _db.into(_db.vocabItems).insert(
          VocabItemsCompanion.insert(
            id: correctionId(c),
            et: c.corrected,
            en: c.reason,
            prompt: Value(c.original),
            source: Value(verified ? 'correction' : 'correction-local'),
            createdAt: Value(now),
            editedAt: Value(now),
            // Starts afresh; a first card must not outdo reviews elsewhere.
            fsrsUpdatedAt: Value(removed == null ? null : now),
            updatedAt: Value(now),
          ),
          mode: InsertMode.insertOrReplace,
        );
  }
}
