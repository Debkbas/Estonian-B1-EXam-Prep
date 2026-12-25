import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../domain/word_forms.dart';
import 'db.dart';
import 'repo.dart';
import 'vocab_repo.dart';

typedef FormsItem = ({WordForms forms, String en, FormsState? state});

/// Word forms, and how well the learner knows them (rows of
/// practice_sessions, one per word).
class FormsRepo {
  final Repo repo;
  final Future<String> Function(String asset) _load;
  FormsRepo(this.repo, [Future<String> Function(String)? load])
      : _load = load ?? rootBundle.loadString;

  static const mode = 'forms';
  static const perSitting = 8;
  Map<String, WordForms>? _all;

  Future<Map<String, WordForms>> all() async =>
      _all ??= parseForms(await _load('assets/seed/forms.tsv'));

  Future<Map<String, FormsState>> _states() async => {
        for (final p in await (repo.db.select(repo.db.practiceSessions)
              ..where((p) => p.mode.equals(mode) & p.deleted.equals(false)))
            .get())
          if (jsonDecode(p.payloadJson!)
              case {
                'word': final String word,
                'step': final int step,
                'due': final String due
              })
            word: (step: step, due: DateTime.parse(due))
      };

  /// Forms to practise now: due ones first, then words the learner has
  /// already met in the deck.
  Future<List<FormsItem>> today({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final forms = await all();
    final states = await _states();
    final due = <FormsItem>[], fresh = <FormsItem>[];
    final seen = <String>{};
    for (final c in await VocabRepo(repo).all()) {
      final f = forms[c.et];
      if (f == null || c.srs.isNew || !seen.add(c.et)) continue;
      final item = (forms: f, en: c.en, state: states[c.et]);
      if (item.state == null) {
        fresh.add(item);
      } else if (!item.state!.due.isAfter(at)) {
        due.add(item);
      }
    }
    due.sort((a, b) => a.state!.due.compareTo(b.state!.due));
    return [...due, ...fresh].take(perSitting).toList();
  }

  Future<void> answer(FormsItem item, bool right, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final next = afterForms(item.state, right, at);
    final word = item.forms.word;
    await repo.db.into(repo.db.practiceSessions).insert(
        PracticeSessionsCompanion.insert(
            id: 'forms-${word.replaceAll(' ', '_')}',
            mode: mode,
            startedAt: at,
            payloadJson: Value(jsonEncode({
              'word': word,
              'step': next.step,
              'due': next.due.toIso8601String(),
            })),
            updatedAt: Value(at)),
        mode: InsertMode.insertOrReplace);
  }
}
