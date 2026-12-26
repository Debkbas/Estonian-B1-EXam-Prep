import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/dictation.dart';
import 'db.dart';
import 'repo.dart';
import 'vocab_repo.dart';

class DictationItem {
  final VocabItem card;
  final int step;

  /// The card's example sentence instead of the word.
  final bool sentence;

  /// Null: never heard here before.
  final DateTime? due;
  const DictationItem(this.card,
      {this.step = 0, required this.sentence, this.due});

  String get text => sentence ? card.exampleEt! : card.et;
  String get english => (sentence ? card.exampleEn : null) ?? card.en;
}

/// Words and sentences of the deck to write down by ear (rows of
/// practice_sessions, one per card).
class DictationRepo {
  final Repo repo;
  DictationRepo(this.repo);

  static const mode = 'dictation';
  static const perSitting = 8;
  static final _word = RegExp(r'^\p{L}[\p{L}-]*$', unicode: true);

  /// Due ones first, then words met in the deck, the latest first.
  Future<List<DictationItem>> today({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final states = <String, DictationState>{
      for (final p in await (repo.db.select(repo.db.practiceSessions)
            ..where((p) => p.mode.equals(mode) & p.deleted.equals(false)))
          .get())
        if (jsonDecode(p.payloadJson!)
            case {
              'card': final String card,
              'step': final int step,
              'due': final String due,
              'sentence': final bool sentence
            })
          card: (step: step, due: DateTime.parse(due), sentence: sentence)
    };
    final due = <DictationItem>[], fresh = <VocabItem>[];
    for (final c in await VocabRepo(repo).met()) {
      // An own card may hold a phrase or a whole text.
      if (c.isCorrection ||
          !_word.hasMatch(c.et) && !dictatable(c.et)) {
        continue;
      }
      final s = states[c.id];
      if (s == null) {
        fresh.add(c);
      } else if (!s.due.isAfter(at)) {
        due.add(DictationItem(c,
            step: s.step,
            due: s.due,
            sentence: s.sentence && dictatable(c.exampleEt)));
      }
    }
    due.sort((a, b) => a.due!.compareTo(b.due!));
    final long = DateTime(2000);
    fresh.sort((a, b) =>
        (b.fsrsLastReview ?? long).compareTo(a.fsrsLastReview ?? long));
    return [
      ...due,
      // Every third one is a sentence.
      for (final (i, c) in fresh.take(perSitting).indexed)
        DictationItem(c, sentence: i % 3 == 2 && dictatable(c.exampleEt)),
    ].take(perSitting).toList();
  }

  Future<void> answer(DictationItem item, bool right, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final next = afterDictation(item.step, item.sentence, right, at);
    await repo.db.into(repo.db.practiceSessions).insert(
        PracticeSessionsCompanion.insert(
            id: 'dict-${item.card.id}',
            mode: mode,
            startedAt: at,
            payloadJson: Value(jsonEncode({
              'card': item.card.id,
              'step': next.step,
              'due': next.due.toIso8601String(),
              'sentence': next.sentence,
            })),
            updatedAt: Value(at)),
        mode: InsertMode.insertOrReplace);
  }
}
