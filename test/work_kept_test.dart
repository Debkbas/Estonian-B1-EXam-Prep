import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/app.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/forms_repo.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/answer_keys.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/full_mock.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/listening.dart';
import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/features/practice/drill_screen.dart';
import 'package:rada/features/practice/listening_task_screen.dart';
import 'package:rada/features/practice/mission_screen.dart';
import 'package:rada/features/practice/reading_task_screen.dart';
import 'package:rada/features/shared/tap_text.dart';
import 'package:rada/features/speech/exam_tab.dart';
import 'package:rada/features/vault/full_mock_screen.dart';
import 'package:rada/features/vault/mock_run_screen.dart';
import 'package:rada/features/vault/mock_task.dart';
import 'package:rada/features/vault/vault_screen.dart';
import 'package:rada/features/vocab/forms_screen.dart';
import 'package:rada/services/tartu_nlp.dart';
import 'package:rada/features/vocab/review_screen.dart';
import 'package:rada/features/vocab/vocab_screen.dart';
import 'package:rada/theme/themes.dart';

import 'practice_journey_test.dart' show FakeConfig, FakeSpeaker, FakeTts;
import 'practice_test.dart' show Script;
import 'support/fake_exam_host.dart';
import 'support/fonts.dart';
import 'support/helpers.dart';
import 'time_journey_test.dart' show FakeAssets;

