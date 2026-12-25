import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/features/shared/tap_text.dart';
import 'package:rada/features/vocab/vocab_screen.dart';
import 'package:rada/app.dart';
import 'package:rada/services/tartu_nlp.dart';
import 'package:rada/theme/themes.dart';

import 'support/fonts.dart';
import 'support/helpers.dart';

/// Set RADA_SHOTS to a folder to keep a picture of every step.
final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;

  Future<void> start(WidgetTester tester, String lang) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      db = await seededDb();
      repo = Repo(db);
      await repo.setSetting('ui_lang', lang);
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

  Widget framed(Widget child) =>
      RepaintBoundary(key: const Key('shot'), child: child);
  Widget page(Widget home) => framed(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: vaikus.toThemeData(),
      home: home));

  for (final lang in L10n.modes) {
    testWidgets('words bar, word list and a tapped word ($lang)',
        (tester) async {
      await start(tester, lang);
      final l = L10n(lang);

      await tester.pumpWidget(framed(RadaApp(db: db, syncConfigured: false)));
      await settle(tester);
      final note = find.textContaining(lang == 'et' ? 'Joon näitab' : 'The line marks A2');
      await tester.scrollUntilVisible(note, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 250));
      await settle(tester);
      expect(find.text('0/4338'), findsOneWidget);
      await shot(tester, 'cw-$lang-1-bar');

      final vocab = vocabOf(db);
      await tester.pumpWidget(page(VocabScreen(
          vocab: vocab, tokens: vaikus, l: l, speak: (_) async {})));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'arbuus');
      await settle(tester);
      await settleUntil(tester, find.text('watermelon · arbuusi, arbuusi'));
      expect(find.text('watermelon · arbuusi, arbuusi'), findsOneWidget);
      await shot(tester, 'cw-$lang-2-list');
      // A B1 word with its forms.
      await tester.enterText(find.byType(TextField), 'nõukogu');
      await settle(tester);
      expect(find.textContaining('nõukogu, nõukogu'), findsOneWidget);
      await shot(tester, 'cw-$lang-2-b1');
      await tester.tap(find.byIcon(Icons.info_outline));
      await settle(tester);
      expect(find.textContaining('CC BY 4.0'), findsOneWidget);
      await shot(tester, 'cw-$lang-3-about');

      final nlp = TartuNlp(
          () => MockClient((r) async => http.Response('{"result":"It is blue."}', 200)));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page(Scaffold(
          body: Center(
              child: TapText('arbuus',
                  repo: repo, tokens: vaikus, l: l, nlp: nlp)))));
      await tester.tap(find.byType(TapText));
      await settle(tester);
      await settleUntil(tester, find.text('arbuus: watermelon'));
      expect(find.text('arbuus: watermelon'), findsOneWidget);
      await shot(tester, 'cw-$lang-4-tap');
      await tester.tap(find.byIcon(Icons.playlist_add));
      await settleUntil(tester, find.byIcon(Icons.check_circle));
      expect(find.byIcon(Icons.playlist_add), findsNothing);
      await shot(tester, 'cw-$lang-5-next');
      final next = (await tester.runAsync(vocab.session))!;
      expect(next.first.et, 'arbuus');
      final all = (await tester.runAsync(vocab.all))!;
      expect(all.where((c) => c.et == 'arbuus'), hasLength(1));

      // A B1 word is far off as well, so it can be added too.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page(Scaffold(
          body: Center(
              child: TapText('nõukogu',
                  repo: repo, tokens: vaikus, l: l, nlp: nlp)))));
      await tester.tap(find.byType(TapText));
      await settle(tester);
      await settleUntil(tester, find.byIcon(Icons.playlist_add));
      expect(find.byIcon(Icons.playlist_add), findsOneWidget);
    });

    testWidgets('a pace for the exam, and a word Rada has already ($lang)',
        (tester) async {
      await start(tester, lang);
      final l = L10n(lang), vocab = vocabOf(db);
      final et = lang == 'et';
      final exam = addDays(dayOf(DateTime.now()), 180);
      await tester.runAsync(() async {
        await repo.setExamDate(exam);
      });
      await tester.pumpWidget(page(VocabScreen(
          vocab: vocab, tokens: vaikus, l: l, speak: (_) async {})));
      final seen = find.textContaining(et ? 'Kõik sõnad nähtud' : 'All words seen');
      await settleUntil(tester, seen);
      expect(seen, findsOneWidget);
      // 4,360 words in 150 days are 30 a day.
      final change = find.text(et ? 'Vali 30 päevas' : 'Switch to 30 a day');
      expect(change, findsOneWidget);
      await shot(tester, 'pace-$lang-1');
      await tester.tap(change);
      await settleUntil(tester,
          find.textContaining(et ? 'Jõuad kõik läbi' : 'On pace'));
      expect(await tester.runAsync(vocab.newPerDay), 30);
      expect(change, findsNothing);
      await shot(tester, 'pace-$lang-2-on');

      await tester.tap(find.byIcon(Icons.add));
      await settle(tester);
      final word = find.widgetWithText(TextField, 'Eesti');
      await tester.enterText(word, 'omet');
      await settle(tester);
      expect(find.byIcon(Icons.playlist_add), findsNothing);
      await tester.enterText(word, 'Ometi');
      await settle(tester);
      expect(find.textContaining('ometi: yet'), findsOneWidget);
      await shot(tester, 'pace-$lang-3-known');
      await tester.tap(find.byIcon(Icons.playlist_add));
      await settleUntil(tester, find.byType(SnackBar));
      expect(find.byType(AlertDialog), findsNothing);
      await shot(tester, 'pace-$lang-4-next');
      final cards = (await tester.runAsync(vocab.all))!;
      expect(cards.where((c) => c.et.toLowerCase() == 'ometi'), hasLength(1));
      expect((await tester.runAsync(vocab.session))!.first.et, 'ometi');

      // The exam in half that time: too many, and it says so.
      await tester.runAsync(() async {
        await repo.setExamDate(addDays(dayOf(DateTime.now()), 72));
        await repo.setSetting('vocab_new_per_day', '10');
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page(VocabScreen(
          vocab: vocab, tokens: vaikus, l: l, speak: (_) async {})));
      await settleUntil(tester, seen);
      expect(find.textContaining('104'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^(Switch to|Vali) \d')), findsNothing);
      await shot(tester, 'pace-$lang-5-many');
    });
  }
}
