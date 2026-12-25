import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/listening.dart';
import 'package:rada/domain/missions.dart';
import 'package:rada/domain/study_clock.dart';
import 'package:rada/features/practice/exercises_screen.dart';
import 'package:rada/features/practice/missions_screen.dart';
import 'package:rada/features/speech/converse_tab.dart';
import 'package:rada/features/speech/pronounce_tab.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/features/vocab/vocab_screen.dart';
import 'package:rada/services/llm_service.dart';
import 'package:rada/services/stt_service.dart';
import 'package:rada/theme/themes.dart';

import 'practice_journey_test.dart' show FakeSpeaker, FakeTts;
import 'support/fonts.dart';
import 'support/helpers.dart';

class _Brain implements LlmService, SttService {
  /// How long the learner has to wait.
  void Function() wait = () {};
  @override
  String get backendLabel => 'cloud';
  @override
  Future<String> chat(
      {required String system, required List<ChatMsg> messages}) async {
    wait();
    return 'Tore!\n---\n✓';
  }

  @override
  Future<String> transcribe(String audioFilePath) async {
    wait();
    return 'tere';
  }
}

class _Config extends SpeechConfig {
  final _Brain brain;
  _Config(this.brain)
      : super(
            sttUrl: '',
            llmMode: 'cloud',
            lmstudioUrl: '',
            lmstudioModel: '',
            anthropicKey: '',
            anthropicModel: '',
            ttsVoice: 'mari');
  @override
  LlmService get llm => brain;
  @override
  SttService get stt => brain;
}

class _Mic implements DrillRecorder {
  @override
  Future<bool> allowed() async => true;
  @override
  Future<void> start() async {}
  @override
  Future<String?> stop() async => '/drill.wav';
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  void dispose() {}
}

