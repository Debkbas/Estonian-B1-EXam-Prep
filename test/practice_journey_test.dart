import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/app.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/final_stretch.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/listening.dart';
import 'package:rada/domain/missions.dart';
import 'package:rada/features/practice/drill_screen.dart';
import 'package:rada/features/practice/exercises_screen.dart';
import 'package:rada/features/practice/listening_task_screen.dart';
import 'package:rada/features/practice/mission_screen.dart';
import 'package:rada/features/practice/missions_screen.dart';
import 'package:rada/features/practice/mistakes_screen.dart';
import 'package:rada/features/practice/reading_task_screen.dart';
import 'package:rada/features/shared/tap_text.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/features/speech/voice_panel.dart';
import 'package:rada/features/trail/practice_card.dart';
import 'package:rada/features/trail/progress_screen.dart';
import 'package:rada/services/llm_service.dart';
import 'package:rada/services/piper_voice.dart';
import 'package:rada/services/tartu_nlp.dart';
import 'package:rada/services/tts_service.dart';
import 'package:rada/theme/themes.dart';

import 'practice_test.dart' show Script;
import 'support/fonts.dart';
import 'support/helpers.dart';

final _shots = Platform.environment['RADA_SHOTS'];

class FakeTts implements TtsService {
  bool works = true;
  @override
  Future<String> synthesize(String text,
          {String voice = 'mari', double speed = 1}) async =>
      works ? '$voice|$speed|$text' : throw TtsException('down');
}

/// Each sound lasts a second.
class FakeSpeaker extends Speaker {
  final FakeTts fake;
  final List<String> played = [];
  FakeSpeaker(this.fake) : super(fake);
  @override
  Future<void> playFile(String path) async {
    played.add(path);
    await Future<void>.delayed(const Duration(seconds: 1));
  }

  @override
  Future<void> stop() async {}
}

class FakeConfig extends SpeechConfig {
  @override
  final LlmService llm;
  final bool ready;
  FakeConfig(this.llm, {this.ready = true})
      : super(
            sttUrl: '',
            llmMode: 'cloud',
            lmstudioUrl: '',
            lmstudioModel: '',
            anthropicKey: '',
            anthropicModel: '',
            ttsVoice: 'mari');
  @override
  Future<bool> llmReady() async => ready;
}

