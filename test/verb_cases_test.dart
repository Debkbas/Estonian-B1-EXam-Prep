import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/seed_loader.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/verb_case_repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/domain/verb_cases.dart';
import 'package:rada/domain/word_forms.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final verbs = parseVerbCases(seedFile('verbs.tsv'));
  final forms = parseForms(seedFile('forms.tsv'));

  test('every verb is in the deck, once', () {
    final deck = {
      for (final f in ['vocab.tsv', 'common.tsv'])
        for (final c in parseVocabSeed(seedFile(f))) c.et
    };
    expect(verbs, hasLength(159));
    expect({for (final v in verbs) v.deckWord}.difference(deck), isEmpty);
    expect({for (final v in verbs) v.verb}, hasLength(verbs.length));
    expect({for (final v in verbs) v.deckWord}, hasLength(verbs.length));
  });

  test('every answer is the form the question asks for', () {
    const endings = {
      'sse': 'sse', 'le': 'le', 'lt': 'lt', 'st': 'st', 'ga': 'ga', //
      'ks': 'ks', 'na': 'na', 's': 's', 'l': 'l',
    };
    for (final v in verbs) {
      final f = forms[v.given];
      expect(f, isNotNull, reason: v.given);
      final [genitive, partitive, ...] = f!.forms;
      final Iterable<String> right = switch (v.ask) {
        'keda?' || 'mida?' => partitive,
        'mida teha?' => genitive, // the first form of a verb is its -da form
        'mida tegema?' => [v.given],
        'mida tegemas?' => ['${v.given}s'],
        'kust?' => [for (final g in genitive) ...['${g}st', '${g}lt']],
        // The short form looks like the partitive in all of these.
        'kuhu?' => [
            'koju', ...partitive,
            for (final g in genitive) ...['${g}sse', '${g}le'], //
          ],
        final a when RegExp('^(kelle|mille) ').hasMatch(a) => genitive,
        final a => [
            for (final e in endings.entries)
              if (RegExp('(kelle|mille)${e.key}\\?\$').hasMatch(a)) ...[
                for (final g in genitive) '$g${e.value}',
                if (e.key == 'sse') ...partitive,
              ]
          ],
      };
      for (final a in v.answers) {
        expect(right, contains(a.toLowerCase()), reason: '${v.verb} ${v.ask}');
        if (v.ask != 'mida tegema?') expect(a, isNot(v.given));
      }
      expect(v.sentence, matches(RegExp(r'^[A-ZÕÄÖÜ].*[.!?]$')));
      expect(v.sentence, isNot(contains('{')));
      if (!const {'kuhu?', 'kust?'}.contains(v.ask)) {
        expect(v.form(const L10n('both')), isNotNull, reason: v.ask);
      }
    }
    VerbCase of(String verb) => verbs.firstWhere((v) => v.verb == verb);
    expect(of('helistama').form(const L10n('en')), contains('-le'));
    expect(of('põhinema').form(const L10n('en')), 'adessive -l');
    expect(of('kahtlema').form(const L10n('en')), 'inessive -s');
    expect(of('suhtuma').form(const L10n('en')), 'illative -sse');
    expect(of('hoolitsema').form(const L10n('en')), 'genitive');
    expect(() => parseVerbCases('a\tb\tno gap\tc\td'), throwsFormatException);
  });

  group('with the deck', () {
    late RadaDb db;
    late VerbCaseRepo repo;
    late VocabRepo vocab;
    setUp(() async {
      db = await seededDb();
      vocab = vocabOf(db);
      repo = VerbCaseRepo(Repo(db), (_) async => seedFile('verbs.tsv'));
    });
    tearDown(() => db.close());

    Future<void> learn(Set<String> words) async {
      for (final c in await vocab.all()) {
        if (!words.contains(c.et)) continue;
        await vocab.grade(
            c, Grade.easy, outcomes(c.srs, DateTime.now())[Grade.easy]!);
      }
    }

    test('only verbs met in the deck; wrong ones first and tomorrow', () async {
      expect(await repo.today(), isEmpty);
      await learn({'helistama', 'huvitama', 'maja', 'ootama'});
      final first = await repo.today();
      expect({for (final x in first) x.item.verb},
          {'helistama', 'huvituma', 'ootama'});
      expect(first.firstWhere((x) => x.item.verb == 'huvituma').en,
          'to be interested');
      await repo.answer(first[0], false);
      await repo.answer(first[1], true);
      expect((await repo.today()).map((x) => x.item.verb),
          [first[2].item.verb]);
      final later = DateTime.now().add(const Duration(days: 2));
      final again = await repo.today(now: later);
      expect(again, hasLength(3));
      await repo.answer(again.first, true, now: later);
      expect(await db.select(db.practiceSessions).get(), hasLength(2));
    });

    test('eight at a time', () async {
      await learn({for (final v in verbs.take(30)) v.deckWord});
      expect(await repo.today(), hasLength(VerbCaseRepo.perSitting));
    });
  });
}
