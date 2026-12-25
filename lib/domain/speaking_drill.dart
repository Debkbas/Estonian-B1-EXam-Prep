/// Read-aloud practice from the learner's own sentences: what was understood,
/// what comes back, and which sounds keep being heard as others.
library;

import 'dart:convert';
import 'dart:math';

import 'dates.dart';

enum SpeakSource { mistake, mission, listening, basics }

class SpeakItem {
  final String et;
  final String? en;
  final SpeakSource source;

  /// False for a sentence that an automatic check corrected.
  final bool verified;
  const SpeakItem(this.et, this.en, this.source, {this.verified = true});
}

final _token = RegExp(r'[\p{L}\p{M}]+|\d+', unicode: true);
List<String> speechTokens(String s) =>
    [for (final m in _token.allMatches(s.toLowerCase())) m.group(0)!];

/// One word of the sentence and what the recogniser wrote for it.
class SpokenWord {
  final String word;
  final bool ok;
  final String? heard;
  const SpokenWord(this.word, this.ok, [this.heard]);
}

const _units = {
  'null': 0, 'üks': 1, 'kaks': 2, 'kolm': 3, 'neli': 4, 'viis': 5, 'kuus': 6,
  'seitse': 7, 'kaheksa': 8, 'üheksa': 9, 'kümme': 10, 'ühe': 1, 'kahe': 2,
  'kolme': 3, 'nelja': 4, 'viie': 5, 'kuue': 6, 'seitsme': 7, 'kümne': 10, //
};

/// "esimesel", "kaheksast", "kümnendaks": the number under the ending.
final _ending = RegExp(r'(nda)?(sse|st|lt|le|ks|ni|na|ta|ga|s|l|t)?$');

const _stems = {'saja': 100, 'esimese': 1, 'teise': 2, 'kolma': 3};

/// Forms that no ending explains.
const _irregular = {
  'esimene': 1, 'esimest': 1, 'teine': 2, 'teist': 2, 'üht': 1, 'ühte': 1,
  'kaht': 2, 'kahte': 2, 'viit': 5, 'kuut': 6, 'seitset': 7, 'kümmet': 10, //
};

int? _numberWord(String w) =>
    _plainNumber(w) ?? _irregular[w] ?? _inflected(w);

int? _inflected(String w) {
  final stem = w.substring(0, _ending.firstMatch(w)!.start);
  return _stems[stem] ?? _units[stem] ?? _tens(stem);
}

/// Compounds in the genitive, which the endings are added to.
int? _tens(String stem) {
  for (final (end, make) in <(String, int Function(int))>[
    ('teistkümne', (n) => 10 + n),
    ('kümne', (n) => 10 * n),
    ('saja', (n) => 100 * n),
  ]) {
    if (!stem.endsWith(end)) continue;
    final n = _units[stem.substring(0, stem.length - end.length)];
    return n == null || n < 1 || n > 9 ? null : make(n);
  }
  return null;
}

bool _isThousand(String w) =>
    w == 'tuhat' ||
    w.startsWith('tuhande') &&
        _ending.firstMatch(w)!.start == 'tuhande'.length;

int? _plainNumber(String w) {
  if (_units[w] case final n?) return n;
  for (final (end, make) in <(String, int Function(int))>[
    ('teist', (n) => 10 + n),
    ('kümmend', (n) => 10 * n),
    ('sada', (n) => 100 * n),
  ]) {
    if (!w.endsWith(end)) continue;
    final head = w.substring(0, w.length - end.length);
    if (head.isEmpty) return end == 'sada' ? 100 : null;
    final n = _units[head];
    return n == null || n > 9 ? null : make(n);
  }
  return null;
}

/// "nelisada viiskümmend" is 450. Null when [words] are not one number.
int? numberOf(List<String> words) {
  var total = 0, part = 0, last = 1 << 30;
  for (final w in words) {
    if (_isThousand(w)) {
      if (total > 0) return null;
      total = max(part, 1) * 1000;
      part = 0;
      last = 1000;
      continue;
    }
    final n = _numberWord(w);
    // Sizes must fall: "kümme viisteist" is a time, not 25.
    final size = n == null || n < 10 ? 1 : (n < 20 ? 2 : (n < 100 ? 10 : 100));
    if (n == null || size >= last || (last == 2)) return null;
    part += n;
    last = size;
  }
  return words.isEmpty ? null : total + part;
}

int _distance(List<String> a, List<String> b) {
  var row = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final next = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      next[j] = min(min(next[j - 1], row[j]) + 1,
          row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
    }
    row = next;
  }
  return row.last;
}

/// Close enough to be the same word said unclearly.
bool _similar(String a, String b) =>
    _distance(a.split(''), b.split('')) * 2 <= max(a.length, b.length);