void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;
  late PracticeRepo practice;
  late FakeSpeaker speaker;

  Future<void> start(WidgetTester tester, String lang,
      {Size size = const Size(360, 740)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    repo = Repo(db);
    practice = PracticeRepo(repo, (a) async => seedFile(a.split('/').last));
    speaker = FakeSpeaker(FakeTts());
    addTearDown(() => tester.runAsync(db.close));
    // No offline voice installed, and a microphone that is never used.
    final empty = Directory.systemTemp.createTempSync('rada_test');
    addTearDown(() => empty.deleteSync(recursive: true));
    for (final (channel, answer) in [
      ('plugins.flutter.io/path_provider', empty.path),
      ('com.llfbandit.record/messages', null),
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(channel), (_) async => answer);
    }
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

  Widget page(Widget home) => RepaintBoundary(
      key: const Key('shot'),
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: vaikus.toThemeData(),
          home: home));

  /// Database work is real, everything else runs on the test clock.
  Future<void> settle(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> reveal(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 120,
        scrollable: find
            .byWidgetPredicate((w) =>
                w is Scrollable && w.axisDirection == AxisDirection.down)
            .first);
    await tester.pump();
  }

  const found = [
    Correction('Mul on kaks koer.', 'Mul on kaks koera.', 'partitive after a number'),
    Correction('Ostsin kolm raamatud.', 'Ostsin kolm raamatut.', ''),
    Correction('Homme ma lähen tööle.', 'Homme lähen ma tööle.', 'word order'),
    Correction('Ma ei lähen koju.', 'Ma ei lähe koju.', 'negation'),
  ];

  for (final lang in L10n.modes) {
    testWidgets('mistakes: profile, drills, dismiss ($lang)', (tester) async {
      await start(tester, lang);
      final l = L10n(lang);
      final mistakes = MistakeRepo(repo);
      Widget screen() => page(MistakesScreen(
          repo: mistakes, tokens: vaikus, l: l, key: UniqueKey()));
      await tester.pumpWidget(screen());
      await settle(tester);
      await shot(tester, 'p-$lang-1-empty');

      await tester.runAsync(() async {
        await mistakes.collect(found.take(3).toList(),
            source: 'letter', verified: true);
        await mistakes.collect(found.skip(3).toList(),
            source: 'letter', verified: false);
      });
      await tester.pumpWidget(screen());
      await settle(tester);
      await tester.tap(find.text(l.t('After a number', 'Arvsõna järel')));
      await settle(tester);
      await shot(tester, 'p-$lang-2-profile');

      // Remove one, and take that back.
      final remove = find.byTooltip(
          l.t('Not a mistake: remove', 'See polnud viga: eemalda'));
      expect(remove, findsNWidgets(2));
      await tester.tap(remove.first);
      await settle(tester, 12);
      expect(remove, findsOneWidget);
      await tester.tap(find.text(l.short('Undo', 'Võta tagasi')));
      await settle(tester, 12);
      expect(remove, findsNWidgets(2));
      ScaffoldMessenger.of(tester.element(remove.first)).clearSnackBars();
      await settle(tester, 12);

      await tester.tap(find.text(l.short('Practise', 'Harjuta')));
      await settle(tester, 10);
      // The kind that happens most comes first.
      expect(find.text(l.t('After a number', 'Arvsõna järel')), findsWidgets);
      await tester.enterText(find.byType(TextField), 'valesti');
      await tester.pump();
      await tester.tap(find.text(l.short('Check', 'Kontrolli')));
      await settle(tester);
      await shot(tester, 'p-$lang-3-wrong');
      await tester.tap(find.text(l.short('Next', 'Edasi')));
      await settle(tester);

      final answers = {for (final c in found) c.corrected};
      for (var i = 1; i < 4; i++) {
        final field = find.byType(TextField);
        if (field.evaluate().isNotEmpty) {
          final text = tester
              .widgetList<Text>(find.byType(Text))
              .map((w) => w.textSpan?.toPlainText() ?? '')
              .firstWhere((s) => s.contains('_____'));
          final parts = text.split('_____');
          final a = answers.firstWhere(
              (a) => a.startsWith(parts[0]) && a.endsWith(parts[1]));
          await tester.enterText(field,
              a.substring(parts[0].length, a.length - parts[1].length));
          await tester.pump();
        } else {
          await shot(tester, 'p-$lang-4-order');
          for (final w in ['Homme', 'lähen', 'ma', 'tööle']) {
            await tester.tap(find.widgetWithText(ActionChip, w));
            await tester.pump();
          }
        }
        await tester.tap(find.text(l.short('Check', 'Kontrolli')));
        await settle(tester);
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        await shot(tester, 'p-$lang-5-right$i');
        await tester.tap(find.text(l.short('Next', 'Edasi')));
        await settle(tester);
      }
      expect(find.text(l.t('3 of 4 right', 'Õigeid: 3/4')), findsOneWidget);
      await tester.tap(find.text(l.short('Close', 'Sulge')));
      await settle(tester, 10);
      expect(find.text(l.t('Nothing to practise today',
          'Täna pole midagi harjutada')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('listening: hear twice, answer, read ($lang)', (tester) async {
      await start(tester, lang);
      final l = L10n(lang);
      await tester.pumpWidget(page(ExercisesScreen(
          skill: Skill.listening,
          repo: practice,
          tokens: vaikus,
          l: l,
          config: FakeConfig(Script([]), ready: false),
          speaker: speaker)));
      await settle(tester);
      await shot(tester, 'l-$lang-1-list');
      await tester.tap(find.text(l.short('Write one', 'Kirjuta')));
      await settle(tester);
      expect(find.textContaining(lang == 'et' ? 'Mudelit' : 'No model'),
          findsOneWidget);

      await reveal(tester, find.text('Ilmateade'));
      await tester.tap(find.text('Ilmateade'));
      await settle(tester, 10);
      await shot(tester, 'l-$lang-2-questions');
      await tester.tap(find.byIcon(Icons.play_arrow));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(l.t('Listening 1 of 2', 'Kuulamine 1/2')),
          findsOneWidget);
      // Stopped in the middle, it starts this round again.
      await tester.tap(find.byIcon(Icons.stop));
      await tester.pump(const Duration(seconds: 3));
      expect(speaker.played, hasLength(1));
      await tester.tap(find.byIcon(Icons.play_arrow));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(speaker.played, hasLength(11));
      expect(find.text(l.t('Heard twice', 'Kuulatud kaks korda')),
          findsOneWidget);

      for (final o in [
        'Paistab päike',
        'Tuul on tugev',
        'Ilm ei muutu',
        'Autojuhid'
      ]) {
        await reveal(tester, find.text(o));
        await tester.tap(find.text(o));
        await tester.pump();
      }
      // The text must not show before the answers are in.
      expect(find.textContaining('Tere hommikust'), findsNothing);
      await reveal(tester, find.text(l.short('Check', 'Kontrolli')));
      await tester.tap(find.text(l.short('Check', 'Kontrolli')));
      await settle(tester, 10);
      expect(find.text(l.t('3 of 4 right', 'Õigeid: 3/4')), findsOneWidget);
      await shot(tester, 'l-$lang-3-result');
      await reveal(tester, find.textContaining('Homme läheb ilm'));
      await shot(tester, 'l-$lang-4-text');
      await tester.tap(find.byIcon(Icons.volume_up_outlined).first);
      await tester.pump(const Duration(seconds: 2));
      expect(speaker.played, hasLength(12));
      await tester.tap(find.text(l.short('Close', 'Sulge')));
      await settle(tester, 10);
      expect(find.text('3/4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mission: phrases, rehearsal, for real ($lang)',
        (tester) async {
      await start(tester, lang);
      final l = L10n(lang);
      final llm = Script([
        'Kas palavikku ka on?\n---\nMul on nohu ja pea valus → Mul on nohu ja pea valutab (verb)',
        'Võtke kolm korda päevas. --- ✓',
        'Palun! Head päeva!\n--- ✓',
      ]);
      await tester.pumpWidget(page(MissionsScreen(
          repo: practice,
          tokens: vaikus,
          l: l,
          config: FakeConfig(llm),
          speaker: speaker)));
      await settle(tester);
      await shot(tester, 'm-$lang-1-list');
      final title = l.t('At the pharmacy', 'Apteegis');
      await reveal(tester, find.text(title));
      await tester.tap(find.text(title));
      await settle(tester, 10);
      await shot(tester, 'm-$lang-2-mission');
      await tester.tap(find.byIcon(Icons.playlist_add).first);
      await settle(tester);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.tap(find.byIcon(Icons.volume_up_outlined).first);
      await tester.pump(const Duration(seconds: 2));
      expect(speaker.played.single, contains('Mul on nohu'));

      await reveal(tester, find.byIcon(Icons.forum_outlined));
      await tester.tap(find.byIcon(Icons.forum_outlined));
      await settle(tester, 10);
      expect(find.text('Tere! Kuidas ma teid aidata saan?'), findsOneWidget);
      for (final s in ['Tere! Mul on nohu ja pea valus.', 'Ei ole.', 'Aitäh!']) {
        await tester.enterText(find.byType(TextField), s);
        await tester.tap(find.byIcon(Icons.send));
        await settle(tester, 10);
      }
      await tester.pump(const Duration(seconds: 2));
      expect(llm.asked.first, contains('a pharmacist'));
      expect(llm.asked.first, contains('Kuidas ma teid aidata saan?'));
      await shot(tester, 'm-$lang-3-rehearsal');
      await tester.pageBack();
      await settle(tester, 10);
      final after = await tester.runAsync(practice.missions);
      expect(after!.firstWhere((m) => m.mission.id == 'apteek').rehearsed,
          isTrue);
      expect((await tester.runAsync(MistakeRepo(repo).all))!.single.source,
          'mission');

      final did = find.byIcon(Icons.flag_outlined);
      await reveal(tester, did);
      await tester.tap(did);
      await tester.pump();
      final outcome = find.text(l.t('Managed, with gaps', 'Sain hakkama'));
      await reveal(tester, outcome);
      await tester.tap(outcome);
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'Kiire jutt!');
      final save = find.text(l.short('Save', 'Salvesta'));
      await reveal(tester, save);
      await shot(tester, 'm-$lang-4-report');
      await tester.tap(save);
      await settle(tester, 10);
      await reveal(tester, find.textContaining('Kiire jutt!'));
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await settle(tester, 10);
      expect(find.text(l.t('Done for real: 1×', 'Päriselt tehtud: 1×')),
          findsOneWidget);
    });

    testWidgets('practice on the home screen ($lang)', (tester) async {
      await start(tester, lang);
      await tester.runAsync(() async {
        await MistakeRepo(repo)
            .collect(found, source: 'letter', verified: true);
        final m = (await practice.missions()).first.mission;
        await practice.report(m, Outcome.well, '');
      });
      await tester.pumpWidget(RepaintBoundary(
          key: const Key('shot'), child: RadaApp(db: db, syncConfigured: false)));
      await settle(tester, 20);
      await shot(tester, 'h-$lang-top');
      await reveal(tester, find.byType(PracticeCard));
      await Scrollable.ensureVisible(
          tester.element(find.byType(PracticeCard)), alignment: .4);
      await settle(tester);
      final l = L10n(lang);
      expect(find.text(l.t('4 to practise today', 'Täna harjutada: 4')),
          findsOneWidget);
      expect(find.text(l.t('At the market or shop', 'Turul või poes')),
          findsOneWidget);
      await shot(tester, 'h-$lang');
      Finder inPractice(IconData icon) => find.descendant(
          of: find.byType(PracticeCard), matching: find.byIcon(icon));
      await tester.tap(inPractice(Icons.rule));
      await settle(tester, 15);
      expect(find.byType(MistakesScreen), findsOneWidget);
      await tester.pageBack();
      await settle(tester, 15);
      await tester.tap(inPractice(Icons.headphones));
      await settle(tester, 15);
      expect(find.byType(ExercisesScreen), findsOneWidget);
      await tester.pageBack();
      await settle(tester, 15);
      await reveal(tester, find.byIcon(Icons.show_chart));
      await tester.ensureVisible(find.byIcon(Icons.show_chart));
      await settle(tester);
      await shot(tester, 'h-$lang-ready');
      await tester.tap(find.byIcon(Icons.show_chart));
      await settle(tester, 15);
      expect(find.byType(ProgressScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (lang, size) in const [
    ('both', Size(360, 740)),
    ('et', Size(360, 740)),
    ('en', Size(1200, 800)),
  ]) {
    testWidgets('reading: answer, then look words up ($lang)', (tester) async {
      await start(tester, lang, size: size);
      final l = L10n(lang);
      await tester.pumpWidget(page(ExercisesScreen(
          skill: Skill.reading,
          repo: practice,
          tokens: vaikus,
          l: l,
          config: FakeConfig(Script([])),
          speaker: speaker)));
      await settle(tester);
      expect(find.byType(VoicePanel), findsNothing);
      await shot(tester, 'rd-$lang-1-list');
      await reveal(tester, find.text('Kutse suvilasse'));
      await tester.tap(find.text('Kutse suvilasse'));
      await settle(tester, 10);
      expect(find.byType(ReadingTaskScreen), findsOneWidget);
      await shot(tester, 'rd-$lang-2-text');
      final check = find.text(l.short('Check', 'Kontrolli'));
      final questions = find.byType(Scrollable).last;
      for (final o in [
        'Tema poeg oli haige',
        'Mängitakse toas',
        'Soojad riided',
        'Autoga', // wrong
        'Enne neljapäeva'
      ]) {
        await tester.scrollUntilVisible(find.text(o), 80,
            scrollable: questions);
        await tester.tap(find.text(o));
        await tester.pump();
      }
      await tester.scrollUntilVisible(check, 80, scrollable: questions);
      expect(find.byType(TapText), findsNothing);
      await shot(tester, 'rd-$lang-3-answered');
      await tester.tap(check);
      await settle(tester, 10);
      expect(find.text(l.t('4 of 5 right', 'Õigeid: 4/5')), findsOneWidget);
      expect(find.byType(TapText), findsWidgets);
      await shot(tester, 'rd-$lang-4-result');
      await tester.tap(find.text(l.short('Close', 'Sulge')));
      await settle(tester, 10);
      expect(find.text('4/5'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final counted = await tester
          .runAsync(() => repo.practiceSince(DateTime(2020)));
      expect(counted![PlanTask.reading], 1);
      expect(counted[PlanTask.listening], 0);
    });
  }

  testWidgets('a new exercise is written, checked and opened', (tester) async {
    await start(tester, 'both', size: const Size(1100, 760));
    final task = {
      'title': 'Bussis',
      'lines': [
        for (var i = 0; i < 8; i++)
          {
            'voice': i.isEven ? 'f' : 'm',
            'text': 'Täna läheb buss number viis hiljem kui tavaliselt.'
          }
      ],
      'questions': [
        for (var i = 0; i < 4; i++)
          {
            'q': 'Küsimus $i?',
            'options': ['samad', 'samas', 'samal'],
            'answer': 0
          }
      ],
    };
    final llm = _Checks(jsonEncode(task));
    await tester.pumpWidget(page(ExercisesScreen(
          skill: Skill.listening,
        repo: practice,
        tokens: vaikus,
        l: const L10n('both'),
        config: FakeConfig(llm),
        speaker: speaker)));
    await settle(tester);
    await shot(tester, 'l-mac-list');
    await tester.tap(find.text('Write one (Kirjuta)'));
    await settle(tester, 15);
    expect(find.byType(ListeningTaskScreen), findsOneWidget);
    expect(find.text('Bussis'), findsOneWidget);
    await shot(tester, 'l-mac-task');
    await tester.pageBack();
    await settle(tester, 10);
    expect(find.text('Bussis'), findsOneWidget);
    expect(find.textContaining('Claude'), findsWidgets);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await settle(tester, 10);
    expect(find.text('Bussis'), findsNothing);
  });

  testWidgets('a voice that does not answer is no dead end', (tester) async {
    await start(tester, 'both');
    speaker.fake.works = false;
    final entry = (await tester.runAsync(() => practice.exercises(Skill.listening)))!.first;
    await tester.pumpWidget(page(ListeningTaskScreen(
        repo: practice,
        entry: entry,
        speaker: speaker,
        tokens: vaikus,
        l: const L10n('both'))));
    await settle(tester);
    expect(find.textContaining('does not answer right now'), findsOneWidget);
    await shot(tester, 'l-voice-down');
    speaker.fake.works = true;
    await tester.tap(find.byIcon(Icons.refresh));
    await settle(tester);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
  });

  testWidgets('a wrong answer can be called right, or no mistake at all',
      (tester) async {
    await start(tester, 'en', size: const Size(1100, 760));
    final mistakes = MistakeRepo(repo);
    final all = (await tester.runAsync(() async {
      await mistakes.collect(found.take(2).toList(),
          source: 'letter', verified: false);
      return mistakes.all();
    }))!;
    await tester.pumpWidget(page(DrillScreen(
        repo: mistakes,
        drills: all,
        tokens: vaikus,
        l: const L10n('en'),
        random: Random(1))));
    await tester.enterText(find.byType(TextField), 'koer');
    await tester.tap(find.text('ä'));
    await tester.pump();
    expect(find.text('koerä'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await shot(tester, 'p-mac-wrong');
    await tester.tap(find.text('Mine was right too'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'x');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await tester.tap(find.text('Not a mistake: remove'));
    await settle(tester);
    expect(find.text('1 of 2 right'), findsOneWidget);
    final left = (await tester.runAsync(mistakes.all))!;
    expect(left.single.step, 1);
  });

  testWidgets('what could not be said goes into the deck', (tester) async {
    await start(tester, 'both', size: const Size(1100, 760));
    final nlp = TartuNlp(() => MockClient((r) async {
          final body = jsonDecode(r.body) as Map;
          expect((body['src'], body['tgt']), ('eng', 'est'));
          return http.Response.bytes(
              utf8.encode('{"result": "Kas ma saan selle tagastada?"}'), 200);
        }));
    final own =
        (await tester.runAsync(() => practice.addOwnMission('Kingapoes')))!;
    await tester.pumpWidget(page(MissionScreen(
        repo: practice,
        mission: own,
        tokens: vaikus,
        l: const L10n('both'),
        config: FakeConfig(Script([])),
        speaker: speaker,
        nlp: nlp)));
    await settle(tester, 10);
    await tester.tap(find.byIcon(Icons.flag_outlined));
    await tester.pump();
    await tester.enterText(
        find.byType(TextField).last, 'Can I return this one?');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.translate));
    await settle(tester, 10);
    expect(find.text('Kas ma saan selle tagastada?'), findsOneWidget);
    await shot(tester, 'm-mac-missing');
    await tester.tap(find.byIcon(Icons.playlist_add));
    await settle(tester, 10);
    final cards = (await tester.runAsync(vocabOf(db).all))!;
    expect(cards.first.et, 'Kas ma saan selle tagastada?');
    expect(cards.first.en, 'Can I return this one?');
  });

  testWidgets('a word Rada has already is asked for, not added again',
      (tester) async {
    await start(tester, 'both');
    final nlp = TartuNlp(() => MockClient(
        (r) async => http.Response('{"result": "Ometi"}', 200)));
    final own =
        (await tester.runAsync(() => practice.addOwnMission('Kingapoes')))!;
    await tester.pumpWidget(page(MissionScreen(
        repo: practice,
        mission: own,
        tokens: vaikus,
        l: const L10n('both'),
        config: FakeConfig(Script([])),
        speaker: speaker,
        nlp: nlp)));
    await settle(tester, 10);
    await tester.tap(find.byIcon(Icons.flag_outlined));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'yet');
    await tester.pump();
    await tester.ensureVisible(find.byIcon(Icons.translate));
    await tester.tap(find.byIcon(Icons.translate));
    await settle(tester, 10);
    expect(find.textContaining('ometi: yet'), findsOneWidget);
    expect(find.textContaining('Add to my words'), findsNothing);
    await tester.ensureVisible(find.textContaining('Learn it next'));
    await tester.pump();
    await shot(tester, 'm-phone-known');
    await tester.tap(find.textContaining('Learn it next'));
    await settle(tester, 10);
    expect(find.textContaining('ometi: yet'), findsNothing);
    final cards = (await tester.runAsync(vocabOf(db).all))!;
    expect(cards.where((c) => c.et.toLowerCase() == 'ometi'), hasLength(1));
    expect((await tester.runAsync(vocabOf(db).session))!.first.et, 'ometi');
  });

  testWidgets('the offline voice: download, failure, removal', (tester) async {
    await start(tester, 'both');
    final voice = _FakeVoice();
    await tester.pumpWidget(page(Scaffold(
        body: Padding(
            padding: const EdgeInsets.all(16),
            child: VoicePanel(
                tokens: vaikus, l: const L10n('both'), voice: voice)))));
    await settle(tester);
    await shot(tester, 'v-1-offer');
    voice.fails = true;
    await tester.tap(find.byIcon(Icons.download));
    await settle(tester);
    expect(find.textContaining('did not finish'), findsOneWidget);
    voice.fails = false;
    await tester.tap(find.byIcon(Icons.download));
    await settle(tester);
    expect(find.textContaining('Offline voice installed'), findsOneWidget);
    await shot(tester, 'v-2-installed');
    await tester.tap(find.byIcon(Icons.delete_outline));
    await settle(tester);
    expect(find.byIcon(Icons.download), findsOneWidget);
  });
}

class _FakeVoice extends PiperVoice {
  static bool _there = false;
  static bool _fails = false;
  set fails(bool f) => _fails = f;
  const _FakeVoice._() : super();
  factory _FakeVoice() {
    _there = false;
    return const _FakeVoice._();
  }
  @override
  Future<bool> installed() async => _there;
  @override
  Future<void> remove() async => _there = false;
  @override
  Future<void> install({void Function(double part)? onProgress}) async {
    onProgress?.call(.4);
    if (_fails) throw TtsException('x');
    _there = true;
  }
}

/// Writes one exercise and finds the first option right each time it is asked
/// to check: wherever 'samad' went.
class _Checks implements LlmService {
  final String task;
  _Checks(this.task);
  @override
  String get backendLabel => 'cloud';
  @override
  Future<String> chat(
      {required String system, required List<ChatMsg> messages}) async {
    if (system.startsWith('You write')) return task;
    return jsonEncode({
      'answers': [
        for (final m
            in RegExp(r'\((\d)\) samad').allMatches(messages.last.content))
          int.parse(m.group(1)!)
      ]
    });
  }
}
