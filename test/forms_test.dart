import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/forms_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/seed_loader.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/domain/word_forms.dart';
import 'package:rada/features/vocab/forms_screen.dart';
import 'package:rada/features/vocab/review_screen.dart';
import 'package:rada/features/vocab/vocab_screen.dart';
import 'package:rada/theme/themes.dart';

import 'support/fonts.dart';
import 'support/helpers.dart';

final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  final forms = parseForms(seedFile('forms.tsv'));

  test('inflected words have their forms', () {
    Set<String> words(String file) =>
        {for (final c in parseVocabSeed(seedFile(file))) c.et};
    final course = words('vocab.tsv'), common = words('common.tsv');
    final having = forms.keys.toSet();
    expect(having.difference({...course, ...common}), isEmpty);
    expect(course.difference(having), hasLength(lessThan(35)));
    // Adverbs and the like have none, nor do long numbers and participles.
    final verbs = {for (final w in common) if (w.endsWith('ma') && w.length > 4) w};
    expect(verbs.difference(having).difference({
      'tema', 'teema', 'firma', 'summa', 'draama', 'pidžaama', 'kliima',
      'ilma', 'niisama', 'iiveldama', 'müristama', //
    }), isEmpty);
    expect(having.intersection(common), hasLength(greaterThan(3300)));
    // Two words that look alike, and what the tool got wrong.
    expect(forms['laup']!.line, 'lauba, laupa');
    expect(forms['vastu pidama']!.line,
        'vastu pidada, pean vastu, pidasin vastu');
    expect(forms['pidama']!.line, 'pidada, pean, pidin / pidasin');
    expect(forms['juhtuma']!.line, 'juhtuda, juhtub, juhtus');
    expect(formRight('id-kaardi', forms['ID-kaart']!.forms.first), isTrue);
    for (final w in ['valmis', 'rikkis', 'tuntud', 'kakskümmend']) {
      expect(forms[w], isNull, reason: w);
    }
    expect(forms['raamat']!.line, 'raamatu, raamatut');
    expect(forms['lugema']!.line, 'lugeda, loen, lugesin');
    for (final f in forms.values) {
      expect(f.asks(const L10n('both')), hasLength(f.forms.length));
      for (final x in f.forms.expand((x) => x)) {
        expect(x, matches(RegExp(r'^[A-Za-zõäöüšž-]+( [a-zõäöü]+)?$')),
            reason: f.word);
        expect(formRight(' ${x.toUpperCase()} ', [x]), isTrue);
      }
    }
    expect(() => parseForms('raamat\tn\traamatu'), throwsFormatException);
    expect(formRight('raamat', ['raamatut']), isFalse);
    expect(formRight('votta', ['võtta']), isFalse);
  });

  test('right answers come back later and later, a wrong one tomorrow', () {
    final now = DateTime(2026, 12, 25, 21);
    FormsState? s;
    final waits = <int>[];
    for (var i = 0; i < 7; i++) {
      s = afterForms(s, true, now);
      waits.add(s.due.difference(DateTime(2026, 12, 25)).inDays);
    }
    expect(waits, [1, 3, 7, 16, 35, 90, 90]);
    s = afterForms(s, false, now);
    expect((s.step, s.due), (0, DateTime(2026, 12, 26)));
  });

  group('with the deck', () {
    late RadaDb db;
    late Repo repo;
    late FormsRepo formsRepo;
    late VocabRepo vocab;

    Future<void> open() async {
      db = await seededDb();
      repo = Repo(db);
      vocab = VocabRepo(repo);
      formsRepo = FormsRepo(repo, (_) async => seedFile('forms.tsv'));
    }

    Future<void> learn(List<String> words) async {
      for (final c in await vocab.all()) {
        if (!words.contains(c.et)) continue;
        await vocab.grade(
            c, Grade.easy, outcomes(c.srs, DateTime.now())[Grade.easy]!);
      }
    }

    test('only words met in the deck, wrong ones again tomorrow', () async {
      await open();
      addTearDown(db.close);
      expect(await formsRepo.today(), isEmpty);
      await learn(['tere', 'nimi', 'elama']);
      final first = await formsRepo.today();
      expect([for (final i in first) i.forms.word], ['nimi', 'elama']);
      await formsRepo.answer(first[0], true);
      await formsRepo.answer(first[1], false);
      expect(await formsRepo.today(), isEmpty);
      final later = DateTime.now().add(const Duration(days: 2));
      expect(await formsRepo.today(now: later), hasLength(2));
      // Once more right: the row is replaced, not added.
      final again = await formsRepo.today(now: later);
      await formsRepo.answer(again.first, true, now: later);
      final rows = await db.select(db.practiceSessions).get();
      expect(rows.where((r) => r.mode == 'forms'), hasLength(2));
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> shot(WidgetTester tester, String name) async {
      expect(tester.takeException(), isNull, reason: name);
      if (_shots == null) return;
      final box = tester
          .renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      await tester.runAsync(() async {
        final png = await (await box.toImage())
            .toByteData(format: ui.ImageByteFormat.png);
        await File('$_shots/$name.png')
            .writeAsBytes(png!.buffer.asUint8List());
      });
    }

    Future<void> show(WidgetTester tester, Widget home) =>
        tester.pumpWidget(RepaintBoundary(
            key: const Key('shot'),
            child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: vaikus.toThemeData(),
                home: home)));

    for (final lang in L10n.modes) {
      testWidgets('drill, card and list ($lang)', (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.runAsync(open);
        addTearDown(() => tester.runAsync(db.close));
        final l = L10n(lang);
        final check = find.text(l.short('Check', 'Kontrolli'));
        final next = find.text(l.short('Next', 'Edasi'));

        await show(tester, FormsScreen(repo: formsRepo, tokens: vaikus, l: l));
        await settle(tester);
        expect(
            find.text(l.t('Nothing to practise now',
                'Praegu pole midagi harjutada')),
            findsOneWidget);

        await tester.runAsync(() => learn(['nimi', 'elama']));
        await tester.pumpWidget(const SizedBox());
        await show(tester, FormsScreen(repo: formsRepo, tokens: vaikus, l: l));
        await settle(tester);
        expect(find.text('nimi'), findsOneWidget);
        await shot(tester, 'f-$lang-1');
        await tester.enterText(find.byType(TextField).at(0), 'nime');
        await tester.enterText(find.byType(TextField).at(1), 'nimet');
        // The letter buttons type into the field in use.
        await tester.tap(find.text('ü'));
        await tester.pump();
        expect(find.text('nimetü'), findsOneWidget);
        await tester.tap(check);
        await settle(tester);
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.byIcon(Icons.cancel), findsOneWidget);
        await shot(tester, 'f-$lang-2');
        await tester.tap(next);
        await settle(tester);
        expect(find.text('elama'), findsOneWidget);
        await shot(tester, 'f-$lang-3');
        for (final (i, x) in ['elada', 'Elan ', 'elasin'].indexed) {
          await tester.enterText(find.byType(TextField).at(i), x);
        }
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
        expect(find.byIcon(Icons.check_circle), findsNWidgets(3));
        await tester.tap(next);
        await settle(tester);
        expect(find.text(l.t('1 of 2 right', 'Õigeid: 1/2')), findsOneWidget);
        final log = await tester.runAsync(() => db.select(db.activityLog).get());
        expect(log!.where((a) => a.detailJson == '{"forms":2}'), hasLength(1));

        // On the back of the card, never on the front.
        await tester.runAsync(
            () => repo.setSetting('vocab_new_per_day', '30'));
        await tester.pumpWidget(const SizedBox());
        await show(tester,
            ReviewScreen(vocab: vocab, tokens: vaikus, l: l, speak: (_) async {}));
        await settle(tester);
        while (find.text('hommik').evaluate().isEmpty) {
          await tester.tap(find.text(l.t('Show answer', 'Näita vastust')));
          await settle(tester);
          await tester.tap(find.text(lang == 'et' ? 'Lihtne' : 'Easy'));
          await settle(tester);
        }
        expect(find.text('hommiku, hommikut'), findsNothing);
        await tester.tap(find.text(l.t('Show answer', 'Näita vastust')));
        await settle(tester);
        expect(find.text('hommiku, hommikut'), findsOneWidget);
        await shot(tester, 'f-$lang-4');

        await tester.pumpWidget(const SizedBox());
        await show(tester,
            VocabScreen(vocab: vocab, tokens: vaikus, l: l, speak: (_) async {}));
        await settle(tester);
        await tester.enterText(find.byType(TextField), 'raamat');
        await settle(tester);
        expect(find.text('book · raamatu, raamatut'), findsOneWidget);
        await shot(tester, 'f-$lang-5');
      });
    }
  });
}
