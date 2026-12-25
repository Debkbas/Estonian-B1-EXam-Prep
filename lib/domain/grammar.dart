/// Turns the grammar service's word-level fixes into whole sentences, which
/// is what a review card needs.
library;

import 'corrections.dart';

/// [start] and [end] are UTF-16 offsets into the checked text.
typedef GrammarFix = ({int start, int end, String replacement});

/// The service counts an emoji as one character; Dart counts it as two.
List<GrammarFix> parseFixes(String text, List<dynamic> corrections) {
  final offsets = <int>[];
  var at = 0;
  for (final rune in text.runes) {
    offsets.add(at);
    at += rune > 0xFFFF ? 2 : 1;
  }
  offsets.add(at);
  final fixes = <GrammarFix>[];
  for (final c in corrections.cast<Map<String, dynamic>>()) {
    final span = c['span'] as Map<String, dynamic>;
    final replacements = c['replacements'] as List? ?? const [];
    final start = span['start'] as int, end = span['end'] as int;
    if (replacements.isEmpty || start < 0 || end < start) continue;
    if (end >= offsets.length) continue;
    // A missing value means: leave the word out.
    final value = (replacements.first as Map)['value'] as String? ?? '';
    fixes.add((start: offsets[start], end: offsets[end], replacement: value));
  }
  fixes.sort((a, b) => a.start.compareTo(b.start));
  return fixes;
}

final _sentence = RegExp(r'[^.!?\n]+[.!?]*');

List<Correction> correctionsFrom(String text, List<GrammarFix> fixes) {
  final ranges = [
    for (final m in _sentence.allMatches(text))
      if (m.group(0)!.trim().isNotEmpty) (start: m.start, end: m.end)
  ];
  final result = <Correction>[];
  var i = 0;
  while (i < fixes.length) {
    var start = fixes[i].start, end = fixes[i].end;
    // Something to add has no length: it belongs to the sentence it touches.
    final add = start == end;
    for (final r in ranges) {
      if (add
          ? r.start <= end && r.end >= start
          : r.start < fixes[i].end && r.end > fixes[i].start) {
        if (r.start < start) start = r.start;
        if (r.end > end) end = r.end;
      }
    }
    final out = StringBuffer();
    final reasons = <String>[];
    var at = start;
    final first = i;
    for (;
        i < fixes.length &&
            (i == first ||
                fixes[i].start < end ||
                fixes[i].start == end && fixes[i].end == end);
        i++) {
      final f = fixes[i];
      if (f.start < at) continue; // overlaps the one before
      out
        ..write(text.substring(at, f.start))
        ..write(f.replacement);
      reasons.add(
          '${text.substring(f.start, f.end)} → ${f.replacement.isEmpty ? '–' : f.replacement}');
      at = f.end;
      // A fix that joins two sentences brings the second one along.
      for (final r in ranges) {
        if (r.start < at && r.end > end) end = r.end;
      }
    }
    out.write(text.substring(at, end));
    String tidy(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
    final before = tidy(text.substring(start, end));
    final after = tidy(out.toString()).replaceAllMapped(
        RegExp(r' ([.,!?])'), (m) => m.group(1)!);
    if (before != after) {
      result.add(Correction(before, after, reasons.join(' · ')));
    }
  }
  return result;
}
