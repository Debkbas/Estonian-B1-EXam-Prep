import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/app.dart';
import 'package:rada/data/day_plan_repo.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/dictation_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/verb_case_repo.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/day_plan.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/writing_tasks.dart';
import 'package:rada/features/practice/dictation_screen.dart';
import 'package:rada/features/practice/verb_cases_screen.dart';
import 'package:rada/features/speech/write_tab.dart';
import 'package:rada/theme/themes.dart';

import 'practice_journey_test.dart' show FakeConfig, FakeSpeaker, FakeTts;
import 'practice_test.dart' show Script;
import 'support/fonts.dart';
import 'support/helpers.dart';

final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;

  Future<void> start(WidgetTester tester,
      {int met = 0, Size size = const Size(360, 740)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    repo = Repo(db);
    addTearDown(() => tester.runAsync(db.close));
    final empty = Directory.systemTemp.createTempSync('rada_test');
    addTearDown(() => empty.deleteSync(recursive: true));
    for (final (channel, answer) in [
      ('plugins.flutter.io/path_provider', empty.path),
      ('com.llfbandit.record/messages', null),
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(channel), (_) async => answer);
    }
    if (met > 0) await tester.runAsync(() => afterBreak(vocabOf(db), met));
  }

  Future<void> settle(WidgetTester tester, [int times = 8]) async {
    for (var i = 0; i < times; i++) {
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

  Future<List<ActivityLogData>> log(WidgetTester tester) async =>
      (await tester.runAsync(() => db.select(db.activityLog).get()))!;

  for (final lang in L10n.modes) {
    final l = L10n(lang);
    final check = find.text(l.short('Check', 'Kontrolli'));
    final next = find.text(l.short('Next', 'Edasi'));

    testWidgets('verbs and cases ($lang)', (tester) async {
      await start(tester);
      final verbs = VerbCaseRepo(repo, (_) async => seedFile('verbs.tsv'));
      Widget screen() => VerbCasesScreen(repo: verbs, tokens: vaikus, l: l);
      await show(tester, screen());
      expect(find.text(l.t('Nothing to practise now',
          'Praegu pole midagi harjutada')), findsOneWidget);

      await tester.runAsync(() => afterBreak(vocabOf(db), 60));
      final items = (await tester.runAsync(verbs.today))!;
      expect(items.length, greaterThanOrEqualTo(4));
      await show(tester, screen());
      expect(find.text(items[0].item.verb), findsOneWidget);
      // The answer must not be on the page already.
      expect(find.textContaining(items[0].item.answers.first), findsNothing);
      await shot(tester, 't-verb-$lang-1');
      await tester.enterText(
          find.byType(TextField), ' ${items[0].item.answers.last.toUpperCase()} ');
      await tester.tap(check);
      await settle(tester);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await shot(tester, 't-verb-$lang-2');
      // Enter goes on.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text(items[1].item.verb), findsOneWidget);

      await tester.enterText(find.byType(TextField), items[1].item.given);
      await tester.tap(find.text('õ'));
      await tester.pump();
      expect(find.text('${items[1].item.given}õ'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
      expect(find.textContaining('${items[1].item.verb} + ${items[1].item.ask}'),
          findsOneWidget);
      await shot(tester, 't-verb-$lang-3');
      await tester.tap(next);
      await settle(tester);

      // Another right answer that Rada does not know.
      await tester.enterText(find.byType(TextField), 'muu');
      await tester.tap(check);
      await settle(tester);
      await tester.tap(find.text(l.t('Mine was right too', 'Minu oma sobib ka')));
      await settle(tester);
      for (var i = 3; i < items.length; i++) {
        await tester.tap(check);
        await settle(tester);
        // Nothing typed: nothing to defend.
        expect(find.text(l.t('Mine was right too', 'Minu oma sobib ka')),
            findsNothing);
        await tester.tap(next);
        await settle(tester);
      }
      expect(
          find.text(l.t('2 of ${items.length} right',
              'Õigeid: 2/${items.length}')),
          findsOneWidget);
      expect((await log(tester)).map((a) => a.detailJson),
          ['{"verbs":${items.length}}']);
      await shot(tester, 't-verb-$lang-4');
    });

    testWidgets('type what you hear ($lang)', (tester) async {
      await start(tester, met: 20);
      final dictation = DictationRepo(repo);
      final items = (await tester.runAsync(dictation.today))!;
      final tts = FakeTts(), speaker = FakeSpeaker(tts);
      await show(
          tester,
          DictationScreen(
              repo: dictation, tokens: vaikus, l: l, speaker: speaker));
      expect(speaker.played, ['mari|1.0|${items[0].text}']);
      expect(find.text(items[0].text), findsNothing);
      expect(find.text(items[0].english), findsNothing);
      await shot(tester, 't-hear-$lang-1');
      await tester.tap(find.text(l.short('Slower', 'Aeglasemalt')));
      await settle(tester);
      expect(speaker.played.last, 'mari|0.75|${items[0].text}');
      await tester.tap(find.text(l.t('Show the meaning', 'Näita tähendust')));
      await settle(tester);
      expect(find.text(items[0].english), findsOneWidget);
      await tester.enterText(find.byType(TextField), items[0].text.toLowerCase());
      await tester.tap(check);
      await settle(tester);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.tap(next);
      await settle(tester);
      expect(speaker.played.last, 'mari|1.0|${items[1].text}');
      expect(find.text(items[1].english), findsNothing);

      // A letter too few, then the voice fails and that one is left out.
      tts.works = false;
      final wrong = items[1].text.substring(0, items[1].text.length - 2);
      await tester.enterText(find.byType(TextField), wrong);
      await tester.tap(check);
      await settle(tester);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
      await shot(tester, 't-hear-$lang-2');
      await tester.tap(next);
      await settle(tester);
      expect(tester.widget<FilledButton>(
          find.ancestor(of: check, matching: find.byType(FilledButton))).enabled,
          isFalse);
      await shot(tester, 't-hear-$lang-3');
      tts.works = true;
      await tester.ensureVisible(find.text(l.short('Skip', 'Jäta vahele')));
      await settle(tester);
      await tester.tap(find.text(l.short('Skip', 'Jäta vahele')));
      await settle(tester);
      for (var i = 3; i < items.length; i++) {
        await tester.enterText(find.byType(TextField), items[i].text);
        await tester.tap(check);
        await settle(tester);
        await tester.tap(next);
        await settle(tester);
      }
      expect(
          find.text(l.t('6 of 7 right', 'Õigeid: 6/7')), findsOneWidget);
      expect((await log(tester)).map((a) => a.detailJson), ['{"dictation":7}']);
      final left = (await tester.runAsync(dictation.today))!;
      expect([for (final x in left) x.card.id], contains(items[2].card.id));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('writing: message, phrases, sample ($lang)', (tester) async {
      await start(tester);
      Widget tab(WritingKind kind, [Key? key]) => Scaffold(
          body: WriteTab(
              key: key,
              repo: repo,
              tokens: vaikus,
              l: l,
              config: FakeConfig(Script(const ['SCORE: 20/25'])),
              kind: kind));
      WritingTask shown(WritingKind kind) => writingTasks(kind)
          .singleWhere((x) => find.text(x.en).evaluate().isNotEmpty);
      await show(tester, tab(WritingKind.message));
      final task = shown(WritingKind.message);
      expect(find.text('15 min'), findsOneWidget);
      expect(find.text(l.t('0 of 16 written', 'Kirjutatud 0/16')),
          findsOneWidget);
      await shot(tester, 't-write-$lang-1');
      await tester.tap(find.text(l.t('Useful phrases', 'Kasulikud väljendid')));
      await settle(tester);
      expect(find.text(task.phrases.first.$2), findsOneWidget);
      await shot(tester, 't-write-$lang-2');
      await tester.tap(find.text(l.t('Useful phrases', 'Kasulikud väljendid')));
      await settle(tester);

      // The sample waits for the learner's own words.
      final sample = find.text(l.t('Sample answer', 'Näidisvastus'));
      Future<void> openSample() async {
        await tester.scrollUntilVisible(sample, 120,
            scrollable: find.byType(Scrollable).first);
        await settle(tester);
        await tester.tap(sample);
        await settle(tester);
      }

      await openSample();
      expect(find.textContaining(task.sample.substring(0, 25)), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 800));
      await settle(tester);
      await tester.enterText(
          find.byType(TextField), List.filled(25, 'sõna').join(' '));
      await settle(tester);
      await openSample();
      expect(find.textContaining(task.sample.substring(0, 25)), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await settle(tester);
      await shot(tester, 't-write-$lang-3');

      // Another kind gets its own task, clock and length.
      await tester.drag(find.byType(ListView), const Offset(0, 1500));
      await settle(tester);
      await tester.tap(find.text(l.short('Letter', 'Kiri')));
      await settle(tester);
      shown(WritingKind.letter);
      expect(find.text('20 min'), findsOneWidget);

      // Left unfinished, it comes back with its own kind.
      final letter = shown(WritingKind.letter);
      await tester.enterText(find.byType(TextField), 'Tere, Mari!');
      await show(tester, const SizedBox());
      await show(tester, tab(WritingKind.message, UniqueKey()));
      expect(shown(WritingKind.letter), letter);
      expect(find.text('Tere, Mari!'), findsOneWidget);
    });
  }

  testWidgets('a task not written yet comes first, also after a mock',
      (tester) async {
    await start(tester);
    final open = messageTasks[11];
    await tester.runAsync(() async {
      for (final (i, t) in messageTasks.indexed) {
        if (t == open) continue;
        await db.into(db.practiceSessions).insert(
            PracticeSessionsCompanion.insert(
                id: 'w$i',
                mode: 'write',
                startedAt: DateTime(2026, 12, 1 + i),
                payloadJson: Value(jsonEncode({
                  'prompt': i.isEven ? t.et : '${t.et}\n${letterTasks[i].et}'
                }))));
      }
    });
    const l = L10n('en');
    await show(
        tester,
        Scaffold(
            body: WriteTab(
                repo: repo,
                tokens: vaikus,
                l: l,
                config: FakeConfig(Script(const [])),
                kind: WritingKind.message)));
    expect(find.text(open.en), findsOneWidget);
    expect(find.text('15 of 16 written'), findsOneWidget);
  });

  group('plan', () {
    final saturday = DateTime(2026, 12, 26, 12);
    Future<List<PlanOption>> plan(int goal, [DateTime? now]) => DayPlanRepo(
            repo,
            verbs: VerbCaseRepo(repo, (_) async => seedFile('verbs.tsv')))
        .load(goal: goal, courseLeft: false, now: now ?? saturday);
    Future<Map<PlanKind, PlanOption>> today(int goal, [DateTime? now]) async =>
        {for (final o in await plan(goal, now)) o.kind: o};
    Future<void> wrote(int daysAgo) => db.into(db.practiceSessions).insert(
        PracticeSessionsCompanion.insert(
            id: 'w$daysAgo',
            mode: 'write',
            startedAt: addDays(saturday, -daysAgo),
            payloadJson: const Value('{}')));
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      db = await seededDb();
      repo = Repo(db);
    });
    tearDown(() => db.close());

    test('the first message at a weekend, once there are words', () async {
      await afterBreak(vocabOf(db), DayPlanRepo.wordsToWrite - 1, saturday);
      expect(await today(25), isNot(contains(PlanKind.message)));
      await db.close();
      db = await seededDb();
      repo = Repo(db);
      await afterBreak(vocabOf(db), DayPlanRepo.wordsToWrite, saturday);
      expect((await plan(25)).first.kind, PlanKind.message);
      expect(await today(25, addDays(saturday, 2)),
          isNot(contains(PlanKind.message)));
      // Written today: ticked, and still there.
      await wrote(0);
      expect((await today(25))[PlanKind.message]!.done, isTrue);
    });

    test('then two days in seven, not every day until it is done', () async {
      await wrote(0);
      final days = [
        for (var d = 1; d <= 21; d++)
          if ((await today(25, addDays(saturday, d)))
              .containsKey(PlanKind.message))
            d
      ];
      expect(days, [7, 8, 14, 15, 21]);
    });

    test('near the exam the exam tasks take over', () async {
      await afterBreak(vocabOf(db), DayPlanRepo.wordsToWrite, saturday);
      await repo.setExamDate(addDays(dayOf(saturday), 40));
      final p = await today(120);
      expect(p, isNot(contains(PlanKind.message)));
      expect(p, contains(PlanKind.writing));
    });

    test('dictation only once tried', () async {
      await afterBreak(vocabOf(db), 30, saturday);
      expect(await today(120), isNot(contains(PlanKind.dictation)));
      await db.into(db.activityLog).insert(ActivityLogCompanion.insert(
          id: 'd',
          date: addDays(dayOf(saturday), -6),
          minutes: 4,
          kind: 'vocab',
          detailJson: const Value('{"dictation":8}')));
      expect(await today(120), contains(PlanKind.dictation));
    });
  });

  testWidgets('from the home screen and back', (tester) async {
    await start(tester, met: 120, size: const Size(420, 2600));
    await tester.runAsync(() async {
      await repo.setSetting('ui_lang', 'en');
      await db.into(db.practiceSessions).insert(
          PracticeSessionsCompanion.insert(
              id: 'w',
              mode: 'write',
              startedAt: addDays(DateTime.now(), -7),
              payloadJson: const Value('{}')));
    });
    await tester.pumpWidget(RepaintBoundary(
        key: const Key('shot'),
        child: RadaApp(db: db, syncConfigured: false)));
    await settle(tester, 14);
    await shot(tester, 't-home');
    await tester.tap(find.text('Write a short message'));
    await settle(tester, 14);
    expect(find.text('0 of 16 written'), findsOneWidget);
    expect(find.text('15 min'), findsOneWidget);
    await tester.pageBack();
    await settle(tester, 14);
    await tester.tap(find.text('Verbs and cases').last);
    await settle(tester, 14);
    expect(find.textContaining('1/8'), findsOneWidget);
    await tester.pageBack();
    await settle(tester, 14);
    await tester.tap(find.text('Type what you hear').last);
    await settle(tester, 14);
    expect(find.textContaining('1/8'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