/// Compares what was said with what was heard. A number written in digits and
/// a compound written apart are the recogniser's spelling, not a mistake.
List<SpokenWord> compareSpeech(String target, String transcript) {
  final t = speechTokens(target), h = speechTokens(transcript);
  final n = t.length, m = h.length;
  final cost = List.generate(n + 1, (_) => List.filled(m + 1, 1e9));
  final step = List.generate(n + 1, (_) => List.filled(m + 1, (0, 0)));
  cost[n][m] = 0;
  for (var i = n; i >= 0; i--) {
    for (var j = m; j >= 0; j--) {
      void take(int a, int b, double c) {
        if (i + a > n || j + b > m) return;
        final total = cost[i + a][j + b] + c;
        if (total < cost[i][j]) {
          cost[i][j] = total;
          step[i][j] = (a, b);
        }
      }

      if (i < n && j < m) {
        take(1, 1, t[i] == h[j] ? 0 : (_similar(t[i], h[j]) ? 1 : 1.6));
        for (var a = 1; a <= 3 && i + a <= n; a++) {
          for (var b = 1; b <= 3 && j + b <= m; b++) {
            if (a * b > 1 &&
                t.sublist(i, i + a).join() == h.sublist(j, j + b).join()) {
              take(a, b, 0);
            }
          }
        }
        if (int.tryParse(h[j]) case final v?) {
          for (var a = 1; a <= 5 && i + a <= n; a++) {
            if (numberOf(t.sublist(i, i + a)) != v) continue;
            take(a, 1, 0);
            // "8-st" or "20ndal": the ending is a token of its own.
            if (j + 1 < m && h[j + 1].length <= 5) {
              if (t[i + a - 1].endsWith(h[j + 1])) take(a, 2, 0);
            }
          }
        }
        if (int.tryParse(t[i]) case final v?) {
          for (var b = 1; b <= 5 && j + b <= m; b++) {
            if (numberOf(h.sublist(j, j + b)) != v) continue;
            take(1, b, 0);
            if (i + 1 < n && t[i + 1].length <= 5) {
              if (h[j + b - 1].endsWith(t[i + 1])) take(2, b, 0);
            }
          }
        }
      }
      take(1, 0, 1);
      take(0, 1, 0.7);
    }
  }
  final out = <SpokenWord>[];
  for (var i = 0, j = 0; i < n || j < m;) {
    final (a, b) = step[i][j];
    final free = cost[i][j] == cost[i + a][j + b];
    for (var k = i; k < i + a; k++) {
      out.add(free
          ? SpokenWord(t[k], true)
          : SpokenWord(t[k], false, b == 0 ? null : h[j]));
    }
    i += a;
    j += b;
  }
  return out;
}

class SpeakAttempt {
  final DateTime at;
  final SpeakItem item;
  final List<SpokenWord> words;
  const SpeakAttempt(this.at, this.item, this.words);

  bool get clean => words.every((w) => w.ok);
  double get score => words.isEmpty
      ? 0
      : words.where((w) => w.ok).length / words.length * 100;

  String encode() => jsonEncode({
        'et': item.et,
        if (item.en != null) 'en': item.en,
        'source': item.source.name,
        if (!item.verified) 'verified': false,
        'words': [
          for (final w in words)
            {'w': w.word, if (!w.ok) 'ok': false, if (!w.ok) 'heard': w.heard}
        ],
      });

  static SpeakAttempt decode(DateTime at, String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return SpeakAttempt(
        at,
        SpeakItem(
            j['et'] as String,
            j['en'] as String?,
            SpeakSource.values.asNameMap()[j['source']] ?? SpeakSource.basics,
            verified: j['verified'] as bool? ?? true),
        [
          for (final w in j['words'] as List)
            SpokenWord(w['w'] as String, w['ok'] as bool? ?? true,
                w['heard'] as String?)
        ]);
  }
}

/// When a sentence comes back, from its attempts, oldest first; null when it
/// need not. A name the recogniser never gets must not come up every day.
DateTime? speakDue(List<SpeakAttempt> tries) {
  final days = <DateTime, bool>{};
  for (final a in tries) {
    days[dayOf(a.at)] = a.clean; // the last one of a day counts
  }
  // Said clearly only on the second try of its first day: check once more.
  final everMissed = tries.any((a) => !a.clean);
  if (days.isEmpty || !everMissed) return null;
  final results = days.values.toList();
  final last = days.keys.last;
  final streak =
      results.reversed.takeWhile((r) => r == results.last).length;
  if (results.last) return streak >= 2 ? null : addDays(last, 3);
  return addDays(last, min(1 << (streak - 1), 8));
}

Map<String, List<SpeakAttempt>> _bySentence(List<SpeakAttempt> attempts) {
  final by = <String, List<SpeakAttempt>>{};
  for (final a in attempts) {
    (by[a.item.et] ??= []).add(a);
  }
  return by;
}

