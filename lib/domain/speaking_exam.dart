/// The B1 speaking exam as data: tasks, the record of one attempt, and the
/// prompts for the other candidate and the feedback (spec §6.4).
///
/// Format and times: https://harno.ee/eesti-keele-tasemeeksamid
library;

import 'dart:convert';
import 'dart:math';

/// Upper ends of the official 6–7 and 4–5 minutes.
const task1Limit = Duration(minutes: 7);
const task2Limit = Duration(minutes: 5);

/// Once time is up you may finish your sentence, then the exam moves on.
const graceTime = Duration(seconds: 10);

/// The examiner asks 4–5 questions, and each card ends after 4–5 as well.
const questionsPerRound = 5;

class SpeakingTopic {
  final String id, title, en, situation;
  final List<String> questions, ideas;
  SpeakingTopic.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        title = j['title'] as String,
        en = j['en'] as String,
        situation = j['situation'] as String,
        questions = (j['questions'] as List).cast(),
        ideas = (j['ideas'] as List).cast();
}

/// One line of a role-play card: what the caller sees ([cue]), a full
/// question, a full answer, and what the employee sees ([info]).
class CardItem {
  final String cue, question, answer, info;
  CardItem.fromJson(Map<String, dynamic> j)
      : cue = j['cue'] as String,
        question = j['q'] as String,
        answer = j['a'] as String,
        info = j['info'] as String;
}

class RoleCard {
  final String id, title, call, work, greeting;
  final List<CardItem> items;
  RoleCard.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        title = j['title'] as String,
        call = j['call'] as String,
        work = j['work'] as String,
        greeting = j['greeting'] as String,
        items = [
          for (final i in j['items'] as List)
            CardItem.fromJson(i as Map<String, dynamic>)
        ];
}

class SpeakingBank {
  final List<SpeakingTopic> topics;
  final List<RoleCard> cards;
  SpeakingBank(this.topics, this.cards);

  factory SpeakingBank.parse(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    return SpeakingBank([
      for (final t in j['topics'] as List)
        SpeakingTopic.fromJson(t as Map<String, dynamic>)
    ], [
      for (final c in j['cards'] as List)
        RoleCard.fromJson(c as Map<String, dynamic>)
    ]);
  }
}

/// The tasks of one attempt.
class ExamPaper {
  final SpeakingTopic topic;
  final List<String> questions;

  /// You ask from [askCard] and answer from [answerCard].
  final RoleCard askCard, answerCard;
  ExamPaper(this.topic, this.questions, this.askCard, this.answerCard);

  /// Draws at random, but not what came up last time ([avoid] holds ids).
  factory ExamPaper.draw(SpeakingBank bank, Random random,
      {Set<String> avoid = const {}}) {
    final topics = bank.topics.where((t) => !avoid.contains(t.id)).toList();
    final cards = bank.cards.where((c) => !avoid.contains(c.id)).toList()
      ..shuffle(random);
    final topic = topics[random.nextInt(topics.length)];
    final picked = (List.generate(topic.questions.length, (i) => i)
          ..shuffle(random))
        .take(questionsPerRound)
        .toList()
      ..sort();
    return ExamPaper(
        topic, [for (final i in picked) topic.questions[i]], cards[0], cards[1]);
  }

  /// The paper of an exam that was cut off, or null if it was not, or if this
  /// Rada does not have its tasks.
  static ExamPaper? of(SpeakingBank bank, ExamRecord r) {
    final rest = r.rest;
    if (rest == null || r.taskIds.length != 3 || r.mine.isEmpty) return null;
    final topic = bank.topics.where((t) => t.id == r.taskIds[0]).firstOrNull;
    RoleCard? card(int i) =>
        bank.cards.where((c) => c.id == r.taskIds[i]).firstOrNull;
    final ask = card(1), answer = card(2);
    return topic == null || ask == null || answer == null
        ? null
        : ExamPaper(topic, rest.questions, ask, answer);
  }
}

enum ExamPart { warmup, questions, discussion, ask, answer }

enum ExamVoice { examiner, partner, you }

