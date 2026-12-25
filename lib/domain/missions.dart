/// Missions: rehearse something in Estonian, then do it for real.
library;

import 'dart:convert';

typedef Phrase = ({String et, String en});

class Mission {
  final String id, icon, title, en, act, role, opening;
  final List<Phrase> goals, phrases;

  Mission.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        icon = j['icon'] as String,
        title = j['title'] as String,
        en = j['en'] as String,
        act = j['do'] as String,
        role = j['role'] as String,
        opening = j['opening'] as String,
        goals = _phrases(j['goals'] as List),
        phrases = _phrases(j['phrases'] as List);

  /// Something of the learner's own, such as Thursday's parents' evening.
  Mission.own(this.id, String situation)
      : icon = 'own',
        title = situation,
        en = situation,
        act = '',
        role = 'the person the learner will talk to in this situation, which '
            'the learner describes like this: "$situation"',
        opening = '',
        goals = const [],
        phrases = const [];

  bool get isOwn => icon == 'own';

  static List<Phrase> _phrases(List l) => [
        for (final p in l) (et: p['et'] as String, en: p['en'] as String)
      ];

  /// For the rehearsal. Corrections come in the form the tutor uses too.
  String get system => '''
You play a role so that a learner of Estonian (B1, English native) can rehearse
a real situation. You are $role.
${goals.isEmpty ? '' : 'The learner wants to: ${goals.map((g) => g.en).join('; ')}.\n'}Rules:
- Stay in the role. Speak simple, natural Estonian at B1 level, 1-3 sentences.
- Behave as such a person really would: ask back, offer something, once let
  something not be available. End the talk naturally once everything is settled.
- Use "teie" unless the role calls for "sina".
- If the learner's Estonian contains errors, append a line "---" and after it
  list corrections, one per line, exactly like this:
  original → corrected (short reason in English)
  If there were no errors, append "--- ✓".
- Never explain or translate outside the corrections.
''';
}

List<Mission> parseMissions(String source) => [
      for (final m in (jsonDecode(source) as Map)['missions'] as List)
        Mission.fromJson(m as Map<String, dynamic>)
    ];

/// How it went for real.
enum Outcome { well, managed, english }

class MissionReport {
  final String id, missionId;
  final DateTime at;
  final Outcome outcome;
  final String note;
  const MissionReport(
      this.id, this.missionId, this.at, this.outcome, this.note);
}

/// A mission with what has happened so far.
class MissionState {
  final Mission mission;
  final bool rehearsed;

  /// Newest first.
  final List<MissionReport> reports;
  const MissionState(this.mission, this.rehearsed, this.reports);

  bool get done => reports.isNotEmpty;
}

/// The one to suggest: rehearsed but not done yet, else the next untried.
MissionState? nextMission(List<MissionState> all) =>
    all.where((m) => m.rehearsed && !m.done).firstOrNull ??
    all.where((m) => !m.done).firstOrNull;
