import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/corrections.dart';
import '../domain/mistakes.dart';
import 'db.dart';
import 'repo.dart';
import 'seed_loader.dart' show seedTimestamp;
import 'vocab_repo.dart';

/// Every correction Rada has shown, kept as rows of practice_sessions so that
/// they sync without new tables.
class MistakeRepo {
  final Repo repo;
  MistakeRepo(this.repo);

  RadaDb get _db => repo.db;
  static const mode = 'mistake';

  /// Setting: older texts have been searched. Cleared when more of them arrive
  /// by sync or import.
  static const historyRead = 'mistakes_from_history';

  /// The same mistake in the same sentence is one row, however often the text
  /// is checked. One that was dismissed stays dismissed.
  Future<void> collect(List<Correction> found,
      {required String source, required bool verified, DateTime? at}) async {
    final now = at ?? DateTime.now();
    for (final c in found) {
      if (sort(c) == null) continue;
      await _db.into(_db.practiceSessions).insert(
            PracticeSessionsCompanion.insert(
              id: _id(VocabRepo.correctionId(c)),
              mode: mode,
              startedAt: now,
              payloadJson: Value(
                  Mistake.encode(c, source: source, verified: verified)),
              createdAt: Value(now),
              // Answers and removals from the other device are always newer.
              updatedAt: Value(seedTimestamp),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  static String _id(String card) => card.replaceFirst('v-fix-', 'mistake-');

  /// Newest first.
  Future<List<Mistake>> all() async {
    await _fromHistory();
    final cards = {
      for (final v in await (_db.select(_db.vocabItems)
            ..where((v) => v.prompt.isNotNull() & v.deleted.equals(false)))
          .get())
        _id(v.id)
    };
    final rows = await (_db.select(_db.practiceSessions)
          ..where((p) => p.mode.equals(mode) & p.deleted.equals(false))
          ..orderBy([(p) => OrderingTerm.desc(p.startedAt)]))
        .get();
    return [
      for (final p in rows)
        Mistake.decode(p.id, p.startedAt, p.payloadJson!,
            inDeck: cards.contains(p.id))
    ].nonNulls.toList();
  }

  Future<void> answer(Mistake m, bool right, {DateTime? now}) {
    final at = now ?? DateTime.now();
    return (_db.update(_db.practiceSessions)..where((p) => p.id.equals(m.id)))
        .write(PracticeSessionsCompanion(
            payloadJson: Value(m.answered(right, at)), updatedAt: Value(at)));
  }

  Future<void> setDismissed(Mistake m, bool dismissed) =>
      (_db.update(_db.practiceSessions)..where((p) => p.id.equals(m.id))).write(
          PracticeSessionsCompanion(
              deleted: Value(dismissed), updatedAt: Value(DateTime.now())));

  /// Letters, exams and cards from before Rada kept mistakes. Once per device,
  /// and harmless to repeat.
  Future<void> _fromHistory() async {
    if (await repo.getSetting(historyRead) == '1') return;
    final letters = await (_db.select(_db.practiceSessions)
          ..where((p) => p.mode.equals('write') & p.deleted.equals(false)))
        .get();
    for (final p in letters) {
      final feedback =
          (jsonDecode(p.payloadJson ?? '{}') as Map)['feedback'] as String?;
      if (feedback == null) continue;
      await collect(
          p.llmBackend == 'tartu'
              ? _tartu(feedback)
              : parseCorrections(correctionsSection(feedback)),
          source: 'letter',
          verified: p.llmBackend == 'cloud',
          at: p.startedAt);
    }
    for (final e in await repo.speakingExams()) {
      if (e.feedback == null) continue;
      await collect(parseCorrections(correctionsSection(e.feedback!)),
          source: 'exam', verified: e.backend == 'cloud', at: e.startedAt);
    }
    for (final v in await (_db.select(_db.vocabItems)
          ..where((v) => v.prompt.isNotNull() & v.deleted.equals(false)))
        .get()) {
      await collect([Correction(v.prompt!, v.et, v.en)],
          source: 'talk',
          verified: v.source == 'correction',
          at: v.createdAt);
    }
    await repo.setSetting(historyRead, '1');
  }

  /// Saved as "before → after (word → word)", one per line.
  static List<Correction> _tartu(String feedback) => [
        for (final line in feedback.split('\n'))
          if (RegExp(r'^(.+?) → (.+) \((.+)\)$').firstMatch(line) case final m?)
            Correction(m.group(1)!, m.group(2)!, m.group(3)!)
      ];
}
