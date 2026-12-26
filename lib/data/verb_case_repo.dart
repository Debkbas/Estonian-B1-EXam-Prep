import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../domain/verb_cases.dart';
import '../domain/word_forms.dart';
import 'db.dart';
import 'repo.dart';
import 'vocab_repo.dart';

typedef VerbCaseItem = ({VerbCase item, String en, FormsState? state});

/// Verbs and the form they ask for (rows of practice_sessions, one per verb).
class VerbCaseRepo {
  final Repo repo;
  final Future<String> Function(String asset) _load;
  VerbCaseRepo(this.repo, [Future<String> Function(String)? load])
      : _load = load ?? rootBundle.loadString;

  static const mode = 'verb_case';
  static const perSitting = 8;
  List<VerbCase>? _all;

  Future<List<VerbCase>> all() async =>
      _all ??= parseVerbCases(await _load('assets/seed/verbs.tsv'));

  /// Due ones first, then verbs the learner has already met in the deck.
  Future<List<VerbCaseItem>> today({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final states = <String, FormsState>{
      for (final p in await (repo.db.select(repo.db.practiceSessions)
            ..where((p) => p.mode.equals(mode) & p.deleted.equals(false)))
          .get())
        if (jsonDecode(p.payloadJson!)
            case {
              'verb': final String verb,
              'step': final int step,
              'due': final String due
            })
          verb: (step: step, due: DateTime.parse(due))
    };
    final byWord = {for (final v in await all()) v.deckWord: v};
    final due = <VerbCaseItem>[], fresh = <VerbCaseItem>[];
    final seen = <String>{};
    for (final c in await VocabRepo(repo).met()) {
      final v = byWord[c.et];
      if (v == null || !seen.add(c.et)) continue;
      final item = (item: v, en: v.en ?? c.en, state: states[v.verb]);
      if (item.state == null) {
        fresh.add(item);
      } else if (!item.state!.due.isAfter(at)) {
        due.add(item);
      }
    }
    due.sort((a, b) => a.state!.due.compareTo(b.state!.due));
    return [...due, ...fresh].take(perSitting).toList();
  }

  Future<void> answer(VerbCaseItem item, bool right, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final next = afterForms(item.state, right, at);
    final verb = item.item.verb;
    await repo.db.into(repo.db.practiceSessions).insert(
        PracticeSessionsCompanion.insert(
            id: 'verb-${verb.replaceAll(' ', '_')}',
            mode: mode,
            startedAt: at,
            payloadJson: Value(jsonEncode({
              'verb': verb,
              'step': next.step,
              'due': next.due.toIso8601String(),
            })),
            updatedAt: Value(at)),
        mode: InsertMode.insertOrReplace);
  }
}
