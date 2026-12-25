/// Listening exercises: built in, or written by the learner's own model.
/// Reading exercises share the questions and the checks (see reading.dart).
library;

import 'dart:convert';
import 'dart:math';

enum Skill { listening, reading }

class ListenLine {
  /// 'f', 'm', and 'f2', 'm2' for a second woman or man.
  final String voice;
  final String text;
  const ListenLine(this.voice, this.text);
}

class ListenQuestion {
  final String q;
  final List<String> options;
  final int answer;
  const ListenQuestion(this.q, this.options, this.answer);
}

class ListenTask {
  final String id, kind, title;
  final List<ListenLine> lines;
  final List<ListenQuestion> questions;
  const ListenTask(this.id, this.kind, this.title, this.lines, this.questions);

  factory ListenTask.fromJson(Map<String, dynamic> j) => ListenTask(
        j['id'] as String,
        j['kind'] as String,
        j['title'] as String,
        [
          for (final l in j['lines'] as List)
            ListenLine(l['voice'] as String, l['text'] as String)
        ],
        [
          for (final q in j['questions'] as List)
            ListenQuestion(q['q'] as String,
                (q['options'] as List).cast<String>(), q['answer'] as int)
        ],
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'lines': [
          for (final l in lines) {'voice': l.voice, 'text': l.text}
        ],
        'questions': [
          for (final q in questions)
            {'q': q.q, 'options': q.options, 'answer': q.answer}
        ],
      };

  /// Which speaker reads [line]. Exercises differ, so that the ear gets used
  /// to more than one woman and one man.
  String speaker(ListenLine line) {
    final swap = id.codeUnits.fold(0, (a, b) => a + b).isOdd;
    final second = line.voice.endsWith('2') != swap;
    return line.voice.startsWith('f')
        ? (second ? 'liivika' : 'mari')
        : (second ? 'kalev' : 'tambet');
  }
}

List<ListenTask> parseListening(String source) => [
      for (final t in (jsonDecode(source) as Map)['tasks'] as List)
        ListenTask.fromJson(t as Map<String, dynamic>)
    ];

/// One exercise and, once answered, the latest answers.
class ListenEntry {
  final ListenTask task;

  /// 'cloud' or 'local' for exercises a model wrote; null for built-in ones.
  final String? backend;
  final List<int?>? given;
  final DateTime? at;
  final Skill skill;
  const ListenEntry(this.task,
      {this.backend, this.given, this.at, this.skill = Skill.listening});

  int get right => given == null ? 0 : rightAnswers(task, given!);
}

int rightAnswers(ListenTask task, List<int?> given) => [
      for (final (i, q) in task.questions.indexed)
        if (i < given.length && given[i] == q.answer) q
    ].length;

// ---- written by a model --------------------------------------------------------

const listenTopics = [
  (en: 'home and neighbours', et: 'kodu ja naabrid'),
  (en: 'work and colleagues', et: 'töö ja kolleegid'),
  (en: 'health and the doctor', et: 'tervis ja arst'),
  (en: 'shopping and services', et: 'poed ja teenused'),
  (en: 'travel and transport', et: 'reisimine ja transport'),
  (en: 'free time and culture', et: 'vaba aeg ja kultuur'),
  (en: 'family and celebrations', et: 'pere ja tähtpäevad'),
  (en: 'learning and courses', et: 'õppimine ja kursused'),
  (en: 'food and cafés', et: 'toit ja kohvikud'),
  (en: 'nature and weather', et: 'loodus ja ilm'),
];

const listenKinds = ['dialogue', 'phone call', 'interview', 'announcement'];

const listenSystem = '''
You write listening exercises for the Estonian B1 exam. Write correct, natural
Estonian at B1 level: everyday words, mostly short sentences, spelled out
numbers and times (kell pool kuus, kakskümmend eurot), no abbreviations.
Answer with one JSON object and nothing else:
{"title": "2-4 words in Estonian",
 "lines": [{"voice": "f", "text": "..."}],
 "questions": [{"q": "...", "options": ["...", "...", "..."], "answer": 0}]}
Rules:
- voice: "f" woman, "m" man; "f2" or "m2" for a second person of the same sex.
- 100 to 170 words in all. A dialogue, phone call or interview has 8 to 12
  lines and two speakers; an announcement has 4 or 5 lines and one speaker.
- Exactly 5 questions in Estonian, in the order of the text, each with 3 short
  options. answer is the index (0, 1 or 2) of the only right one.
- Every answer must be said in the text, in other words where possible. The
  wrong options should be mentioned or plausible, but clearly wrong.
- Do not put the answer into the title.
''';