/// Work in progress survives, nothing is counted twice, and what the app says
/// about results is true.
void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;
  late PracticeRepo practice;
  const l = L10n('en');

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
    repo = Repo(db);
    practice = PracticeRepo(repo, (a) async => seedFile(a.split('/').last));
    for (final c in [
      'plugins.flutter.io/path_provider',
      'com.llfbandit.record/messages'
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(c), (_) async => null);
    }
    await tester.runAsync(() => repo.setSetting('ui_lang', 'en'));
  }

  /// [home] on top of a first page, so that going back leads somewhere.
  Future<void> open(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
        theme: vaikus.toThemeData(),
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => home)),
                child: const Text('first page')))));
    await tester.tap(find.text('first page'));
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  Future<void> twice(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.tap(f, warnIfMissed: false);
    // And once more when it is saved but not on the screen yet.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.tap(f, warnIfMissed: false);
    await settle(tester);
  }

  Future<List<ActivityLogData>> log(WidgetTester tester) async =>
      (await tester.runAsync(() => db.select(db.activityLog).get()))!;

  FullMockScreen fullMock({FullMock? show}) => FullMockScreen(
      key: UniqueKey(),
      repo: repo,
      tokens: vaikus,
      l: l,
      show: show,
      assets: FakeAssets(db),
      host: FakeExamHost());

  // ---- the app is closed in the middle ------------------------------------------

  testWidgets('full mock: the letters are there after the app was closed',
      (tester) async {
    await start(tester);
    await open(tester, fullMock());
    await tester.tap(find.byIcon(Icons.chevron_right).at(1));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Kallis Mari!');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);

    await open(tester, fullMock());
    await tester.tap(find.byIcon(Icons.play_arrow));
    await settle(tester);
    expect(find.text('Kallis Mari!'), findsOneWidget);
    await tester.tap(find.text('Hand in'));
    await settle(tester);
    final m = (await tester.runAsync(repo.fullMocks))!.single;
    expect(m.writing.last.text, 'Kallis Mari!');
    expect(await tester.runAsync(() => repo.getSetting('draft_writing')), '');
  });

  testWidgets('mock section: the answers are there after the app was closed',
      (tester) async {
    await start(tester);
    final sheet = (await tester.runAsync(repo.examAssets))!.first;
    Widget run() => MockRunScreen(
        key: UniqueKey(),
        repo: repo,
        assets: FakeAssets(db),
        tokens: vaikus,
        l: l,
        title: 'Reading',
        section: 'lugemine',
        tasks: [
          MockTask(sheet: sheet, key: const SampleKey(1, ['a', 'b', 'c']))
        ]);
    await open(tester, run());
    await tester.enterText(find.byType(TextField).at(1), 'b');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);

    await open(tester, run());
    expect(find.widgetWithText(TextField, 'b'), findsOneWidget);
    await back(tester); // given up on purpose
    await tester.tap(find.text('Leave'));
    await settle(tester);
    expect(find.text('first page'), findsOneWidget);
    await open(tester, run());
    expect(find.widgetWithText(TextField, 'b'), findsNothing);
  });

  // ---- going back by mistake ----------------------------------------------------

  for (final skill in Skill.values) {
    testWidgets('${skill.name}: going back asks before answers are lost',
        (tester) async {
      await start(tester);
      final e =
          (await tester.runAsync(() => practice.exercises(skill)))!.first;
      await open(
          tester,
          skill == Skill.reading
              ? ReadingTaskScreen(
                  repo: practice, entry: e, tokens: vaikus, l: l)
              : ListeningTaskScreen(
                  repo: practice,
                  entry: e,
                  speaker: FakeSpeaker(FakeTts()),
                  tokens: vaikus,
                  l: l));
      final option = find.text(e.task.questions.first.options.first);
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pump();
      await back(tester);
      expect(find.text('Leave without a result?'), findsOneWidget);
      await tester.tap(find.text('Keep going'));
      await settle(tester);
      expect(find.text('first page'), findsNothing);
      await back(tester);
      await tester.tap(find.text('Leave'));
      await settle(tester);
      expect(find.text('first page'), findsOneWidget);
    });
  }

  testWidgets('mission: going back asks before a note is lost, and one report '
      'stays one', (tester) async {
    await start(tester);
    final m = (await tester.runAsync(practice.missions))!.first.mission;
    await open(
        tester,
        MissionScreen(
            repo: practice,
            mission: m,
            tokens: vaikus,
            l: l,
            config: FakeConfig(Script([])),
            speaker: FakeSpeaker(FakeTts())));
    expect(find.descendant(of: find.byType(AppBar), matching: find.text(m.en)),
        findsOneWidget);
    final did = find.byIcon(Icons.flag_outlined);
    await tester.ensureVisible(did);
    await tester.tap(did);
    await settle(tester);
    final outcome = find.text('All in Estonian');
    await tester.ensureVisible(outcome);
    await tester.tap(outcome);
    await tester.enterText(find.byType(TextField).first, 'Läks hästi');
    await settle(tester);
    await back(tester);
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Keep going'));
    await settle(tester);
    final save = find.text('Save').last;
    await tester.ensureVisible(save);
    await twice(tester, save);
    final state = (await tester.runAsync(practice.missions))!
        .firstWhere((s) => s.mission.id == m.id);
    expect(state.reports, hasLength(1));
  });

  // ---- two quick taps -----------------------------------------------------------

  Future<List<Never>> mistakes(WidgetTester tester) async {
    await tester.runAsync(() => MistakeRepo(repo).collect(const [
          Correction('Mul on kaks koer.', 'Mul on kaks koera.', 'partitive'),
          Correction('Ma lähen kool.', 'Ma lähen kooli.', 'case'),
          Correction('Ma näen koer.', 'Ma näen koera.', 'case'),
        ], source: 'letter', verified: true));
    return const [];
  }

  testWidgets('drill: two quick taps go one on; leaving keeps the minutes',
      (tester) async {
    await start(tester);
    await mistakes(tester);
    final r = MistakeRepo(repo);
    final drills = (await tester.runAsync(r.all))!;
    await open(
        tester, DrillScreen(repo: r, drills: drills, tokens: vaikus, l: l));
    expect(find.textContaining('1/3'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'valesti');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await twice(tester, find.text('Next'));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('2/3'), findsOneWidget);
    await back(tester);
    final a = (await log(tester)).single;
    expect(a.kind, 'vocab');
    // One of three is not the whole drill, so today's plan must not tick it.
    expect(a.detailJson ?? '', isNot(contains('mistakes')));
  });

  testWidgets('forms: two quick taps go one on; leaving keeps the minutes, '
      'not the tick', (tester) async {
    await start(tester);
    await tester.runAsync(() async {
      final vocab = VocabRepo(repo);
      for (final c in await vocab.all()) {
        if (!['raamat', 'lugema', 'õpetaja', 'sõber', 'maja'].contains(c.et)) {
          continue;
        }
        await vocab.grade(
            c, Grade.easy, outcomes(c.srs, DateTime.now())[Grade.easy]!);
      }
    });
    final forms = FormsRepo(repo, (_) async => seedFile('forms.tsv'));
    await open(tester, FormsScreen(repo: forms, tokens: vaikus, l: l));
    final many = (await tester.runAsync(forms.today))!.length;
    expect(many, greaterThan(2));
    for (var i = 0; i < find.byType(TextField).evaluate().length; i++) {
      await tester.enterText(find.byType(TextField).at(i), 'x');
    }
    await tester.tap(find.text('Check'));
    await settle(tester);
    await twice(tester, find.text('Next'));
    expect(find.textContaining('2/$many'), findsOneWidget);
    await back(tester);
    final a = (await log(tester)).single;
    expect(a.kind, 'vocab');
    expect(a.detailJson ?? '', isNot(contains('forms')));
  });

  testWidgets('settings: two quick taps on Save do not close the app too',
      (tester) async {
    await start(tester);
    await tester.pumpWidget(RadaApp(db: db, syncConfigured: false));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await twice(tester, find.text('Save'));
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  // ---- what the app says ----------------------------------------------------------

  testWidgets('full mock: speaking stopped after the warm-up is not done',
      (tester) async {
    await start(tester);
    await tester.runAsync(() => repo.saveFullMock(FullMock(
        id: 'full-1',
        startedAt: DateTime.now(),
        writing: [(task: 'a', text: 'b')],
        writingSeconds: 60,
        listening: 50,
        reading: 50)));
    Future<bool> speak(String id, ExamPart last) async {
      await open(tester, fullMock());
      await tester.tap(find.byIcon(Icons.play_arrow));
      await settle(tester);
      expect(find.byType(ExamTab), findsOneWidget);
      await tester.runAsync(() => repo.saveSpeakingExam(ExamRecord(
          id: id,
          startedAt: DateTime.now(),
          taskIds: const [],
          title: 't',
          typed: true,
          dialogue: true,
          task1Seconds: 1,
          task2Seconds: 1,
          turns: [
            ExamTurn(last, ExamVoice.you, text: 'Tere')
          ])));
      await back(tester);
      return (await tester.runAsync(repo.fullMocks))!
          .single
          .done(MockPart.speaking);
    }

    expect(await speak('speak-1', ExamPart.warmup), isFalse);
    expect(await speak('speak-2', ExamPart.answer), isTrue);
  });

  testWidgets('full mock: the time shown is the time the clock gives',
      (tester) async {
    await start(tester);
    final assets = (await tester.runAsync(repo.examAssets))!;
    for (final paper in ['samples', 'booklet']) {
      final all = <String>{};
      for (final s in ['kuulamine', 'lugemine']) {
        await open(
            tester,
            MockRunScreen(
                key: UniqueKey(),
                repo: repo,
                assets: FakeAssets(db),
                tokens: vaikus,
                l: l,
                title: s,
                section: s,
                tasks: sectionTasks(paper, s, assets)));
        final clock = tester
            .widgetList<Text>(find.descendant(
                of: find.byType(AppBar), matching: find.byType(Text)))
            .last
            .data!;
        final [m, sec] = clock.split(':').map(int.parse).toList();
        all.add('${sec > 0 ? m + 1 : m}'); // reading is running already
      }
      await open(tester,
          fullMock(show: FullMock(id: 'x', startedAt: DateTime.now(), paper: paper)));
      for (final minutes in all) {
        expect(find.textContaining(RegExp('(^|\\D)$minutes min')), findsWidgets,
            reason: '$paper: $all');
      }
    }
  });

  testWidgets('a paper that was only left out has not been done before',
      (tester) async {
    await start(tester);
    await tester.runAsync(() => repo.saveFullMock(FullMock(
        id: 'full-1',
        startedAt: DateTime.now(),
        paper: 'samples',
        skipped: MockPart.values.toSet())));
    await open(tester, fullMock());
    expect(find.textContaining('Done before'), findsNothing);
  });

  testWidgets('just under 45 or 60 is not rounded up onto the line',
      (tester) async {
    await start(tester);
    final sheet = (await tester.runAsync(repo.examAssets))!.first;
    await open(
        tester,
        MockRunScreen(
            repo: repo,
            assets: FakeAssets(db),
            tokens: vaikus,
            l: l,
            title: 'Reading',
            section: 'lugemine',
            tasks: [
              MockTask(sheet: sheet, key: SampleKey(1, List.filled(29, 'a')))
            ]));
    for (var i = 0; i < 13; i++) {
      await tester.enterText(find.byType(TextField).at(i), 'a');
    }
    await tester.ensureVisible(find.text('Submit'));
    await tester.tap(find.text('Submit'));
    await settle(tester);
    expect(find.textContaining('Below 45%'), findsOneWidget);
    expect(find.text('44%'), findsOneWidget);
    expect(find.text('45%'), findsNothing);

    await open(tester, VaultScreen(repo: repo, tokens: vaikus, l: l));
    await tester.tap(find.byType(Tab).last);
    await settle(tester);
    expect(find.text('44%'), findsOneWidget);
    // And the section has its English name.
    expect(find.text('lugemine'), findsNothing);
    expect(find.text('Reading'), findsWidgets);
  });

  // ---- Tartu -----------------------------------------------------------------------

  testWidgets('a tapped word that is sent away says so, also when the '
      'sentence is known', (tester) async {
    await start(tester);
    final sent = <String>[];
    await open(
        tester,
        Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showTranslation(context,
                        sentence: 'Ma elan hoopistükkis mujal.',
                        english: 'I live elsewhere.',
                        word: 'hoopistükkis',
                        repo: repo,
                        tokens: vaikus,
                        l: l,
                        nlp: TartuNlp(() => MockClient((r) async {
                              sent.add(jsonDecode(r.body)['text'] as String);
                              return http.Response('{"result":"quite"}', 200);
                            }))),
                    child: const Text('tap')))));
    await tester.tap(find.text('tap'));
    await settle(tester);
    expect(sent, ['hoopistükkis']);
    expect(find.textContaining('University of Tartu'), findsOneWidget);
    await twice(tester, find.text('Add to my words'));
    expect(
        (await tester.runAsync(VocabRepo(repo).all))!
            .where((c) => c.et == 'hoopistükkis'),
        hasLength(1));
  });

  testWidgets('mission: a translation of what has been changed since is not '
      'used', (tester) async {
    await start(tester);
    final m = (await tester.runAsync(practice.missions))!.first.mission;
    final answer = Completer<http.Response>();
    await open(
        tester,
        MissionScreen(
            repo: practice,
            mission: m,
            tokens: vaikus,
            l: l,
            config: FakeConfig(Script([])),
            speaker: FakeSpeaker(FakeTts()),
            nlp: TartuNlp(() => MockClient((_) => answer.future))));
    await tester.tap(find.byIcon(Icons.flag_outlined));
    await settle(tester);
    final fields = find.byType(TextField);
    final english = fields.at(fields.evaluate().length - 1);
    await tester.enterText(english, 'a dog');
    await tester.pump();
    await tester.tap(find.text('In Estonian'));
    await tester.pump();
    await tester.enterText(english, 'a cat');
    answer.complete(http.Response('{"result":"koer"}', 200));
    await settle(tester);
    expect(find.text('koer'), findsNothing);
  });

  // ---- without looking ------------------------------------------------------------------

  testWidgets('questions: a screen reader hears what was picked and what was '
      'right', (tester) async {
    await start(tester);
    final semantics = tester.ensureSemantics();
    final e = (await tester
            .runAsync(() => practice.exercises(Skill.reading)))!
        .first;
    await open(tester,
        ReadingTaskScreen(repo: practice, entry: e, tokens: vaikus, l: l));
    final q = e.task.questions.first;
    final wrong = q.options[(q.answer + 1) % q.options.length];
    await tester.ensureVisible(find.text(wrong));
    await tester.tap(find.text(wrong));
    await tester.pump();
    expect(tester.getSemantics(find.text(wrong)),
        isSemantics(isChecked: true, hasTapAction: true));
    expect(tester.getSize(find.ancestor(
            of: find.text(wrong), matching: find.byType(InkWell)))
        .height, greaterThanOrEqualTo(48));
    for (final x in e.task.questions.skip(1)) {
      final o = find.text(x.options[x.answer]);
      await tester.ensureVisible(o.first);
      await tester.tap(o.first);
      await tester.pump();
    }
    await tester.ensureVisible(find.text('Check'));
    await tester.tap(find.text('Check'));
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('your answer, wrong')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('right answer')),
        findsNWidgets(e.task.questions.length));
    semantics.dispose();
  });

  testWidgets('words and review: every control has a name', (tester) async {
    await start(tester);
    final semantics = tester.ensureSemantics();
    final vocab = VocabRepo(repo);
    for (final page in [
      VocabScreen(vocab: vocab, tokens: vaikus, l: l, speak: (_) async {}),
      ReviewScreen(vocab: vocab, tokens: vaikus, l: l, speak: (_) async {}),
    ]) {
      await open(tester, page);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    semantics.dispose();
  });

  testWidgets('drill and forms: right and wrong are more than a colour',
      (tester) async {
    await start(tester);
    final semantics = tester.ensureSemantics();
    await mistakes(tester);
    await tester.runAsync(() async {
      final vocab = VocabRepo(repo);
      final c = (await vocab.all()).firstWhere((c) => c.et == 'raamat');
      await vocab.grade(
          c, Grade.easy, outcomes(c.srs, DateTime.now())[Grade.easy]!);
    });
    final r = MistakeRepo(repo);
    final drills = (await tester.runAsync(r.all))!;
    for (final page in [
      DrillScreen(repo: r, drills: drills, tokens: vaikus, l: l),
      FormsScreen(
          repo: FormsRepo(repo, (_) async => seedFile('forms.tsv')),
          tokens: vaikus,
          l: l),
    ]) {
      await open(tester, page);
      for (var i = 0; i < find.byType(TextField).evaluate().length; i++) {
        await tester.enterText(find.byType(TextField).at(i), 'x');
      }
      await tester.pump();
      await tester.tap(find.text('Check'));
      await settle(tester);
      expect(find.bySemanticsLabel(RegExp('wrong')), findsWidgets);
    }
    semantics.dispose();
  });

  testWidgets('readiness names the section in English', (tester) async {
    await start(tester);
    await tester.runAsync(() => repo.saveMockResult(
        section: 'kuulamine',
        assetId: 'x',
        given: const [],
        correct: const [],
        pct: 62,
        durationS: 600));
    await tester.pumpWidget(RadaApp(db: db, syncConfigured: false));
    await settle(tester);
    final line = find.textContaining('Based on one section only');
    await tester.scrollUntilVisible(line, 300,
        scrollable: find.byType(Scrollable).first);
    expect(tester.widget<Text>(line).data, contains('(listening)'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mission in Estonian only: no English line', (tester) async {
    await start(tester);
    final m = (await tester.runAsync(practice.missions))!.first.mission;
    await open(
        tester,
        MissionScreen(
            repo: practice,
            mission: m,
            tokens: vaikus,
            l: const L10n('et'),
            config: FakeConfig(Script([])),
            speaker: FakeSpeaker(FakeTts())));
    expect(find.text(m.title), findsOneWidget);
    expect(find.text(m.act), findsNothing);
  });
}