/// What to read aloud next: sentences to repeat, then new ones in turn from
/// each source, then the ones not said for longest. [attempts] oldest first.
({List<SpeakItem> queue, int due}) speakQueue(
    List<SpeakItem> items, List<SpeakAttempt> attempts, DateTime now,
    {String? focus}) {
  final tried = _bySentence(attempts);
  final known = {for (final i in items.reversed) i.et: i};
  final due = <(DateTime, SpeakItem)>[];
  final rest = <(DateTime, SpeakItem)>[];
  for (final MapEntry(key: et, value: tries) in tried.entries) {
    // A correction that was removed as wrong does not come back.
    final item = known[et] ??
        (tries.last.item.source == SpeakSource.mistake
            ? null
            : tries.last.item);
    if (item == null) continue;
    final at = speakDue(tries);
    if (at != null && !at.isAfter(now)) {
      due.add((at, item));
    } else if (known.containsKey(et)) {
      rest.add((tries.last.at, item));
    }
  }
  int early((DateTime, SpeakItem) a, (DateTime, SpeakItem) b) =>
      a.$1.compareTo(b.$1);
  due.sort(early);
  rest.sort(early);

  final fresh = [
    for (final s in SpeakSource.values)
      [
        for (final i in known.values.toList().reversed)
          if (i.source == s && !tried.containsKey(i.et)) i
      ]
  ];
  final inTurn = <SpeakItem>[];
  for (var k = 0; fresh.any((l) => k < l.length); k++) {
    for (final l in fresh) {
      if (k < l.length) inTurn.add(l[k]);
    }
  }
  bool fits(SpeakItem i) =>
      focus == null ||
      speechTokens(i.et).any((w) => soundsOf(w).contains(focus));
  return (
    queue: [
      for (final (_, i) in due) i,
      ...inTurn,
      for (final (_, i) in rest) i,
    ].where(fits).toList(),
    due: due.where((d) => fits(d.$2)).length,
  );
}

// ---- sounds --------------------------------------------------------------------

/// Letters, with a doubled one as a sound of its own: "saada" is s, aa, d, a.
List<String> soundsOf(String word) =>
    [for (final m in RegExp(r'(.)\1*').allMatches(word)) m.group(0)!];

const _vowels = 'aeiouõäöü';

/// Each sound of [word] with what was heard in its place, null for nothing.
List<(String, String?)> _pairSounds(String word, String heard) {
  final a = soundsOf(word), b = soundsOf(heard);
  double sub(String x, String y) => x == y
      ? 0
      : x[0] == y[0]
          ? 0.5
          : _vowels.contains(x[0]) == _vowels.contains(y[0])
              ? 1
              : 1.9;
  final cost = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0.0));
  for (var i = a.length; i >= 0; i--) {
    for (var j = b.length; j >= 0; j--) {
      if (i == a.length) {
        cost[i][j] = (b.length - j).toDouble();
      } else if (j == b.length) {
        cost[i][j] = (a.length - i).toDouble();
      } else {
        cost[i][j] = [
          cost[i + 1][j + 1] + sub(a[i], b[j]),
          cost[i + 1][j] + 1,
          cost[i][j + 1] + 1,
        ].reduce(min);
      }
    }
  }
  final out = <(String, String?)>[];
  for (var i = 0, j = 0; i < a.length;) {
    if (j < b.length &&
        cost[i][j] == cost[i + 1][j + 1] + sub(a[i], b[j])) {
      out.add((a[i++], b[j++]));
    } else if (cost[i][j] == cost[i + 1][j] + 1) {
      out.add((a[i++], null));
    } else {
      j++;
    }
  }
  return out;
}

/// [sound] was heard as [heard] in [times] of the [of] words that have it.
typedef Misheard = ({
  String sound,
  String heard,
  int times,
  int of,
  List<String> words
});

/// The most frequent first. Once is chance, so a pair needs two occurrences.
/// Words heard as something quite different say nothing about single sounds.
List<Misheard> misheardSounds(Iterable<SpeakAttempt> attempts) {
  final seen = <String, int>{};
  final pairs = <(String, String), List<String>>{};
  for (final w in attempts.expand((a) => a.words)) {
    if (w.word.startsWith(RegExp(r'\d'))) continue;
    if (w.ok) {
      for (final s in soundsOf(w.word).toSet()) {
        seen[s] = (seen[s] ?? 0) + 1;
      }
      continue;
    }
    final heard = w.heard;
    if (heard == null || !_similar(w.word, heard)) continue;
    final sounds = _pairSounds(w.word, heard);
    for (final s in {for (final (s, _) in sounds) s}) {
      seen[s] = (seen[s] ?? 0) + 1;
    }
    for (final (s, h) in sounds.toSet()) {
      if (h != null && h != s) (pairs[(s, h)] ??= []).add(w.word);
    }
  }
  return [
    for (final MapEntry(key: (s, h), value: words) in pairs.entries)
      if (words.length >= 2)
        (
          sound: s,
          heard: h,
          times: words.length,
          of: seen[s]!,
          words: words.reversed.toSet().take(3).toList()
        )
  ]..sort((a, b) => b.times.compareTo(a.times));
}
