/// Reading exercises. They have the shape of listening exercises: a paragraph
/// is a line that nobody has to say.
library;

import 'dart:convert';
import 'dart:math';

import 'listening.dart';

const readingKinds = ['notice', 'email', 'advert', 'article'];

const readingSystem = '''
You write reading exercises for the Estonian B1 exam. Write correct, natural
Estonian at B1 level: everyday words, clear sentences, no rare words.
Answer with one JSON object and nothing else:
{"title": "2-4 words in Estonian",
 "paragraphs": ["...", "..."],
 "questions": [{"q": "...", "options": ["...", "...", "..."], "answer": 0}]}
Rules:
- 110 to 180 words in 3 to 6 paragraphs, in the form that the kind asks for. An
  email starts with a greeting and ends with a name, each a paragraph.
- Exactly 5 questions in Estonian, in the order of the text, each with 3 short
  options. answer is the index (0, 1 or 2) of the only right one.
- Every answer must be in the text, in other words where possible. The wrong
  options should be mentioned or plausible, but clearly wrong.
- Do not put an answer into the title.
''';

/// Throws a [FormatException] when the reply is no usable exercise.
ListenTask parseWrittenReading(
    String reply, String id, String kind, Random random) {
  final j = jsonObject(reply);
  final paragraphs = j['paragraphs'];
  if (paragraphs is! List || paragraphs.any((p) => p is! String)) {
    throw const FormatException('paragraphs');
  }
  return parseWritten(
      jsonEncode({
        ...j,
        'lines': [
          for (final p in paragraphs.cast<String>())
            if (p.trim().isNotEmpty) {'voice': 'f', 'text': p}
        ],
      }),
      id,
      kind,
      random,
      minLines: 2,
      minWords: 70);
}
