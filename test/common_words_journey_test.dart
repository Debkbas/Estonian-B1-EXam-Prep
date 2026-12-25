import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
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
      await settleUntil(tester, find.text('watermelon'));
      expect(find.text('watermelon'), findsOneWidget);
      await shot(tester, 'cw-$lang-4-tap');
      await tester.tap(find.byIcon(Icons.playlist_add));
      await settle(tester);
      final next = (await tester.runAsync(vocab.session))!;
      expect(next.first.et, 'arbuus');
      expect(next.where((c) => c.et == 'arbuus'), hasLength(1));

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
  }
}
