/// The learner's own mistakes, sorted by kind and turned into short drills.
library;

import 'dart:convert';
import 'dart:math';

import 'corrections.dart';
import 'dates.dart';

enum MistakeKind {
  number,
  ending,
  verb,
  infinitive,
  negation,
  order,
  word,
  missing,
  spelling,
}

final _edges = RegExp(r'^[^\p{L}\d]+|[^\p{L}\d]+$', unicode: true);
String _bare(String w) => w.replaceAll(_edges, '').toLowerCase();
List<String> _split(String s) =>
    s.split(RegExp(r'\s+')).where((w) => _bare(w).isNotEmpty).toList();

/// What was changed: words [from]..[to] of the corrected sentence, and what
/// stood there before.
typedef Change = ({int from, int to, List<String> before, List<String> after});

List<Change> changes(String original, String corrected) {
  final a = _split(original), b = _split(corrected);
  final x = a.map(_bare).toList(), y = b.map(_bare).toList();
  final len = List.generate(
      x.length + 1, (_) => List.filled(y.length + 1, 0));
  for (var i = x.length - 1; i >= 0; i--) {
    for (var j = y.length - 1; j >= 0; j--) {
      len[i][j] = x[i] == y[j]
          ? len[i + 1][j + 1] + 1
          : max(len[i + 1][j], len[i][j + 1]);
    }
  }
  final found = <Change>[];
  var i = 0, j = 0;
  while (i < x.length || j < y.length) {
    if (i < x.length && j < y.length && x[i] == y[j]) {
      i++;
      j++;
      continue;
    }
    final i0 = i, j0 = j;
    while ((i < x.length || j < y.length) &&
        !(i < x.length && j < y.length && x[i] == y[j])) {
      if (j >= y.length || (i < x.length && len[i + 1][j] >= len[i][j + 1])) {
        i++;
      } else {
        j++;
      }
    }
    found.add((
      from: j0,
      to: j,
      before: a.sublist(i0, i),
      after: b.sublist(j0, j)
    ));
  }
  return found;
}

const _numbers = {
  'kaks', 'kolm', 'neli', 'viis', 'kuus', 'seitse', 'kaheksa', 'üheksa',
  'kümme', 'sada', 'tuhat', 'paar', 'mitu', 'pool', //
};
bool _counts(List<String> words, int i) {
  if (i < 0) return false;
  final w = _bare(words[i]);
  final amount = _numbers.contains(w) ||
      w.endsWith('teist') ||
      w.endsWith('kümmend') ||
      w.endsWith('sada') ||
      (int.tryParse(w) ?? 0) > 1;
  // "7. märtsil" is a date and "kell kuus" a time.
  return amount &&
      !words[i].endsWith('.') &&
      (i == 0 || _bare(words[i - 1]) != 'kell');
}

const _pronouns = [
  {'ma', 'mina', 'mu', 'minu', 'mind', 'mul', 'mulle', 'minul', 'minule', 'minuga', 'must', 'minust', 'mult', 'minult', 'mus', 'minus'},
  {'sa', 'sina', 'su', 'sinu', 'sind', 'sul', 'sulle', 'sinul', 'sinule', 'sinuga', 'sust', 'sinust', 'sult', 'sinult'},
  {'ta', 'tema', 'teda', 'tal', 'talle', 'temal', 'temale', 'temaga', 'temast', 'talt', 'temalt'},
  {'me', 'meie', 'meid', 'meil', 'meile', 'meiega', 'meist', 'meilt'},
  {'te', 'teie', 'teid', 'teil', 'teile', 'teiega', 'teist', 'teilt'},
  {'nad', 'nemad', 'nende', 'neid', 'neil', 'neile', 'nendega', 'neist', 'nendest', 'nendel', 'nendele'},
  {'see', 'selle', 'seda', 'sel', 'sellel', 'sellele', 'sellega', 'sellest', 'selles', 'sellesse'},
]; //
const _subjects = {'ma', 'mina', 'sa', 'sina', 'ta', 'me', 'te', 'nad', 'nemad'};
const _no = {'ei', 'ega', 'ära', 'ärge', 'pole'};
final _maVerb = RegExp(
    r'^(pean|pead|peab|peame|peate|peavad|pidi\w*|hakka\w*|läh\w+|läks\w*|käi\w*|jää\w*|tule[nbdmt]\w*)$');
final _verbEnd = RegExp(r'(vad|sin|sid|sime|site|nud|tud|takse|ksin|ksid)$');

int _shared(String a, String b) {
  var n = 0;
  while (n < a.length && n < b.length && a[n] == b[n]) {
    n++;
  }
  return n;
}

