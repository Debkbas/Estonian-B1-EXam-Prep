import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/full_mock.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/features/speech/exam_controller.dart';
import 'package:rada/features/speech/exam_tab.dart';
import 'package:rada/features/vault/full_mock_screen.dart';
import 'package:rada/theme/themes.dart';

import 'support/fake_exam_host.dart';
import 'support/fonts.dart';
import 'support/helpers.dart';
import 'time_journey_test.dart' show FakeAssets;

/// Set RADA_SHOTS to a folder to keep a picture of every step.
final _shots = Platform.environment['RADA_SHOTS'];

/// An exam that was cut off goes on where it stopped.
void main() {
  setUpAll(loadFonts);
  final bank = SpeakingBank.parse(seedFile('speaking.json'));
  final start = DateTime(2026, 12, 25, 10);
  late DateTime now;

  ExamRecord copy(ExamRecord r) =>
      ExamRecord.fromPayload(r.id, r.startedAt, r.backend, r.toPayload());

  /// Answers until the exam is over or [answers] are given. The last thing
  /// that was saved is all that a closed app leaves behind.
  Future<(ExamRecord? saved, ExamRecord? done, ExamController)> sit(
      FakeExamHost host,
      {required bool typed,
      ExamRecord? cut,
      int answers = 99,
      int seconds = 12}) async {
    ExamRecord? saved;
    void keep(ExamRecord r) => saved = copy(r);
    final e = cut == null
        ? ExamController(
            paper: ExamPaper.draw(bank, Random(1)),
            io: host,
            typed: typed,
            canTranscribe: host.stt,
            canChat: host.llm,
            onAnswer: keep,
            now: () => now)
        : ExamController.resume(cut,
            paper: ExamPaper.of(bank, cut)!,
            io: host,
            canTranscribe: host.stt,
            canChat: host.llm,
            onAnswer: keep,
            now: () => now);
    addTearDown(e.dispose);
    ExamRecord? done;
    var over = false;
    unawaited(e.run().then((r) {
      done = r;
      over = true;
    }));
    await pumpEventQueue();
    for (var i = 0; i < answers && !over; i++) {
      expect(e.stage, ExamStage.yourTurn, reason: 'answer $i');
      now = now.add(Duration(seconds: seconds));
      // The third thing said in the discussion settles it.
      final talked = e.turns
          .where((t) =>
              t.part == ExamPart.discussion && t.who == ExamVoice.you)
          .length;
      e.finishAnswer('Jah', lastWord: e.dialogue && talked == 2);
      await pumpEventQueue();
    }
    return (saved, done, e);
  }

  for (final (name, typed, stt, llm) in [
    ('typed', true, true, true),
    ('spoken', false, true, true),
    ('spoken without a model', false, true, false),
    ('only recorded', false, false, false),
  ]) {
    test('$name: cut after any answer, it ends as if it had not been',
        () async {
      FakeExamHost host() => FakeExamHost()
        ..stt = stt
        ..llm = llm;
      now = start;
      final (_, whole, _) = await sit(host(), typed: typed);
      expect(whole!.complete, isTrue);
      final n = whole.mine.length;
      expect(n, greaterThan(15));
      for (var k = 1; k <= n; k++) {
        now = start;
        final (saved, _, _) = await sit(host(), typed: typed, answers: k);
        expect(saved!.rest, isNotNull);
        expect(saved.complete, isFalse);
        now = now.add(const Duration(days: 1));
        final (_, done, e) = await sit(host(), typed: typed, cut: saved);
        expect(done!.id, saved.id);
        expect([for (final t in done.turns) t.toJson()],
            [for (final t in whole.turns) t.toJson()],
            reason: 'cut after $k');
        expect(done.task1Seconds, whole.task1Seconds, reason: 'cut after $k');
        expect(done.task2Seconds, whole.task2Seconds, reason: 'cut after $k');
        expect(done.rest, isNull);
        expect(done.dialogue, whole.dialogue);
        // The day in between is not study, the time before the cut is.
        expect(e.spent.inSeconds, n * 12, reason: 'cut after $k');
      }
    });
  }

  test('an answer Whisper had not finished is written down first', () async {
    now = start;
    final slow = FakeExamHost()..whisper = Completer();
    // Up to the first answer in the discussion, which the partner waits for.
    final (saved, _, _) = await sit(slow, typed: false, answers: 7);
    expect(saved!.mine.last.part, ExamPart.discussion);
    expect(saved.mine.every((t) => t.text == null), isTrue);
    final host = FakeExamHost();
    final (_, done, _) = await sit(host, typed: false, cut: saved);
    expect(done!.mine.every((t) => t.text != null), isTrue);
    expect(host.chats.first.$2.last.content, 'vastus 07.wav');
    expect(done.dialogue, isTrue);
  });

  test('answers still get their text when a continued exam is ended at once',
      () async {
    now = start;
    final (saved, _, _) = await sit(
        FakeExamHost()..whisper = Completer(), typed: false, answers: 4);
    final e = ExamController.resume(saved!,
        paper: ExamPaper.of(bank, saved)!,
        io: FakeExamHost(),
        canTranscribe: true,
        canChat: true,
        now: () => now);
    addTearDown(e.dispose);
    final result = e.run();
    e.end();
    final done = (await result)!;
    expect([for (final t in done.mine) t.text],
        ['vastus 01.wav', 'vastus 02.wav', 'vastus 03.wav', 'vastus 04.wav']);
    expect(done.rest, isNull);
    expect(e.transcriptFailed, isFalse);
  });

  test('recordings that are gone do not stop the exam', () async {
    now = start;
    final (saved, _, _) = await sit(
        FakeExamHost()..whisper = Completer(), typed: false, answers: 7);
    final (_, done, e) = await sit(
        FakeExamHost()..deleted.add(saved!.id), typed: false, cut: saved);
    expect(done!.complete, isTrue);
    expect(e.transcriptFailed, isTrue);
  });

  test('an exam the learner stopped is over', () async {
    now = start;
    final (_, _, e) = await sit(FakeExamHost(), typed: true, answers: 3);
    ExamRecord? last;
    final ended = ExamController.resume(
        ExamRecord.fromPayload('ps-1', start, null,
            (await sit(FakeExamHost(), typed: true, answers: 3)).$1!.toPayload()),
        paper: e.paper,
        io: FakeExamHost(),
        canTranscribe: true,
        canChat: true,
        onAnswer: (r) => last = copy(r),
        now: () => now);
    final result = ended.run();
    await pumpEventQueue();
    ended.end();
    expect((await result)!.rest, isNull);
    expect(last?.rest, isNull);
    ended.dispose();
  });

  test('records of earlier versions and unknown tasks are left as they are',
      () async {
    now = start;
    final (saved, _, _) = await sit(FakeExamHost(), typed: true, answers: 3);
    final old = copy(saved!)..rest = null;
    expect(copy(old).rest, isNull);
    expect(ExamPaper.of(bank, old), isNull);
    expect(ExamPaper.of(SpeakingBank(const [], bank.cards), saved), isNull);
  });

  group('on screen', () {
    late RadaDb db;
    late Repo repo;
    late FakeExamHost host;

    Future<void> show(WidgetTester tester, [String mode = 'en']) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: vaikus.toThemeData(),
          home: Scaffold(
              body: ExamTab(
                  repo: repo, tokens: vaikus, l: L10n(mode), host: host))));
      await settle(tester);
    }

    Future<void> begin(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      rootBundle.clear();
      db = (await tester.runAsync(seededDb))!;
      addTearDown(() => tester.runAsync(db.close));
      repo = Repo(db);
      host = FakeExamHost();
      await show(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Type'));
      await settle(tester);
      await tester.tap(find.text('Start exam'));
      await settle(tester);
    }

    Future<void> answer(WidgetTester tester, int times) async {
      for (var i = 0; i < times; i++) {
        await tester.enterText(find.byType(TextField), 'Tere');
        await tester.tap(find.text('Done'));
        await settle(tester);
      }
    }

    Future<List<ExamRecord>> exams(WidgetTester tester) async =>
        (await tester.runAsync(repo.speakingExams))!;

    Future<void> shot(WidgetTester tester, String name) async {
      expect(tester.takeException(), isNull, reason: name);
      if (_shots == null) return;
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      await tester.runAsync(() async {
        final i = await layer.toImage(Offset.zero & const Size(360, 1100));
        final b = await i.toByteData(format: ui.ImageByteFormat.png);
        await File('$_shots/$name.png').writeAsBytes(b!.buffer.asUint8List());
      });
    }

    testWidgets('the app was closed: continue to the end, as one exam',
        (tester) async {
      await begin(tester);
      await answer(tester, 3);
      for (final mode in ['et', 'both', 'en']) {
        await show(tester, mode);
        await shot(tester, 'cut-$mode');
      }
      expect(find.text('This exam was cut off'), findsOneWidget);
      expect(find.textContaining('3 answers are saved'), findsOneWidget);
      expect(find.text('Earlier attempts'), findsNothing);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      await shot(tester, 'cut-go');
      await answer(tester, 4);
      // Cut off once more, now in the discussion.
      await show(tester);
      expect(find.textContaining('7 answers are saved'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'Sobib');
      await tester.tap(find.text('Done, we agree'));
      await settle(tester);
      await answer(tester, 10);
      expect(find.textContaining('TASK 1: Good.'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('This exam was cut off'), findsNothing);
      expect(find.text('Earlier attempts'), findsOneWidget);
      final r = (await exams(tester)).single;
      expect(r.complete, isTrue);
      expect(r.mine, hasLength(18));
      final log = (await tester.runAsync(() => db.select(db.activityLog).get()))!;
      expect(log, hasLength(1));
      expect(host.deleted, isEmpty);
    });

    testWidgets('or finish it where it is', (tester) async {
      await begin(tester);
      await answer(tester, 2);
      await show(tester);
      await tester.tap(find.text('Finish and see report'));
      await settle(tester);
      expect(find.textContaining('TASK 1: Good.'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('This exam was cut off'), findsNothing);
      expect((await exams(tester)).single.rest, isNull);
    });

    testWidgets('discarding a continued exam removes all of it',
        (tester) async {
      await begin(tester);
      await answer(tester, 2);
      await show(tester);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.tap(find.text('Discard'));
      await settle(tester);
      expect(find.text('This exam was cut off'), findsNothing);
      expect(await exams(tester), isEmpty);
      expect(host.deleted, hasLength(1));
    });

    testWidgets('one cut off in a full mock still counts for that mock',
        (tester) async {
      await begin(tester);
      await answer(tester, 7);
      final mock = FullMock(
          id: 'full-1',
          startedAt: start,
          paper: 'booklet',
          writing: [(task: 'kiri', text: 'Tere')],
          writingSeconds: 600,
          skipped: {MockPart.listening, MockPart.reading});
      await tester.runAsync(() => repo.saveFullMock(mock));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
          theme: vaikus.toThemeData(),
          home: FullMockScreen(
              repo: repo,
              tokens: vaikus,
              l: const L10n('en'),
              show: mock,
              assets: FakeAssets(db),
              host: host)));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.play_arrow));
      await settle(tester);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'Sobib');
      await tester.tap(find.text('Done, we agree'));
      await settle(tester);
      await answer(tester, 10);
      await tester.pageBack();
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      final id = (await exams(tester)).single.id;
      expect((await tester.runAsync(repo.fullMocks))!.single.speakingId, id);
    });

    testWidgets('another device shows it, but does not go on with it',
        (tester) async {
      await begin(tester);
      await answer(tester, 2);
      await tester.runAsync(() => repo.setSetting('exams_open', ''));
      await show(tester);
      expect(find.text('Continue'), findsNothing);
      expect(find.textContaining('not finished'), findsOneWidget);
    });
  });
}