String listenRequest(String kind, String topic, List<String> earlier) => [
      'Kind: $kind',
      'Topic: $topic',
      if (earlier.isNotEmpty)
        'Already used, so write about something else: ${earlier.join('; ')}',
    ].join('\n');

Map<String, dynamic> jsonObject(String reply) {
  final start = reply.indexOf('{'), end = reply.lastIndexOf('}');
  if (start < 0 || end < start) throw const FormatException('no exercise');
  return jsonDecode(reply.substring(start, end + 1)) as Map<String, dynamic>;
}

/// Where a model gave no title.
const topicless = 'Harjutus';

/// Throws a [FormatException] when the reply is no usable exercise. The
/// options are mixed, since models like to put the right one first.
ListenTask parseWritten(String reply, String id, String kind, Random random,
    {int minLines = 3, int minWords = 50}) {
  Never bad(String why) => throw FormatException(why);
  final Map<String, dynamic> j;
  final List<ListenLine> lines;
  final questions = <ListenQuestion>[];
  try {
    j = jsonObject(reply);
    lines = [
      for (final l in j['lines'] as List)
        ListenLine(l['voice'] as String, (l['text'] as String).trim())
    ];
    for (final q in j['questions'] as List) {
      final options = [
        for (final o in q['options'] as List) (o as String).trim()
      ];
      final answer = q['answer'] as int;
      final text = (q['q'] as String).trim();
      if (text.isEmpty ||
          options.length != 3 ||
          options.any((o) => o.isEmpty) ||
          options.map((o) => o.toLowerCase()).toSet().length != 3 ||
          answer < 0 ||
          answer > 2) {
        continue;
      }
      final right = options[answer];
      options.shuffle(random);
      questions.add(ListenQuestion(text, options, options.indexOf(right)));
    }
  } on FormatException {
    rethrow;
  } catch (_) {
    bad('not an exercise');
  }
  if (lines.length < minLines ||
      lines.any((l) =>
          l.text.isEmpty || !const {'f', 'm', 'f2', 'm2'}.contains(l.voice))) {
    bad('lines');
  }
  final words = lines.fold(0, (n, l) => n + l.text.split(' ').length);
  if (words < minWords || words > 320) bad('$words words');
  if (questions.length < 3) bad('questions');
  final title = (j['title'] as String? ?? '').trim();
  return ListenTask(id, kind, title.isEmpty ? topicless : title, lines,
      questions.take(5).toList());
}

/// The same model answers the questions without the key. What it answers
/// differently is unclear or wrong, and is dropped.
const listenCheckSystem = '''
Answer the questions about the Estonian text. For each question give the index
of the option that the text supports (0, 1 or 2), or -1 if none or more than one
fits. Answer with one JSON object and nothing else: {"answers": [0, 2, ...]}
''';

String listenCheckRequest(ListenTask t) => [
      for (final l in t.lines) '${l.voice}: ${l.text}',
      '',
      for (final (i, q) in t.questions.indexed)
        '${i + 1}. ${q.q} ${[
          for (final (n, o) in q.options.indexed) '($n) $o'
        ].join(' ')}',
    ].join('\n');

ListenTask keepAgreed(ListenTask t, String reply) {
  final List<Object?> answers;
  try {
    answers = jsonObject(reply)['answers'] as List;
  } catch (_) {
    throw const FormatException('no answers');
  }
  final kept = [
    for (final (i, q) in t.questions.indexed)
      if (i < answers.length && answers[i] == q.answer) q
  ];
  if (kept.length < 3) throw const FormatException('unclear questions');
  return ListenTask(t.id, t.kind, t.title, t.lines, kept);
}