/// The same word in another form, as far as spelling can tell.
bool _related(String a, String b) {
  if (_pronouns.any((p) => p.contains(a) && p.contains(b))) return true;
  final n = _shared(a, b);
  return n >= 2 && n * 2 >= min(a.length, b.length);
}

int _distance(String a, String b) {
  var row = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final next = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      next[j] = [
        next[j - 1] + 1,
        row[j] + 1,
        row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
      ].reduce(min);
    }
    row = next;
  }
  return row.last;
}

MistakeKind? _fromReason(String reason) {
  if (reason.contains('→')) return null; // Tartu's: words, no explanation
  final r = reason.toLowerCase();
  bool has(String words) => RegExp('\\b($words)').hasMatch(r);
  if (has('word order|sõnajär')) return MistakeKind.order;
  if (has('spelling|typo|misspel|õigekir')) return MistakeKind.spelling;
  if (has('infinitive|da-form|ma-form|-da form|-ma form')) {
    return MistakeKind.infinitive;
  }
  if (has('after number|after a number|after numeral|numerals?\\b')) {
    return MistakeKind.number;
  }
  if (has('negat')) return MistakeKind.negation;
  if (has('partitive|genitive|nominative|illative|inessive|elative|allative|'
      'adessive|ablative|translative|comitative|case\\b|osastav|omastav')) {
    return MistakeKind.ending;
  }
  if (has('tense|conjugat|verb form|past form|person')) return MistakeKind.verb;
  if (has('wrong word|word choice|vocabulary')) return MistakeKind.word;
  return null;
}

/// Null when only commas or capitals changed: those are not worth a drill.
({MistakeKind kind, Change? change})? sort(Correction c) {
  final a = _split(c.original), b = _split(c.corrected);
  final x = a.map(_bare).toList(), y = b.map(_bare).toList();
  if (x.join(' ') == y.join(' ')) return null;
  if (([...x]..sort()).join(' ') == ([...y]..sort()).join(' ')) {
    return (kind: MistakeKind.order, change: null);
  }
  final all = changes(c.original, c.corrected);

  MistakeKind? sure(Change ch) {
    if (ch.before.length != ch.after.length) return null;
    final was = _bare(ch.before.last), now = _bare(ch.after.last);
    final prev = ch.from == 0 ? '' : y[ch.from - 1];
    if (!_related(was, now)) return null;
    if (_counts(b, ch.to - 2) || _counts(b, ch.to - 3)) {
      return MistakeKind.number;
    }
    if (_no.contains(prev)) return MistakeKind.negation;
    final ma = now.length > 3 && now.endsWith('ma');
    if ((ma && y.take(ch.from).any(_maVerb.hasMatch)) ||
        (was.length > 3 && was.endsWith('ma') && now.endsWith('a'))) {
      return MistakeKind.infinitive;
    }
    return null;
  }

  for (final ch in all) {
    final kind = sure(ch);
    if (kind != null) return (kind: kind, change: ch);
  }
  final first = all.where((ch) => ch.after.isNotEmpty).firstOrNull ?? all.first;
  final told = _fromReason(c.reason);
  if (told != null) return (kind: told, change: first);

  MistakeKind guess(Change ch) {
    if (ch.before.isEmpty || ch.after.isEmpty) return MistakeKind.missing;
    final was = _bare(ch.before.last), now = _bare(ch.after.last);
    if (!_related(was, now)) return MistakeKind.word;
    if (_pronouns.any((p) => p.contains(was) && p.contains(now))) {
      return MistakeKind.ending;
    }
    String tail(String s) => s.length < 2 ? s : s.substring(s.length - 2);
    if (min(was.length, now.length) >= 4 &&
        tail(was) == tail(now) &&
        _distance(was, now) <= 2) {
      return MistakeKind.spelling;
    }
    final prev = ch.from == 0 ? '' : y[ch.from - 1];
    final next = ch.to < y.length ? y[ch.to] : '';
    if (_subjects.contains(prev) ||
        _subjects.contains(next) ||
        _verbEnd.hasMatch(now)) {
      return MistakeKind.verb;
    }
    return MistakeKind.ending;
  }

  return (kind: guess(first), change: first);
}

// ---- drills ------------------------------------------------------------------

sealed class Drill {
  /// The corrected sentence.
  final String answer;
  const Drill(this.answer);
}

/// One gap in the corrected sentence.
class GapDrill extends Drill {
  final String before, after, missing;

