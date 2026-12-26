import 'dart:convert';
import 'dart:math' show max;

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';

import '../domain/catch_up.dart';
import '../domain/corrections.dart';
import '../domain/dates.dart';
import '../domain/official_words.dart';
import '../domain/srs.dart';
import '../domain/word_pace.dart';
import 'db.dart';
import 'repo.dart';
import 'seed_loader.dart' show commonWords;

const nextSource = 'next';

/// Like [nextSource], for a word that the quick check has asked about.
const learnSource = 'learn';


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

  /// Not asked about in the quick check yet.
  bool get isUnchecked => isWaiting && source != learnSource;

  /// One of Rada's words that has not come up yet and may not for months.
  bool get isWaiting => !isOwn && srs.isNew && !isNext;
}

class DeckStats {
  final int due; // today's, without [catchUp]'s later ones
  final int fresh; // new cards still offered today
  final int learned; // seen at least once
  final int mastered;

  /// Said to be known, and not checked yet.
  final int claimed;

  /// Words the quick check can still ask about.
  final int unchecked;

  /// Set while reviews from a break are spread over several days.
  final CatchUp? catchUp;

  /// Mastered words of the official list up to B1.
  final int official;
  final int reviewedToday;
  final WordsLeft left;
  const DeckStats({
    required this.due,
    required this.fresh,
    required this.learned,
    required this.mastered,
    required this.claimed,
    required this.unchecked,
    required this.catchUp,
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

  /// Words reviewed at least once: a few hundred instead of the whole deck.
  Future<List<VocabItem>> met() => (_db.select(_db.vocabItems)
        ..where((v) => v.deleted.equals(false) & v.fsrsState.isNotValue('new'))
        ..orderBy([
          (v) => OrderingTerm.asc(v.chapterId),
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

  Set<String> _introducedToday(List<ReviewLogData> logs, DateTime now) {
    final first = <String, DateTime>{};
    final claimed = {
      for (final r in logs)
        if (r.rating == claimRating) r.vocabItemId
    };
    for (final r in logs) {
      if (claimed.contains(r.vocabItemId)) continue;
      final seen = first[r.vocabItemId];
      if (seen == null || r.reviewedAt.isBefore(seen)) {
        first[r.vocabItemId] = r.reviewedAt;
      }
    }
    final today = dayOf(now);
    return {
      for (final e in first.entries)
        if (!e.value.isBefore(today)) e.key
    };
  }

  /// Words answered on each day.
  Map<DateTime, Set<String>> _reviewed(List<ReviewLogData> logs) {
    final days = <DateTime, Set<String>>{};
    for (final r in logs) {
      if (r.rating == claimRating) continue;
      (days[dayOf(r.reviewedAt)] ??= {}).add(r.vocabItemId);
    }
    return days;
  }

  /// Splits [due] when far more has piled up than on a normal day. The count
  /// starts from this morning's pile, so it stays the same during the day.
  ({List<VocabItem> due, List<VocabItem> later, CatchUp? catchUp}) _portion(
      List<VocabItem> cards,
      List<VocabItem> due,
      List<ReviewLogData> logs,
      Set<String> introduced,
      int perDay,
      DateTime now) {
    final days = _reviewed(logs);
    final today = dayOf(now);
    final done = {...?days.remove(today)}..removeAll(introduced);
    final before = days.keys.where((d) => d.isBefore(today)).toList()..sort();
    final portion = dailyPortion(perDay: perDay, usual: [
      for (final d in before.reversed.take(10)) days[d]!.length
    ]);
    final settled = due
        .where((c) => c.srs.isKnown && !done.contains(c.id))
        .toList();
    if (!isPile(settled.length + done.length, portion)) {
      return (due: due, later: const [], catchUp: null);
    }
    final chance = {for (final c in settled) c.id: recall(c.srs, now)};
    settled.sort((a, b) => chance[a.id]!.compareTo(chance[b.id]!));
    final room = max(0, portion - done.length);
    final later = settled.skip(room).toList();
    final held = {for (final c in later) c.id};
    final coming = List.filled(maxCatchUpDays, 0);
    for (final c in cards) {
      if (c.fsrsDue == null || held.contains(c.id)) continue;
      final day = daysBetween(now, c.fsrsDue!);
      if (day >= 1 && day <= coming.length) coming[day - 1]++;
    }
    return (
      due: [
        // In the middle of being learned: these come back within minutes.
        ...due.where((c) => !c.srs.isKnown || done.contains(c.id)),
        ...settled.take(room),
      ],
      later: later,
      catchUp: CatchUp(
          later: later.length,
          portion: portion,
          days: daysToCatchUp(later.length, portion, coming)),
    );
  }

  Future<
      ({
        List<VocabItem> due,
        List<VocabItem> later,
        List<VocabItem> fresh,
        WordsLeft left,
        CatchUp? catchUp
      })> _pick(
      List<VocabItem> cards, List<ReviewLogData> logs, DateTime now) async {
    final perDay = await newPerDay();
    final introduced = _introducedToday(logs, now);
    final part = _portion(
        cards,
        cards.where((c) => isDue(c.srs, now)).toList()
          ..sort((a, b) => a.fsrsDue!.compareTo(b.fsrsDue!)),
        logs,
        introduced,
        perDay,
        now);
    final open = await _openChapters();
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
    // New words would only add to the pile.
    final today =
        part.catchUp != null ? 0 : max(0, perDay - introduced.length);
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
    return (
      due: part.due,
      later: part.later,
      fresh: fresh,
      left: left,
      catchUp: part.catchUp
    );
  }

  /// Today's cards: the ones due, then a limited number of new ones. After a
  /// break, [everything] adds the reviews meant for the next days.
  Future<List<VocabItem>> session(
      {DateTime? now, bool everything = false}) async {
    final p = await _pick(await all(), await _logs(), now ?? DateTime.now());
    return [...p.due, if (everything) ...p.later, ...p.fresh];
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
      claimed: cards.where((c) => c.srs.isClaimed).length,
      unchecked: cards.where((c) => c.isUnchecked).length,
      catchUp: p.catchUp,
      official: {
        for (final c in cards)
          if (isMastered(c) && !c.isCorrection && OfficialWords.list.contains(c.et))
            c.et.trim().toLowerCase()
      }.length,
      reviewedToday: logs
          .where((r) =>
              r.rating != claimRating && !r.reviewedAt.isBefore(today))
          .length,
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
  Future<GradedCard> grade(VocabItem card, Grade grade, SrsState next) =>
      _answer(card, grade.name, next);

  /// The learner knows this new word already: it takes no place among the
  /// day's new ones and comes back once, weeks later, to be checked.
  Future<GradedCard> claim(VocabItem card, {DateTime? now}) async {
    now ??= DateTime.now();
    final planned = await (_db.select(_db.vocabItems)
          ..where((v) =>
              v.deleted.equals(false) &
              v.fsrsState.equals('review') &
              v.fsrsDue.isBiggerThanValue(now!)))
        .get();
    final day = checkDay([
      for (final c in planned)
        if (c.srs.isClaimed) c.fsrsDue!
    ], now);
    return _answer(card, claimRating, SrsState.claimed(now, day));
  }

  /// Takes back [claim], at any time before the check.
  Future<void> learnAfterAll(VocabItem card, {DateTime? now}) async {
    final at = _after(await byId(card.id), now ?? DateTime.now());
    await _db.transaction(() async {
      await _setReview(card.id, const SrsState(), at);
      await (_db.update(_db.reviewLog)
            ..where((r) =>
                r.vocabItemId.equals(card.id) & r.rating.equals(claimRating)))
          .write(ReviewLogCompanion(
              deleted: const Value(true), updatedAt: Value(at)));
      if (!card.isOwn) await learnNext(card, now: at);
    });
  }

  Future<GradedCard> _answer(
      VocabItem card, String rating, SrsState next) async {
    final now = next.lastReview!;
    final logId = 'rev-${now.microsecondsSinceEpoch}-${card.id}';
    await _db.transaction(() async {
      await _setReview(card.id, next, now);
      await _db.into(_db.reviewLog).insert(ReviewLogCompanion.insert(
            id: logId,
            vocabItemId: card.id,
            reviewedAt: now,
            rating: rating,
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

  /// The words of the quick check, in the order in which they would come up.
  Future<List<VocabItem>> unchecked() async =>
      [for (final c in await all()) if (c.isUnchecked) c];

  /// Offers one of Rada's words before all other new ones.
  Future<void> learnNext(VocabItem card, {DateTime? now}) =>
      mark(card, nextSource, now: now);

  /// [source] says how the learner wants a word of Rada's to come up.
  Future<void> mark(VocabItem card, String? source, {DateTime? now}) async {
    final at = _after(await byId(card.id), now ?? DateTime.now());
    await (_db.update(_db.vocabItems)..where((v) => v.id.equals(card.id)))
        .write(VocabItemsCompanion(
            source: Value(source),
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