/// Something said. For your own turns [text] stays null when there is only a
/// recording, and is empty when you said nothing.
class ExamTurn {
  final ExamPart part;
  final ExamVoice who;
  String? text;

  /// File name of your recording; recordings never leave the device.
  final String? audio;
  final int seconds;

  ExamTurn(this.part, this.who, {this.text, this.audio, this.seconds = 0});

  Map<String, Object?> toJson() => {
        'part': part.name,
        'who': who.name,
        'text': text,
        if (audio != null) 'audio': audio,
        if (seconds > 0) 'seconds': seconds,
      };

  factory ExamTurn.fromJson(Map<String, dynamic> j) => ExamTurn(
        ExamPart.values.byName(j['part'] as String),
        ExamVoice.values.byName(j['who'] as String),
        text: j['text'] as String?,
        audio: j['audio'] as String?,
        seconds: j['seconds'] as int? ?? 0,
      );
}

/// What it takes to go on with an exam that was cut off.
class ExamRest {
  final List<String> questions;

  /// The discussion of task 1 is over, although task 2 has no answer yet.
  final bool discussed;

  /// How long the learner had been at it; logged once the exam is over.
  final int spentSeconds;
  const ExamRest(this.questions,
      {this.discussed = false, this.spentSeconds = 0});

  Map<String, Object> toJson() => {
        'questions': questions,
        'discussed': discussed,
        'spent_s': spentSeconds,
      };

  factory ExamRest.fromJson(Map<String, dynamic> j) => ExamRest(
      (j['questions'] as List).cast(),
      discussed: j['discussed'] as bool,
      spentSeconds: j['spent_s'] as int);
}

/// One attempt, as stored in `practice_sessions.payload_json`.
class ExamRecord {
  final String id;
  final DateTime startedAt;
  final List<String> taskIds;
  final String title;
  final bool typed;

  /// Whether the other candidate could react to you in the discussion.
  final bool dialogue;
  final int task1Seconds, task2Seconds;
  final List<ExamTurn> turns;
  String? feedback;
  String? backend;

  /// Null once the exam is over, whether finished or stopped early.
  ExamRest? rest;

  ExamRecord({
    required this.id,
    required this.startedAt,
    required this.taskIds,
    required this.title,
    required this.typed,
    required this.dialogue,
    required this.task1Seconds,
    required this.task2Seconds,
    required this.turns,
    this.feedback,
    this.backend,
    this.rest,
  });

  Iterable<ExamTurn> get mine => turns.where((t) => t.who == ExamVoice.you);

  /// Went all the way to the last part.
  bool get complete =>
      rest == null && mine.any((t) => t.part == ExamPart.answer);

  /// Feedback needs words, not just recordings.
  bool get hasText => mine.any((t) => (t.text ?? '').isNotEmpty);

  String toPayload() => jsonEncode({
        'tasks': taskIds,
        'title': title,
        'typed': typed,
        'dialogue': dialogue,
        'task1_s': task1Seconds,
        'task2_s': task2Seconds,
        'turns': [for (final t in turns) t.toJson()],
        if (feedback != null) 'feedback': feedback,
        if (rest != null) 'rest': rest!.toJson(),
      });

  factory ExamRecord.fromPayload(
      String id, DateTime startedAt, String? backend, String payload) {
    final j = jsonDecode(payload) as Map<String, dynamic>;
    return ExamRecord(
      id: id,
      startedAt: startedAt,
      backend: backend,
      taskIds: (j['tasks'] as List).cast(),
      title: j['title'] as String,
      typed: j['typed'] as bool,
      dialogue: j['dialogue'] as bool? ?? true,
      task1Seconds: j['task1_s'] as int,
      task2Seconds: j['task2_s'] as int,
      turns: [
        for (final t in j['turns'] as List)
          ExamTurn.fromJson(t as Map<String, dynamic>)
      ],
      feedback: j['feedback'] as String?,
      rest: switch (j['rest']) {
        final Map<String, dynamic> rest => ExamRest.fromJson(rest),
        _ => null,
      },
    );
  }
}

// ---- prompts -----------------------------------------------------------------