  /// What the learner wrote there; empty when the word was missing.
  final String wrong;
  const GapDrill(super.answer,
      {required this.before,
      required this.after,
      required this.missing,
      required this.wrong});
}

/// The words of the corrected sentence, to be put in order.
class OrderDrill extends Drill {
  final List<String> words;
  const OrderDrill(super.answer, this.words);
}

/// Write the whole thing correctly.
class RewriteDrill extends Drill {
  final String wrong;
  const RewriteDrill(super.answer, this.wrong);
}

bool sameAnswer(String given, String right) =>
    _split(given).map(_bare).join(' ') == _split(right).map(_bare).join(' ');

/// How often a drill comes back, in days. After the last one the mistake
/// counts as learned.
const drillSteps = [1, 3, 7, 16, 35];

class Mistake {
  final String id;
  final Correction correction;
  final MistakeKind kind;
  final Change? change;
  final DateTime madeAt;

  /// 'letter', 'talk', 'exam' or 'mission'.
  final String source;

  /// False for automatic checks and local models.
  final bool verified;

  /// Also a card in the word deck, which reviews it already.
  final bool inDeck;
  final int step;
  final DateTime due;

  Mistake._(this.id, this.correction, this.kind, this.change, this.madeAt,
      this.source, this.verified, this.inDeck, this.step, this.due);

  bool get learned => step >= drillSteps.length;
  bool isDue(DateTime now) => !learned && !inDeck && !due.isAfter(now);

  static String encode(Correction c,
          {required String source,
          required bool verified,
          int step = 0,
          DateTime? due}) =>
      jsonEncode({
        'original': c.original,
        'corrected': c.corrected,
        'reason': c.reason,
        'source': source,
        'verified': verified,
        'step': step,
        if (due != null) 'due': due.toIso8601String(),
      });

  /// The kind is worked out anew each time, so better rules also sort old
  /// mistakes better.
  static Mistake? decode(String id, DateTime madeAt, String json,
      {bool inDeck = false}) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final c = Correction(j['original'] as String, j['corrected'] as String,
        j['reason'] as String? ?? '');
    final sorted = sort(c);
    if (sorted == null) return null;
    return Mistake._(
        id,
        c,
        sorted.kind,
        sorted.change,
        madeAt,
        j['source'] as String? ?? 'letter',
        j['verified'] as bool? ?? false,
        inDeck,
        j['step'] as int? ?? 0,
        DateTime.tryParse(j['due'] as String? ?? '') ?? madeAt);
  }

  /// The payload after an answer.
  String answered(bool right, DateTime now) {
    final next = right ? step + 1 : 0;
    final days = drillSteps[right ? min(step, drillSteps.length - 1) : 0];
    return encode(correction,
        source: source,
        verified: verified,
        step: next,
        due: addDays(dayOf(now), days));
  }

  Drill drill(Random random) {
    final words = _split(correction.corrected);
    final ch = change;
    if (kind == MistakeKind.order &&
        words.length <= 12 &&
        words.map(_bare).toSet().length > 1) {
      final mixed = [for (final w in words) w.replaceAll(_edges, '')];
      do {
        mixed.shuffle(random);
      } while (sameAnswer(mixed.join(' '), correction.corrected));
      return OrderDrill(correction.corrected, mixed);
    }
    if (ch == null || ch.after.isEmpty || words.length - ch.after.length < 2) {
      return RewriteDrill(correction.corrected, correction.original);
    }
    // Punctuation around the gap stays visible.
    final gap = ch.after.join(' ');
    final missing = gap.replaceAll(_edges, '');
    final at = gap.indexOf(missing);
    String side(Iterable<String> w) => w.join(' ');
    return GapDrill(correction.corrected,
        before: '${side(words.take(ch.from))} ${gap.substring(0, at)}'
            .trimLeft(),
        after:
            '${gap.substring(at + missing.length)} ${side(words.skip(ch.to))}'
                .trimRight(),
        missing: missing,
        wrong: ch.before.join(' ').replaceAll(_edges, ''));
  }
}

/// Today's drills: the oldest due first, but the most frequent kinds before
/// the rest.
List<Mistake> todaysDrills(List<Mistake> all, DateTime now, {int limit = 10}) {
  final often = <MistakeKind, int>{};
  for (final m in all) {
    often[m.kind] = (often[m.kind] ?? 0) + 1;
  }
  final due = all.where((m) => m.isDue(now)).toList()
    ..sort((a, b) {
      final by = often[b.kind]!.compareTo(often[a.kind]!);
      return by != 0 ? by : a.due.compareTo(b.due);
    });
  return due.take(limit).toList();
}
