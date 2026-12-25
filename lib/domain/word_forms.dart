/// The forms an Estonian word is learned with: raamat, raamatu, raamatut, and
/// lugeda, loen, lugesin.
library;

import 'dart:convert';
import 'dart:math';

import 'dates.dart';
import 'l10n.dart';

enum FormsKind {
  /// Genitive and partitive.
  noun,

  /// Infinitive in -da, then "I" now and in the past.
  verb,

  /// The same for verbs said of things: toimuda, toimub, toimus.
  thing,
}

class WordForms {
  final String word;
  final FormsKind kind;

  /// Each form with everything that counts as right, the usual one first.
  final List<List<String>> forms;
  const WordForms(this.word, this.kind, this.forms);

  /// "raamatu, raamatut"
  String get line => [for (final f in forms) f.join(' / ')].join(', ');

  /// What to ask for, form by form.
  List<String> asks(L10n l) => switch (kind) {
        FormsKind.noun => [
            '${l.one('genitive', 'omastav')} · kelle? mille?',
            '${l.one('partitive', 'osastav')} · keda? mida?',
          ],
        FormsKind.verb => ['ma tahan …', 'täna ma …', 'eile ma …'],
        FormsKind.thing => ['see võib …', 'täna see …', 'eile see …'],
      };
}

/// Tab-separated: word, kind (n, v, t), then the forms; "/" between two that
/// are both right.
Map<String, WordForms> parseForms(String raw) => {
      for (final line in const LineSplitter().convert(raw))
        if (line.trim().isNotEmpty && !line.startsWith('#'))
          line.split('\t').first: _parse(line),
    };

WordForms _parse(String line) {
  final f = line.split('\t');
  final kind = switch (f.length > 1 ? f[1] : '') {
    'n' => FormsKind.noun,
    'v' => FormsKind.verb,
    't' => FormsKind.thing,
    _ => throw FormatException('forms.tsv: bad line', line),
  };
  if (f.length != (kind == FormsKind.noun ? 4 : 5)) {
    throw FormatException('forms.tsv: bad line', line);
  }
  return WordForms(f[0], kind, [for (final x in f.skip(2)) x.split('/')]);
}

bool formRight(String given, List<String> right) {
  final g = given.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return right.any((r) => r.toLowerCase() == g);
}

/// Days until the next time, after 1, 2, 3 … right answers in a row.
const formSteps = [1, 3, 7, 16, 35, 90];

typedef FormsState = ({int step, DateTime due});

FormsState afterForms(FormsState? before, bool right, DateTime now) {
  final step = right ? min((before?.step ?? 0) + 1, formSteps.length) : 0;
  return (
    step: step,
    due: addDays(dayOf(now), formSteps[max(step - 1, 0)]),
  );
}
