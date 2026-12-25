import 'package:drift/drift.dart';

import '../domain/drill_sentences.dart';
import '../domain/listening.dart';
import '../domain/missions.dart';
import '../domain/speaking_drill.dart';
import '../services/piper_voice.dart';
import 'db.dart';
import 'mistake_repo.dart';
import 'practice_repo.dart';
import 'repo.dart';

/// Sentences to read aloud and how each attempt went. Attempts are rows of
/// practice_sessions, so they sync.
class SpeakingRepo {
  final Repo repo;
  final PracticeRepo practice;
  SpeakingRepo(this.repo, [PracticeRepo? practice])
      : practice = practice ?? PracticeRepo(repo);

  static const mode = 'pronounce';

  /// Short enough to say in one breath, long enough to be recognised.
  static bool _speakable(String s, {int max = 12}) {
    final n = speechTokens(s).length;
    return n >= 2 && n <= max;
  }

  Future<List<SpeakItem>> items() async {
    final missions = await practice.missions();
    final next = nextMission(missions);
    return [
      for (final m in await MistakeRepo(repo).all())
        if (_speakable(m.correction.corrected, max: 14))
          SpeakItem(m.correction.corrected, null, SpeakSource.mistake,
              verified: m.verified),
      for (final m in [if (next != null) next, ...missions])
        for (final p in m.mission.phrases)
          if (_speakable(p.et)) SpeakItem(p.et, p.en, SpeakSource.mission),
      // Only what has been answered: reading a text aloud gives it away.
      for (final e in await practice.exercises(Skill.listening))
        if (e.given != null)
          for (final line in e.task.lines)
            for (final s in PiperTts.sentences(line.text))
              if (_speakable(s)) SpeakItem(s, null, SpeakSource.listening),
      for (final (et, en) in drillSentences)
        SpeakItem(et, en, SpeakSource.basics),
    ];
  }

  /// Oldest first.
  Future<List<SpeakAttempt>> attempts() async {
    final rows = await (repo.db.select(repo.db.practiceSessions)
          ..where((p) => p.mode.equals(mode) & p.deleted.equals(false))
          ..orderBy([
            (p) => OrderingTerm.asc(p.startedAt),
            (p) => OrderingTerm.asc(p.id),
          ]))
        .get();
    return [
      for (final p in rows) SpeakAttempt.decode(p.startedAt, p.payloadJson!)
    ];
  }

  Future<void> save(SpeakAttempt a, {int minutes = 0}) async {
    await repo.db.into(repo.db.practiceSessions).insert(
        PracticeSessionsCompanion.insert(
            id: 'speak-${a.at.microsecondsSinceEpoch}',
            mode: mode,
            startedAt: a.at,
            payloadJson: Value(a.encode()),
            createdAt: Value(a.at),
            updatedAt: Value(a.at)));
    await repo.logActivity(minutes, 'speech',
        always: true, detail: {'mode': 'pronounce', 'score': a.score});
  }
}
