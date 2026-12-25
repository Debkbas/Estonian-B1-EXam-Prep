/// Pulls "original → corrected (reason)" lines out of tutor feedback so they
/// can become review cards (spec §6.4).
library;

class Correction {
  final String original;
  final String corrected;
  final String reason;
  const Correction(this.original, this.corrected, this.reason);

  @override
  bool operator ==(Object other) =>
      other is Correction &&
      other.original == original &&
      other.corrected == corrected &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(original, corrected, reason);

  @override
  String toString() => '$original → $corrected ($reason)';
}

final _arrow = RegExp(r'\s*(?:→|⟶|➜|=>|->)\s*');
final _bullet = RegExp(r'^\s*(?:[-*•–]|\d+[.)])\s+');
final _reasonInBrackets = RegExp(r'^(.*?)\s*\((.+)\)\s*[.;]?\s*$');
final _reasonAfterDash = RegExp(r'^(.*?)\s+[–—-]\s+(.+)$');

String _clean(String s) => s
    .replaceAll(RegExp(r'\*\*|__|~~|`'), '')
    .trim()
    .replaceAll(RegExp(r'^["“”„«»‘’*]+|["“”„«»‘’*]+$'), '')
    .trim();

/// Lines without an arrow, or where nothing changed, are ignored: a missed
/// card is better than a wrong one.
List<Correction> parseCorrections(String text) {
  final found = <Correction>{};
  for (final raw in text.split('\n')) {
    final line = raw.replaceFirst(_bullet, '');
    final sides = line.split(_arrow);
    if (sides.length != 2) continue;

    var right = sides[1].replaceAll(RegExp(r'\*\*|__|~~|`'), '').trim();
    var reason = '';
    final m =
        _reasonInBrackets.firstMatch(right) ?? _reasonAfterDash.firstMatch(right);
    if (m != null) {
      right = m.group(1)!;
      reason = m.group(2)!.trim();
    }
    final original = _clean(sides[0]);
    final corrected = _clean(right);
    if (original.isEmpty || corrected.isEmpty || original == corrected) {
      continue;
    }
    found.add(Correction(original, corrected, reason));
  }
  return found.toList();
}

/// The tutor's chat reply puts corrections after a `---` line.
({String reply, String notes}) splitTutorReply(String content) {
  // Some models put "--- ✓" right behind the last sentence.
  final m = RegExp(r'^\s*-{3,}\s*|\s-{3,}\s*(?=✓)', multiLine: true)
      .firstMatch(content);
  if (m == null) return (reply: content.trim(), notes: '');
  return (
    reply: content.substring(0, m.start).trim(),
    notes: content.substring(m.end).trim(),
  );
}

/// Only the CORRECTIONS section of writing feedback.
String correctionsSection(String feedback) {
  final start = RegExp(r'CORRECTIONS\W*', caseSensitive: false)
      .firstMatch(feedback);
  if (start == null) return '';
  final rest = feedback.substring(start.end);
  final end =
      RegExp(r'IMPROVED VERSION', caseSensitive: false).firstMatch(rest);
  return end == null ? rest : rest.substring(0, end.start);
}
