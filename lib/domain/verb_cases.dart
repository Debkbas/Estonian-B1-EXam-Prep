/// Which form a verb asks for: helistama kellele? — sõbrale.
library;

import 'dart:convert';

import 'l10n.dart';

class VerbCase {
  final String verb;

  /// The word that has to be in the deck, and the meaning where it differs.
  final String deckWord;
  final String? en;

  /// "kellele?"
  final String ask;
  final String before, after;

  /// Everything that counts as right, the usual one first.
  final List<String> answers;

  /// The word to put into the right form.
  final String given;
  final String sentenceEn;
  const VerbCase(
      {required this.verb,
      required this.deckWord,
      this.en,
      required this.ask,
      required this.before,
      required this.after,
      required this.answers,
      required this.given,
      required this.sentenceEn});

  String get sentence => '$before${answers.first}$after';

  /// The form by name and ending; null where the question says it all.
  String? form(L10n l) {
    String named(String en, String et, [String? ending]) =>
        ending == null ? l.one(en, et) : '${l.one(en, et)} $ending';
    return switch (ask) {
      'keda?' || 'mida?' => named('partitive', 'osastav'),
      'mida teha?' => named('infinitive', 'tegevusnimi', '-da'),
      'mida tegema?' => named('infinitive', 'tegevusnimi', '-ma'),
      'mida tegemas?' => '-mas',
      _ when RegExp('^(kelle|mille) ').hasMatch(ask) =>
        named('genitive', 'omastav'),
      _ => null,
    } ??
        _endings.entries
            .where((e) => RegExp('(kelle|mille)${e.key}\\?\$').hasMatch(ask))
            .map((e) => named(e.value.$1, e.value.$2, '-${e.key}'))
            .firstOrNull;
  }

  static const _endings = {
    'sse': ('illative', 'sisseütlev'),
    's': ('inessive', 'seesütlev'),
    'st': ('elative', 'seestütlev'),
    'le': ('allative', 'alaleütlev'),
    'l': ('adessive', 'alalütlev'),
    'lt': ('ablative', 'alaltütlev'),
    'ks': ('translative', 'saav'),
    'na': ('essive', 'olev'),
    'ga': ('comitative', 'kaasaütlev'),
  };
}

/// Tab-separated: verb, question, sentence with the {answer}, given word,
/// English.
List<VerbCase> parseVerbCases(String raw) => [
      for (final line in const LineSplitter().convert(raw))
        if (line.trim().isNotEmpty && !line.startsWith('#')) _parse(line),
    ];

VerbCase _parse(String line) {
  final f = line.split('\t');
  final gap = f.length == 5
      ? RegExp(r'^([^{}]*)\{([^{}]+)\}([^{}]*)$').firstMatch(f[2])
      : null;
  if (gap == null) throw FormatException('verbs.tsv: bad line', line);
  final verb = f[0].split('=');
  return VerbCase(
      verb: verb.first,
      deckWord: verb.length == 3 ? verb[1] : verb.first,
      en: verb.length == 3 ? verb[2] : null,
      ask: f[1],
      before: gap[1]!,
      answers: gap[2]!.split('/'),
      after: gap[3]!,
      given: f[3],
      sentenceEn: f[4]);
}
