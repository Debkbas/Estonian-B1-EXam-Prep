/// Finding the word and the sentence under a finger.
library;

final _word = RegExp(r"[\p{L}\p{M}\d]+(?:[-'’][\p{L}\p{M}\d]+)*", unicode: true);

/// Null between words.
String? wordAt(String text, int offset) {
  for (final m in _word.allMatches(text)) {
    if (m.start > offset) return null;
    if (offset < m.end) return m.group(0);
  }
  return null;
}

/// The sentence around [offset], so that a long reply is not translated whole.
String sentenceAt(String text, int offset) {
  // A full stop inside a number, as in "15.30" or "7. märts", ends nothing.
  final ends = [
    for (final m in RegExp(r'(?<!\d)[.!?]+(?=\s|$)|[!?]+|\n').allMatches(text))
      m.end
  ];
  // A tap at the very end belongs to the last sentence.
  if (text.isNotEmpty && offset >= text.length) offset = text.length - 1;
  var start = 0;
  for (final end in [...ends, text.length]) {
    if (offset < end) return text.substring(start, end).trim();
    start = end;
  }
  return text.substring(start).trim();
}
