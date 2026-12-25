import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/app.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/features/vocab/review_screen.dart';
import 'package:rada/features/vocab/vocab_screen.dart';
import 'package:rada/theme/themes.dart';

import 'support/fonts.dart';
import 'support/helpers.dart';

/// Set RADA_SHOTS to a folder to keep a picture of every step.
final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late VocabRepo vocab;

  Future<void> start(WidgetTester tester, String lang) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      db = await seededDb();
      vocab = vocabOf(db);
      await Repo(db).setSetting('ui_lang', lang);
    });
    addTearDown(() => tester.runAsync(db.close));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    if (_shots == null) return;
    final box = tester
        .renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await tester.runAsync(() async {
      final png = await (await box.toImage())
          .toByteData(format: ui.ImageByteFormat.png);
      await File('$_shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  Future<void> show(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(RepaintBoundary(
        key: const Key('shot'),
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: vaikus.toThemeData(),
            home: home)));
    await settle(tester);
  }

  Widget words(String lang) => VocabScreen(
      vocab: vocab, tokens: vaikus, l: L10n(lang), speak: (_) async {});

  Future<DeckStats> stats(WidgetTester tester) async =>
      (await tester.runAsync(vocab.stats))!;

  for (final lang in L10n.modes) {
    final et = lang == 'et';

    testWidgets('the quick check, and changing your mind ($lang)',
        (tester) async {
      await start(tester, lang);
      await show(tester, words(lang));
      final entry = find.text(
          et ? 'Märgi sõnad, mida juba tead' : 'Mark words you know already');
      await settleUntil(tester, entry);
      await shot(tester, 'known-$lang-1-words');
      await tester.tap(entry);
      await settle(tester);
      await settleUntil(tester, find.text('tere'));
      await shot(tester, 'known-$lang-2-ask');
      await tester.tap(find.textContaining(et ? 'Näita tähendust' : 'Show the meaning'));
      await settle(tester);
      await shot(tester, 'known-$lang-3-meaning');

      // A double tap answers for one word only.
      await tester.tap(find.byType(FilledButton));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.tap(find.byType(FilledButton));
      await settle(tester);
      expect((await stats(tester)).claimed, 1);
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byType(OutlinedButton));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.textContaining(
              et ? 'Tuttavaid: 1 · õppida: 1' : 'Known: 1 · to learn: 1'),
          findsOneWidget);
      await shot(tester, 'known-$lang-4-count');
      // Both back, then the first one known again, by keys.
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byIcon(Icons.undo));
        await settle(tester);
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('tere'), findsOneWidget);
      final none = await stats(tester);
      expect((none.claimed, none.unchecked), (0, 4360));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
      expect((await stats(tester)).claimed, 1);

      await tester.pageBack();
      await settle(tester);
      await settleUntil(tester,
          find.textContaining(et ? 'on märgitud tuttavaks' : 'marked as known'));
      await shot(tester, 'known-$lang-5-back');

      final chip = find.text(et ? 'Tuttavad' : 'Known before');
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await settle(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await settle(tester);
      await shot(tester, 'known-$lang-6-list');
      await tester.tap(find.text('tere'));
      await settle(tester);
      await shot(tester, 'known-$lang-7-window');
      await tester.tap(find.textContaining(et ? 'Õpin seda siiski' : 'Learn it after all'));
      await settle(tester);
      expect((await stats(tester)).claimed, 0);
      expect((await tester.runAsync(vocab.session))!.first.et, 'tere');
    });

    testWidgets('known already, in a review ($lang)', (tester) async {
      await start(tester, lang);
      await show(
          tester,
          ReviewScreen(
              vocab: vocab,
              tokens: vaikus,
              l: L10n(lang),
              speak: (_) async {}));
      final known =
          find.textContaining(et ? 'Tean seda sõna juba' : 'I know this word already');
      await settleUntil(tester, known);
      await shot(tester, 'known-$lang-8-review');
      await tester.tap(known);
      await settle(tester);
      expect(find.text('tere'), findsNothing);
      final st = await stats(tester);
      expect((st.claimed, st.fresh), (1, 10));
      await tester.tap(find.byIcon(Icons.undo));
      await settle(tester);
      expect(find.text('tere'), findsOneWidget);
      expect((await stats(tester)).claimed, 0);

      // Ten places, still ten words after knowing one.
      await tester.tap(known);
      await settle(tester);
      for (var i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        if (i == 0) await shot(tester, 'known-$lang-9-answer');
        await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
        await settle(tester);
      }
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.textContaining(et ? '10 vastusest 10' : '10 of 10 answers'),
          findsOneWidget);
      await shot(tester, 'known-$lang-10-done');
    });

    testWidgets('back after a break ($lang)', (tester) async {
      await start(tester, lang);
      await tester.runAsync(() => afterBreak(vocab, 300));
      await tester.pumpWidget(RepaintBoundary(
          key: const Key('shot'),
          child: RadaApp(db: db, syncConfigured: false)));
      await settle(tester);
      await settleUntil(tester,
          find.textContaining(et ? '50 sõna korrata' : '50 words to review'));
      await show(tester, words(lang));
      final all = find.text(et ? 'Korda kõik kohe' : 'Do them all now');
      await settleUntil(tester, all);
      expect(find.textContaining('250'), findsOneWidget);
      await shot(tester, 'break-$lang-1');
      await tester.tap(all);
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      expect((await stats(tester)).due, 49);

      await tester.runAsync(() async {
        for (final c in await vocab.session(everything: true)) {
          await vocab.grade(
              c, Grade.good, outcomes(c.srs, DateTime.now())[Grade.good]!);
        }
      });
      await show(tester, words(lang));
      await settleUntil(tester,
          find.textContaining(et ? 'Kõik on korratud' : 'You have caught up'));
      expect(all, findsNothing);
      final promise = find.textContaining(
          et ? 'Uued sõnad tulevad jälle homme' : 'New words come again tomorrow');
      expect(promise, findsOneWidget);
      // Nobody who wants no new words is promised any.
      await tester.runAsync(
          () => vocab.repo.setSetting('vocab_new_per_day', '0'));
      await show(tester, words(lang));
      await settleUntil(tester,
          find.textContaining(et ? 'Kõik on korratud' : 'You have caught up'));
      expect(promise, findsNothing);
      await shot(tester, 'break-$lang-2-after');
    });
  }
}
