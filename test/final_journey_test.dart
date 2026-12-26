import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/app.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/exam_dates.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/features/shared/tap_text.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/features/speech/write_tab.dart';
import 'package:rada/features/trail/exam_card.dart';
import 'package:rada/features/trail/exam_sheet.dart';
import 'package:rada/features/vault/full_mock_screen.dart';
import 'package:rada/features/vault/vault_screen.dart';
import 'package:rada/services/export_service.dart';
import 'package:rada/services/tartu_nlp.dart';
import 'package:rada/theme/themes.dart';

import 'day_journey_test.dart' show FakeBar, FakeReminders;
import 'language_help_test.dart' show learnerReply;
import 'support/fake_exam_host.dart';
import 'support/fonts.dart';
import 'support/helpers.dart';
import 'time_journey_test.dart' show FakeAssets;

final _shots = Platform.environment['RADA_SHOTS'];

class SoundFiles extends DataFiles {
  const SoundFiles();
  @override
  Future<SoundFile?> pickSound() async =>
      (name: 'kuulamine.m4a', bytes: Uint8List(4));
}

void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;

  Future<void> start(WidgetTester tester, String lang,
      {Size size = const Size(360, 740)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    repo = Repo(db);
    addTearDown(() => tester.runAsync(db.close));
    await tester.runAsync(() => repo.setSetting('ui_lang', lang));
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
    testWidgets('final 60 days on the home screen ($lang)', (tester) async {
      await start(tester, lang);
      final today = dayOf(DateTime.now());
      await tester.runAsync(() => repo.setExamDate(addDays(today, 50)));
      await tester.pumpWidget(
          framed(RadaApp(db: db, syncConfigured: false)));
      await settle(tester);
      await shot(tester, 'final-$lang-home');

      for (final (days, name) in [(30, 'mocks'), (5, 'week'), (0, 'day'), (-3, 'after')]) {
        await tester.runAsync(() async {
          await repo.setExamDate(addDays(today, days), registered: days < 30);
          for (final (s, pct) in [('kuulamine', 40.0), ('lugemine', 72.0)]) {
            await repo.saveMockResult(
                section: s,
                assetId: 'x',
                given: const [],
                correct: const [],
                pct: pct,
                durationS: 60);
          }
        });
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
            framed(RadaApp(db: db, syncConfigured: false)));
        await settle(tester);
        await shot(tester, 'final-$lang-$name');
      }
      expect(find.textContaining(lang == 'et' ? 'eksam oli' : 'exam was'),
          findsOneWidget);
    });

    testWidgets('grammar check and translation ($lang)', (tester) async {
      await start(tester, lang);
      final asked = <String>[];
      final nlp = TartuNlp(() => MockClient((r) async {
            asked.add(r.url.path);
            return r.url.path == '/grammar'
                ? http.Response.bytes(utf8.encode(learnerReply), 200)
                : http.Response.bytes(
                    utf8.encode(jsonEncode({
                      'result': (jsonDecode(r.body)['text'] as String)
                              .contains(' ')
                          ? 'I am going to school tomorrow with Mari.'
                          : 'tomorrow.'
                    })),
                    200);
          }));
      final config = (await tester.runAsync(() => SpeechConfig.load(repo)))!;
      await tester.pumpWidget(page(Scaffold(
          body: WriteTab(
              repo: repo,
              tokens: vaikus,
              l: L10n(lang),
              config: config,
              nlp: nlp))));
      await settle(tester);
      await tester.enterText(find.byType(TextField),
          'Tere, Mari! 🙂 Ma lähen homme kool.\n\nMul on kaks koer ja ma armastan nende.');
      await settle(tester);
      await tester.ensureVisible(find.byIcon(Icons.spellcheck));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.spellcheck));
      await settle(tester);
      expect(asked, ['/grammar']);
      await tester.ensureVisible(find.byIcon(Icons.playlist_add).last);
      await settle(tester);
      await shot(tester, 'final-$lang-grammar');
      await tester.tap(find.byIcon(Icons.playlist_add).last);
      await settle(tester);
      expect(find.byIcon(Icons.check), findsOneWidget);
      // Fifteen words are a try, not a letter.
      // Its mistakes are kept all the same.
      final rows =
          (await tester.runAsync(() => db.select(db.practiceSessions).get()))!;
      expect([for (final r in rows) r.mode], ['mistake', 'mistake']);

      await tester.pumpWidget(page(Scaffold(
          body: Center(
              child: TapText('Tere! Ma lähen homme Mariga kooli ($lang).',
                  repo: repo, tokens: vaikus, l: L10n(lang), nlp: nlp)))));
      final text = tester.getRect(find.byType(TapText));
      await tester.tapAt(text.centerLeft + const Offset(110, 0));
      await settle(tester);
      expect(find.text('I am going to school tomorrow with Mari.'),
          findsOneWidget);
      await shot(tester, 'final-$lang-translate');
      // Already in the starter deck, so there is nothing to add.
      expect(find.textContaining('homme: '), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tapAt(const Offset(180, 40)); // close
      await settle(tester);
      await tester.tapAt(text.centerLeft + const Offset(190, 0)); // Mariga
      await settle(tester);
      await shot(tester, 'final-$lang-translate-new');
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      expect(find.text('tomorrow'), findsOneWidget);
      await tester.enterText(fields.first, 'hoopistükkis');
      await settle(tester);
      await tester.tap(find.byIcon(Icons.playlist_add));
      await settle(tester);
      final saved = (await tester.runAsync(() => vocabOf(db).all()))!
          .where((c) => c.et == 'hoopistükkis')
          .single;
      expect(saved.exampleEt, 'Ma lähen homme Mariga kooli ($lang).');
      expect(saved.exampleEn, 'I am going to school tomorrow with Mari.');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a full mock from start to finish ($lang)', (tester) async {
      await start(tester, lang);
      final assets = FakeAssets(db);
      final host = FakeExamHost();
      await tester.pumpWidget(page(FullMockScreen(
          repo: repo,
          tokens: vaikus,
          l: L10n(lang),
          assets: assets,
          host: host)));
      await settle(tester);
      await shot(tester, 'final-$lang-papers');
      await tester.tap(find.byIcon(Icons.chevron_right).at(1)); // samples
      await settle(tester);
      await shot(tester, 'final-$lang-parts');

      // Writing: leaving by mistake asks first.
      await tester.tap(find.byIcon(Icons.play_arrow));
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Tere! ' * 45);
      await tester.enterText(find.byType(TextField).last, 'Kallis Mari! ' * 50);
      await settle(tester);
      await shot(tester, 'final-$lang-writing');
      await tester.binding.handlePopRoute();
      await settle(tester);
      await shot(tester, 'final-$lang-writing-leave');
      await tester.tap(find.byType(FilledButton).last); // hand in
      await settle(tester);

      // Listening: no recordings can be reached, so three are left out and
      // the section can still not start without the fourth.
      await tester.tap(find.byIcon(Icons.play_arrow));
      await settle(tester);
      await shot(tester, 'final-$lang-listening');
      final out = find.textContaining(lang == 'et' ? 'Jäta välja' : 'Leave out');
      expect(out, findsNWidgets(4));
      await tester.binding.handlePopRoute(); // nothing typed: no question
      await settle(tester);
      await tester.tap(find.byType(TextButton).first); // leave the part out
      await settle(tester);

      // Reading: all right except one.
      await tester.tap(find.byIcon(Icons.play_arrow));
      await settle(tester);
      const answers = 'CDECDAFAB' 'CB' 'ACBBAACABC' 'CAEIKHDF';
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(answers.length));
      for (var i = 1; i < answers.length; i++) {
        await tester.enterText(fields.at(i), answers[i].toLowerCase());
      }
      await tester.pump();
      await tester.binding.handlePopRoute(); // asks before losing answers
      await settle(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.byType(FilledButton).last); // keep going
      await settle(tester);
      await tester.ensureVisible(find.byIcon(Icons.check));
      await tester.tap(find.byIcon(Icons.check));
      await settle(tester);
      expect(find.text('97%'), findsOneWidget);
      await shot(tester, 'final-$lang-reading');
      await tester.pageBack();
      await settle(tester);

      final skip = find.byType(TextButton);
      await tester.tap(skip.first); // speaking has its own journey test
      await settle(tester);
      await shot(tester, 'final-$lang-result');
      final mock = (await tester.runAsync(repo.fullMocks))!.single;
      expect(mock.finished, isTrue);
      expect(mock.reading!.round(), 97);
      expect(mock.writing, hasLength(2));
    });
  }

  testWidgets('choosing an official exam plans its reminders', (tester) async {
    await start(tester, 'en');
    final reminders = FakeReminders()..allow = true;
    await tester.pumpWidget(
        framed(RadaApp(db: db, syncConfigured: false, reminders: reminders)));
    await settle(tester);
    await tester.tap(find.text('set exam date'));
    await settle(tester);
    final upcoming = examSessions
        .where((s) => !s.date.isBefore(dayOf(DateTime.now())))
        .toList();
    expect(find.byIcon(Icons.radio_button_unchecked),
        findsNWidgets(upcoming.length + 1));
    await shot(tester, 'final-sheet');
    if (upcoming.isEmpty) return; // next year's dates are not known yet
    await tester.tap(find.text(dayText(upcoming.last.date)));
    await settle(tester);
    await tester.ensureVisible(find.text('Jõhvi'));
    await tester.tap(find.text('Jõhvi'));
    await settle(tester);
    await shot(tester, 'final-sheet-chosen');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    final plan = (await tester.runAsync(repo.examPlan))!;
    expect(plan.location, 'Jõhvi');
    expect(plan.consultationDate, upcoming.last.consultationJohvi);
    expect(reminders.planned.last.text, contains('consultation'));

    // Registered: the deadline reminders go, the milestone comes.
    await tester.tap(find.textContaining('exam in'));
    await settle(tester);
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await settle(tester);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(reminders.planned.map((r) => r.text).join(),
        isNot(contains('egist')));
    expect(reminders.planned.last.text, contains('tomorrow'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sheet through 2027: open, closed, none left',
      (tester) async {
    await start(tester, 'both');
    for (final (now, name) in [
      (DateTime(2027, 2, 10), 'feb'),
      (DateTime(2028, 1, 5), 'none'),
    ]) {
      await tester.pumpWidget(page(Scaffold(
          body: ExamSheet(
              key: ValueKey(name),
              plan: null,
              tokens: vaikus,
              l: const L10n('both'),
              now: now))));
      await settle(tester);
      await shot(tester, 'final-sheet-$name');
    }
  });

  testWidgets('the card of the March exam, from December to February',
      (tester) async {
    await start(tester, 'both');
    await tester.runAsync(() => repo.setExamDate(DateTime(2027, 3, 7)));
    final plan = (await tester.runAsync(repo.examPlan))!;
    for (final (now, name, text) in [
      (DateTime(2026, 12, 25), 'dec', '1.1'),
      (DateTime(2027, 1, 5), 'open', '1.2'),
      (DateTime(2027, 1, 28), 'last', '1.2'),
      (DateTime(2027, 2, 10), 'closed', 'closed'),
    ]) {
      expect(ExamCard.needed(plan, now), isTrue);
      await tester.pumpWidget(page(Scaffold(
          body: SingleChildScrollView(
              child: ExamCard(
                  plan: plan,
                  now: now,
                  done: const {},
                  readiness: null,
                  tokens: vaikus,
                  l: const L10n('both'),
                  onRegistered: () {},
                  onChange: () {},
                  onFullMock: () {},
                  onTask: (_) {})))));
      await settle(tester);
      expect(find.textContaining(text), findsWidgets);
      await shot(tester, 'final-march-$name');
    }
  });

  testWidgets('the registration deadline sits in the Mac menu bar',
      (tester) async {
    await start(tester, 'en');
    final now = DateTime.now();
    final next = examSessions.where((s) => s.date.isAfter(now)).firstOrNull;
    if (next == null) return;
    await tester.runAsync(() => repo.setExamDate(next.date));
    final open = {RegistrationStage.open, RegistrationStage.lastDays}.contains(
        registrationStage(
            now: now,
            exam: next.date,
            deadline: next.deadline,
            registered: false));
    final bar = FakeBar();
    await tester.pumpWidget(
        framed(RadaApp(db: db, syncConfigured: false, menuBar: bar)));
    await settle(tester);
    expect(bar.lines, hasLength(open ? 3 : 2));
  });

  testWidgets('vault on a phone and on a Mac', (tester) async {
    for (final (size, name) in [
      (const Size(360, 740), 'phone'),
      (const Size(1200, 800), 'mac')
    ]) {
      await start(tester, 'both', size: size);
      await tester.pumpWidget(page(VaultScreen(
          key: ValueKey(name),
          repo: repo,
          tokens: vaikus,
          l: const L10n('both'),
          files: const SoundFiles())));
      await settle(tester);
      await shot(tester, 'final-vault-$name');
    }
  });
}
