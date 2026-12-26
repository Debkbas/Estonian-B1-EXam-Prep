/// Type what you hear: which letters were missed.
library;

import 'dates.dart';
import 'l10n.dart';
import 'word_forms.dart';

/// Capitals, commas and extra spaces are not heard, so they do not count.
String heardText(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s-]', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The text in pieces that were typed right or missed.
typedef Piece = ({String text, bool ok});

class DictationResult {
  final List<Piece> pieces;
  final bool right;

  /// A letter that was typed for another one, both ways of the commonest mix-
  /// ups only: "õ" heard as "ö".
  final ({String target, String typed})? mixed;

  /// A letter written once instead of twice, or twice instead of once.
  final ({String target, String typed})? length;
  const DictationResult(this.pieces, this.right, {this.mixed, this.length});

  String? tip(L10n l) {
    final m = length ?? mixed;
    return m == null
        ? null
        : l.t('Listen again: ${m.target}, not ${m.typed}',
            'Kuula uuesti: ${m.target}, mitte ${m.typed}');
  }
}

const _mixUps = [
  {'õ', 'ö'}, {'õ', 'o'}, {'ä', 'a'}, {'ä', 'e'}, {'ö', 'o'}, {'ü', 'u'}, //
  {'ü', 'i'}, {'b', 'p'}, {'d', 't'}, {'g', 'k'},
];

DictationResult checkDictation(String target, String typed) {
  final a = heardText(target), b = heardText(typed);
  if (a == b) return DictationResult([(text: a, ok: true)], true);

  // Edit distance, then back along the cheapest way.
  final n = a.length, m = b.length;
  final cost = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  for (var i = 0; i <= n; i++) {
    for (var j = 0; j <= m; j++) {
      if (i == 0 || j == 0) {
        cost[i][j] = i + j;
        continue;
      }
      // Words must not run into each other.
      final swap = a[i - 1] == b[j - 1]
          ? 0
          : (a[i - 1] == ' ' || b[j - 1] == ' ')
              ? 3
              : 1;
      cost[i][j] = [
        cost[i - 1][j - 1] + swap,
        cost[i - 1][j] + 1,
        cost[i][j - 1] + 1,
      ].reduce((x, y) => x < y ? x : y);
    }
  }
  final ok = List.filled(n, false);
  ({String target, String typed})? mixed, length;
  var i = n, j = m;
  while (i > 0 || j > 0) {
    final same = i > 0 && j > 0 && a[i - 1] == b[j - 1];
    if (same && cost[i][j] == cost[i - 1][j - 1]) {
      ok[--i] = true;
      j--;
    } else if (i > 0 &&
        j > 0 &&
        a[i - 1] != ' ' &&
        b[j - 1] != ' ' &&
        cost[i][j] == cost[i - 1][j - 1] + 1) {
      i--;
      j--;
      if (_mixUps.any((p) => p.contains(a[i]) && p.contains(b[j]))) {
        mixed = (target: a[i], typed: b[j]);
      }
    } else if (i > 0 && cost[i][j] == cost[i - 1][j] + 1) {
      i--;
      final c = a[i];
      final twice =
          (i > 0 && a[i - 1] == c) || (i + 1 < n && a[i + 1] == c);
      if (twice && c != ' ') length = (target: '$c$c', typed: c);
    } else {
      j--;
      final c = b[j];
      if (i > 0 && c != ' ' && a[i - 1] == c || i < n && c != ' ' && a[i] == c) {
        length = (target: c, typed: '$c$c');
      }
    }
  }
  final pieces = <Piece>[];
  for (var k = 0; k < n; k++) {
    if (pieces.isNotEmpty && pieces.last.ok == ok[k]) {
      final last = pieces.removeLast();
      pieces.add((text: last.text + a[k], ok: ok[k]));
    } else {
      pieces.add((text: a[k], ok: ok[k]));
    }
  }
  return DictationResult(pieces, false, mixed: mixed, length: length);
}

/// Short enough to keep in mind, and nothing that can be written two ways.
bool dictatable(String? sentence) {
  if (sentence == null || sentence.contains(RegExp(r'\d'))) return false;
  final words = heardText(sentence).split(' ').length;
  return words >= 2 && words <= 7;
}

/// Where a word stands: its next time, and whether that is the sentence.
typedef DictationState = ({int step, DateTime due, bool sentence});

/// After a right answer it is the other one's turn, word or sentence.
DictationState afterDictation(int step, bool sentence, bool right, DateTime now) {
  final next = afterForms((step: step, due: dayOf(now)), right, now);
  return (
    step: next.step,
    due: next.due,
    sentence: right ? !sentence : sentence
  );
}