/// Deleting can be taken back, and talking counts for as long as it took.
void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;
  late PracticeRepo practice;
  const l = L10n('en');

  Future<void> start(WidgetTester tester, Widget Function() home) async {
    tester.view.physicalSize = const Size(500, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final c in [
      'plugins.flutter.io/path_provider',
      'com.llfbandit.record/messages'
    ]) {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
    repo = Repo(db);
    practice = PracticeRepo(repo, (a) async => seedFile(a.split('/').last));
    await tester.pumpWidget(
        MaterialApp(theme: vaikus.toThemeData(), home: home()));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  group('undo', () {
    testWidgets('an exercise comes back with its answers', (tester) async {
      await start(tester, () => const SizedBox());
      final task = (await tester
              .runAsync(() => practice.exercises(Skill.reading)))!
          .first
          .task;
      final own = ListenEntry(
          ListenTask.fromJson({...task.toJson(), 'id': 'own', 'title': 'Oma'}),
          skill: Skill.reading,
          backend: 'cloud');
      await tester.runAsync(() => practice
          .saveExercise(own, [for (final q in task.questions) q.answer]));
      await tester.pumpWidget(MaterialApp(
          theme: vaikus.toThemeData(),
          home: ExercisesScreen(
              repo: practice,
              tokens: vaikus,
              l: l,
              skill: Skill.reading,
              config: _Config(_Brain()),
              speaker: FakeSpeaker(FakeTts()))));
      await settle(tester);
      await tap(tester, find.byIcon(Icons.delete_outline));
      expect(find.text('Oma'), findsNothing);
      expect(find.text('Removed “Oma”'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, find.text('Undo'));
      expect(find.text('Oma'), findsOneWidget);
      final back = (await tester
              .runAsync(() => practice.exercises(Skill.reading)))!
          .firstWhere((e) => e.task.title == 'Oma');
      expect(back.given, isNotNull);
    });

    testWidgets('a mission comes back with its reports', (tester) async {
      await start(tester, () => const SizedBox());
      await tester.runAsync(() async {
        final m = await practice.addOwnMission('Koosolek');
        await practice.report(m, Outcome.well, 'läks hästi');
      });
      await tester.pumpWidget(MaterialApp(
          theme: vaikus.toThemeData(),
          home: MissionsScreen(
              repo: practice,
              tokens: vaikus,
              l: l,
              config: _Config(_Brain()),
              speaker: FakeSpeaker(FakeTts()))));
      await settle(tester);
      await tap(tester, find.text('Koosolek'));
      await tap(tester, find.byIcon(Icons.delete_outline));
      expect(find.text('Koosolek'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, find.text('Undo'));
      expect(find.text('Koosolek'), findsOneWidget);
      expect(find.text('Done for real: 1×'), findsOneWidget);
    });
  });

  testWidgets('a tap beside the word window asks before the text goes',
      (tester) async {
    await start(tester, () => const SizedBox());
    await tester.pumpWidget(MaterialApp(
        theme: vaikus.toThemeData(),
        home: VocabScreen(vocab: VocabRepo(repo), tokens: vaikus, l: l)));
    await settle(tester);
    const beside = Offset(5, 5);

    // Nothing written: it simply closes.
    await tap(tester, find.byIcon(Icons.add));
    await tester.tapAt(beside);
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);

    await tap(tester, find.byIcon(Icons.add));
    await tester.enterText(find.widgetWithText(TextField, 'Eesti'), 'kassikuld');
    await tester.pump();
    await tester.tapAt(beside);
    await settle(tester);
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tap(tester, find.text('Keep going'));
    expect(find.text('kassikuld'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'English'), 'pyrite');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    final cards = (await tester.runAsync(VocabRepo(repo).all))!;
    expect(cards.where((c) => c.et == 'kassikuld'), hasLength(1));
  });

  group('study time', () {
    late DateTime now;
    Future<List<ActivityLogData>> log(WidgetTester tester) async =>
        (await tester.runAsync(() => db.select(db.activityLog).get()))!;

    testWidgets('a conversation counts its minutes, not its replies',
        (tester) async {
      now = DateTime(2026, 12, 25, 10);
      final brain = _Brain();
      late TabController tabs;
      await start(tester, () => const SizedBox());
      await tester.pumpWidget(MaterialApp(
          theme: vaikus.toThemeData(),
          home: DefaultTabController(
            length: 3,
            initialIndex: 1,
            child: Builder(builder: (context) {
              tabs = DefaultTabController.of(context);
              return Scaffold(
                  body: TabBarView(children: [
                const SizedBox(),
                ConverseTab(
                    repo: repo,
                    tokens: vaikus,
                    l: l,
                    config: _Config(brain),
                    speaker: FakeSpeaker(FakeTts()),
                    clock: StudyClock(() => now)),
                const SizedBox(),
              ]));
            }),
          )));
      await settle(tester);
      Future<void> say(Duration after) async {
        await tester.enterText(find.byType(TextField), 'Tere');
        now = now.add(after);
        await tap(tester, find.byIcon(Icons.send));
      }

      Future<int> total() async =>
          (await log(tester)).fold<int>(0, (a, e) => a + e.minutes);

      for (var i = 0; i < 6; i++) {
        await say(const Duration(seconds: 20));
      }
      expect(await log(tester), hasLength(6)); // the milestone counts replies
      expect(await total(), 2);

      // Waiting for the model is not study.
      brain.wait = () => now = now.add(const Duration(minutes: 5));
      await say(const Duration(minutes: 1));
      expect(await total(), 3);
      brain.wait = () {};
      await say(const Duration(minutes: 1));
      expect(await total(), 4);

      // Nor is time on another tab, though this one stays alive.
      tabs.animateTo(2);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      now = now.add(const Duration(minutes: 8));
      tabs.animateTo(1);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await say(const Duration(minutes: 1));
      expect(await total(), 5);
    });

    testWidgets('reading aloud counts its minutes, not its sentences',
        (tester) async {
      now = DateTime(2026, 12, 25, 10);
      await start(tester, () => const SizedBox());
      await tester.pumpWidget(MaterialApp(
          theme: vaikus.toThemeData(),
          home: Scaffold(
              body: PronounceTab(
                  repo: repo,
                  tokens: vaikus,
                  l: l,
                  config: _Config(_Brain()),
                  speaker: FakeSpeaker(FakeTts()),
                  recorder: _Mic(),
                  clock: StudyClock(() => now)))));
      await settle(tester);
      for (var i = 0; i < 4; i++) {
        await tap(tester, find.text('Speak'));
        now = now.add(const Duration(seconds: 15));
        await tap(tester, find.text('Stop'));
        await tap(tester, find.text('Next'));
      }
      final rows = await log(tester);
      expect(rows, hasLength(4));
      expect(rows.fold<int>(0, (a, e) => a + e.minutes), 1);
      expect(rows.every((r) => r.detailJson!.contains('score')), isTrue);
    });
  });
}