String discussionPrompt(SpeakingTopic topic, Duration left) => '''
You play the second candidate in the Estonian B1 speaking exam. You and the
other candidate must reach an agreement about this situation:
${topic.situation}
Rules:
- Speak only Estonian, simple and natural, A2–B1 level, 1-2 short sentences.
- React to what they said, then add an idea or ask what they think.
- Do not correct them, do not teach, and do not decide everything for them.
- If you cannot understand them, say so politely, as a person would.
- About ${left.inSeconds} seconds remain.${left.inSeconds < 75 ? ' Help to settle the final decision now.' : ''}
Reply with the spoken words only.
''';

String employeePrompt(RoleCard card) => '''
You play an employee answering the phone in the Estonian B1 speaking exam
(${card.title}). The caller asks for information. Your card:
${[for (final i in card.items) '- ${i.cue} ${i.answer}'].join('\n')}
Rules:
- Speak only Estonian, one short sentence. Say numbers as words.
- Answer only what was asked, using only facts from the card. If the card does
  not say, answer that you unfortunately do not know.
- If you cannot understand the question, politely ask them to repeat it.
- Do not correct the caller.
Reply with the spoken words only.
''';

const feedbackSystem = '''
You review one practice run of the Estonian B1 speaking exam for an English
speaker. You get a transcript, not the sound.
Rules:
- Do NOT give a score, points, percentage, grade or pass/fail prediction.
- Judge only what the candidate (YOU) said. Speech recognition may have changed
  words: if an error looks like a recognition mistake, leave it out.
- Say nothing about pronunciation; you cannot hear it.
Answer in English, at most 350 words, with exactly these headings:
TASK 1: were the questions answered with some detail, and was a decision reached?
TASK 2: were clear questions asked, and was the card information passed on?
VOCABULARY: 1-2 sentences
GRAMMAR: 1-2 sentences
FLUENCY: 1-2 sentences, from answer length and speaking time only
NEXT TIME: the one thing to practise first
CORRECTIONS: at most 10 of the most useful, one per line, exactly like this:
original → corrected (short reason)
''';

const _partTitles = {
  ExamPart.warmup: 'WARM-UP',
  ExamPart.questions: 'TASK 1, questions',
  ExamPart.discussion: 'TASK 1, reaching an agreement',
  ExamPart.ask: 'TASK 2, the candidate asks',
  ExamPart.answer: 'TASK 2, the candidate answers',
};

String transcriptForFeedback(ExamRecord r) {
  final out = StringBuffer();
  if (r.typed) out.writeln('Answers were typed: write "typed" under FLUENCY.');
  bool reached(ExamPart p) => r.turns.any((t) => t.part == p);
  if (!reached(ExamPart.answer)) {
    out.writeln('The exam was stopped early. Judge only what was reached, and '
        'write "not reached" for the rest.');
  }
  if (!r.dialogue && reached(ExamPart.discussion)) {
    out.writeln('There was no partner to react in the discussion: the '
        'candidate planned alone, so do not expect an agreement.');
  }
  ExamPart? part;
  for (final t in r.turns) {
    if (t.part != part) out.writeln('\n## ${_partTitles[part = t.part]}');
    final text = t.text ?? '';
    out.writeln(switch (t.who) {
      ExamVoice.you when t.text == null => 'YOU: (not transcribed)',
      ExamVoice.you when text.isEmpty => 'YOU: (no answer)',
      ExamVoice.you when !r.typed => 'YOU (${t.seconds} s): $text',
      ExamVoice.you => 'YOU: $text',
      ExamVoice.examiner => 'Examiner: $text',
      ExamVoice.partner => 'Partner: $text',
    });
  }
  return out.toString();
}

/// Models sometimes add a score anyway. The app shows none, because the
/// official split of points is not published.
String withoutScore(String feedback) => feedback
    .split('\n')
    .where((line) => !RegExp(
            r'^\W*(overall |total |estimated )?(score|points|grade|total|result)\b.*\d',
            caseSensitive: false)
        .hasMatch(line))
    .join('\n')
    .trim();
