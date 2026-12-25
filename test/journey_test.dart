import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/app.dart';
import 'package:rada/data/db.dart';

import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/features/speech/correction_list.dart';
import 'package:rada/features/vocab/review_screen.dart';
import 'package:rada/features/vocab/vocab_screen.dart';
import 'package:rada/theme/themes.dart';

import 'support/fonts.dart';
import 'support/helpers.dart';

void main() {
  late RadaDb db;
  setUpAll(loadFonts);

  Future<void> start(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
  }

  for (final (name, size) in [
    ('phone', const Size(360, 740)),
    ('desktop', const Size(1200, 800)),
  ]) {
    for (final mode in L10n.modes) {
      testWidgets('home shows the day on $name in "$mode"', (tester) async {
        await start(tester, size);
        await tester
            .runAsync(() => vocabOf(db).repo.setSetting('ui_lang', mode));
        await tester.pumpWidget(RadaApp(db: db, syncConfigured: false));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Keeleklikk 1 — Hello!'), findsOneWidget);
        final ready = find
            .textContaining(mode == 'et' ? 'Eksamivalmidus' : 'Exam readiness');
        await tester.scrollUntilVisible(ready, 150,
            scrollable: find.byType(Scrollable).first);
        expect(ready, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('home → words → full session → quest done', (tester) async {
    await start(tester, const Size(360, 740));
    await tester.runAsync(() async {
      final repo = vocabOf(db).repo;
      await repo.setSetting('ui_lang', 'en');
      await repo.setSetting('vocab_new_per_day', '5');
    });
    await tester.pumpWidget(RadaApp(db: db, syncConfigured: false));
    await settle(tester);
    expect(find.text('5 words to review'), findsOneWidget);

    await tester.tap(find.text('5 words to review'));
    await settle(tester);
    await tester.tap(find.text('Review 5 words'));
    await settle(tester);

    expect(find.text('tere'), findsOneWidget);
    expect(find.text('hello'), findsNothing); // answer stays hidden
    await tester.tap(find.text('Show answer'));
    await settle(tester);
    expect(find.text('hello'), findsOneWidget);

    // Good = seen again this sitting; Easy = finished for today.
    await tester.tap(find.text('Good'));
    await settle(tester);
    var answers = 1;
    while (find.text('Done for today').evaluate().isEmpty) {
      expect(answers, lessThan(12));
      await tester.tap(find.text('Show answer'));
      await settle(tester);
      await tester.tap(find.text('Easy'));
      await settle(tester);
      answers++;
    }
    expect(answers, 6);
    expect(find.text('6 of 6 answers remembered'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await settle(tester);
    expect(find.text('All done for today'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Words done for today'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard review with undo; no sound is explained',
      (tester) async {
    await start(tester, const Size(1200, 800));
    final vocab = vocabOf(db);
    await tester.pumpWidget(MaterialApp(
      theme: vaikus.toThemeData(),
      home: ReviewScreen(
        vocab: vocab,
        tokens: vaikus,
        l: const L10n('en'),
        speak: (_) async => throw Exception('offline'),
      ),
    ));
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await settle(tester);
    expect(find.textContaining('No sound'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.digit3); // hidden: ignored
    await settle(tester);
    expect(find.text('tere'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await settle(tester);
    expect(find.text('tere'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await settle(tester);
    expect(find.text('tere'), findsOneWidget);
    final s = await tester.runAsync(vocab.stats);
    expect(s!.learned, 0);
  });

  testWidgets('add, find and remove a word', (tester) async {
    await start(tester, const Size(360, 740));
    await tester.pumpWidget(MaterialApp(
      theme: vaikus.toThemeData(),
      home: VocabScreen(
          vocab: vocabOf(db),
          tokens: vaikus,
          l: const L10n('en'),
          speak: (_) async {}),
    ));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.add));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Eesti'), 'kassikuld');
    await tester.enterText(find.widgetWithText(TextField, 'English'), 'pyrite');
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Search'), 'kassikuld');
    await settle(tester);
    expect(find.widgetWithText(ListTile, 'kassikuld'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'kassikuld'));
    await settle(tester);
    await tester.tap(find.text('Remove'));
    await settle(tester);
    expect(find.widgetWithText(ListTile, 'kassikuld'), findsNothing);
    expect(find.textContaining('Removed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tutor correction becomes a "fix this" card', (tester) async {
    await start(tester, const Size(360, 740));
    final vocab = vocabOf(db);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CorrectionList(
          corrections: const [
            Correction('Ma lähen kool', 'Ma lähen kooli', 'case')
          ],
          vocab: vocab,
          tokens: vaikus,
          l: const L10n('en'),
          verified: false,
        ),
      ),
    ));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.playlist_add));
    await settle(tester);
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: ReviewScreen(
          vocab: vocab,
          tokens: vaikus,
          l: const L10n('en'),
          speak: (_) async {}),
    ));
    await settle(tester);
    expect(find.text('Fix this sentence'), findsOneWidget);
    expect(find.text('Ma lähen kooli'), findsNothing);
    expect(find.byIcon(Icons.volume_up), findsNothing); // would give it away
    await tester.tap(find.text('Show answer'));
    await settle(tester);
    expect(find.text('Ma lähen kooli'), findsOneWidget);
    expect(find.textContaining('not verified'), findsOneWidget);
  });
}
