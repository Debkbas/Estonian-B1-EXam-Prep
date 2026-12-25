import 'dart:convert';

import '../domain/dates.dart';
import '../domain/mistakes.dart';
import '../domain/progress.dart';
import '../domain/readiness.dart';
import '../domain/srs.dart';
import 'mistake_repo.dart';
import 'repo.dart';
import 'speaking_repo.dart';
import 'vocab_repo.dart';

/// Reads what the other parts of Rada have logged; stores nothing.
class ProgressRepo {
  final Repo repo;
  ProgressRepo(this.repo);

  Future<ProgressData> load() async {
    final db = repo.db;
    final log = await (db.select(db.activityLog)
          ..where((a) => a.deleted.equals(false)))
        .get();

    final cards = {for (final v in await VocabRepo(repo).all()) v.id: v};
    final reviews = <String, List<({DateTime at, Grade? grade})>>{};
    for (final r in await (db.select(db.reviewLog)
          ..where((r) => r.deleted.equals(false)))
        .get()) {
      final grade = Grade.values.asNameMap()[r.rating];
      if (grade == null && r.rating != claimRating ||
          !cards.containsKey(r.vocabItemId)) {
        continue;
      }
      (reviews[r.vocabItemId] ??= []).add((at: r.reviewedAt, grade: grade));
    }

    final spoken = <({DateTime at, double score})>[];
    for (final a in log) {
      if (a.kind != 'speech' || a.detailJson == null) continue;
      final d = jsonDecode(a.detailJson!) as Map;
      if (d['mode'] != SpeakingRepo.mode || d['score'] is! num) continue;
      spoken.add((at: storedDay(a.date), score: (d['score'] as num).toDouble()));
    }

    final fixed = <DateTime>[];
    var underway = 0, open = 0;
    for (final m in await MistakeRepo(repo).all()) {
      // One that is also a card is practised in the word deck instead.
      final card =
          m.inDeck ? cards[m.id.replaceFirst('mistake-', 'v-fix-')] : null;
      if (m.learned) {
        fixed.add(addDays(m.due, -drillSteps.last));
      } else if (card != null && VocabRepo.isMastered(card)) {
        fixed.add(card.fsrsLastReview ?? card.updatedAt);
      } else if (m.step > 0 || (card != null && !card.srs.isNew)) {
        underway++;
      } else {
        open++;
      }
    }

    return ProgressData(
      mocks: [
        for (final m in (await repo.mockHistory()).reversed)
          if (m.totalPct != null)
            (
              at: m.startedAt,
              section: (jsonDecode(m.sectionsJson) as Map)['section'] as String,
              pct: m.totalPct!
            )
      ],
      spoken: spoken,
      words: knownHistory(reviews, masteredStabilityDays),
      wordsKnown: cards.values.where(VocabRepo.isMastered).length,
      minutes: [
        for (final a in log)
          (at: storedDay(a.date), kind: a.kind, minutes: a.minutes)
      ],
      fixed: fixed..sort(),
      mistakesUnderway: underway,
      mistakesOpen: open,
    );
  }
}
