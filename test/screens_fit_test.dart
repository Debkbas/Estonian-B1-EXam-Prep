import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/app.dart';
import 'package:rada/data/dictation_repo.dart';
import 'package:rada/data/forms_repo.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/progress_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/verb_case_repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/answer_keys.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/full_mock.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/listening.dart';
import 'package:rada/domain/milestones.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/domain/writing_tasks.dart';
import 'package:rada/features/practice/dictation_screen.dart';
import 'package:rada/features/practice/drill_screen.dart';
import 'package:rada/features/practice/exercises_screen.dart';
import 'package:rada/features/practice/listening_task_screen.dart';
import 'package:rada/features/practice/mission_screen.dart';
import 'package:rada/features/practice/missions_screen.dart';
import 'package:rada/features/practice/mistakes_screen.dart';
import 'package:rada/features/practice/reading_task_screen.dart';
import 'package:rada/features/practice/verb_cases_screen.dart';
import 'package:rada/features/speech/write_tab.dart';
import 'package:rada/features/trail/exam_sheet.dart';
import 'package:rada/features/trail/milestones_card.dart';
import 'package:rada/features/trail/progress_screen.dart';
import 'package:rada/features/vault/full_mock_screen.dart';
import 'package:rada/features/vault/mock_run_screen.dart';
import 'package:rada/features/vault/mock_task.dart';
import 'package:rada/features/vault/vault_screen.dart';
import 'package:rada/features/vault/writing_mock_screen.dart';
import 'package:rada/features/vocab/forms_screen.dart';
import 'package:rada/features/vocab/known_check_screen.dart';
import 'package:rada/features/vocab/review_screen.dart';
import 'package:rada/features/vocab/vocab_screen.dart';
import 'package:rada/theme/themes.dart';

import 'practice_journey_test.dart' show FakeConfig, FakeSpeaker, FakeTts;
import 'practice_test.dart' show Script;
import 'support/fake_exam_host.dart';
import 'support/fonts.dart';
import 'support/helpers.dart';
import 'time_journey_test.dart' show FakeAssets;

/// Every screen of the area on a small phone with large text and on a Mac:
/// nothing may be cut off.
void main() {
  setUpAll(loadFonts);

  for (final (size, scale, lang, theme) in [
    (const Size(360, 640), 1.0, 'both', vaikus),
    (const Size(360, 640), 1.3, 'both', vaikusDark),
    (const Size(360, 640), 2.0, 'both', vaikus),
    (const Size(360, 640), 2.0, 'en', vaikus),
    (const Size(360, 640), 2.0, 'et', pohjavalgus),
    (const Size(800, 600), 1.0, 'both', vaikusDark),
    (const Size(1400, 900), 1.0, 'en', pohjavalgus),
  ]) {
    testWidgets('fits: ${size.width.round()}x${size.height.round()} $scale $lang',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final empty = Directory.systemTemp.createTempSync('rada_test');
      addTearDown(() => empty.deleteSync(recursive: true));
      for (final (channel, answer) in [
        ('plugins.flutter.io/path_provider', empty.path),
        ('com.llfbandit.record/messages', null),
      ]) {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            MethodChannel(channel), (_) async => answer);
      }
      final db = (await tester.runAsync(seededDb))!;
      addTearDown(() => tester.runAsync(db.close));
      final repo = Repo(db);
      final l = L10n(lang);
      final practice =
          PracticeRepo(repo, (a) async => seedFile(a.split('/').last));
      final verbs = VerbCaseRepo(repo, (a) async => seedFile(a.split('/').last));
      final forms = FormsRepo(repo, (a) async => seedFile(a.split('/').last));
      final vocab = VocabRepo(repo);
      final mistakes = MistakeRepo(repo);
      final speaker = FakeSpeaker(FakeTts());
      final config = FakeConfig(Script([]));

      final wrong = <String>{};
      var at = '';
      final before = FlutterError.onError;
      FlutterError.onError = (d) {
        final where = RegExp(r'[a-z_]+\.dart:\d+')
            .allMatches(d.toString())
            .map((m) => m.group(0)!)
            .where((s) => !s.startsWith('screens_fit'))
            .take(1)
            .join();
        wrong.add('$at: ${d.exceptionAsString().split('\n').first} $where');
      };

      // The largest size seen: while scrolling, a part may be out of sight.
      final heights = <String, double>{};
      Future<void> fingers() async {
        if (size.width != 360 || scale != 1) return;
        final r = await androidTapTargetGuideline.evaluate(tester);
        for (final m in RegExp(r'label: "(.*?)".*?found Size\((.*?)\)')
            .allMatches((r.reason ?? '').replaceAll(RegExp(r'\s+'), ' '))) {
          final [w, h] = m[2]!.split(', ').map(double.parse).toList();
          final name = '$at: "${m[1]}"';
          // Whole, but partly behind the edge of a scroll view.
          final button = find.ancestor(
              of: find.text(m[1]!),
              matching: find.bySubtype<ButtonStyleButton>()).evaluate();
          if (button.isNotEmpty &&
              button.every((b) => b.size!.shortestSide >= 48)) {
            continue;
          }
          heights[name] = max(heights[name] ?? 0, min(w, h));
        }
      }

      Future<void> look(String name) async {
        at = name;
        await settle(tester);
        await fingers();
        for (var i = 0; i < 25; i++) {
          final s = find.byWidgetPredicate((w) =>
              w is Scrollable && w.axisDirection == AxisDirection.down);
          if (s.evaluate().isEmpty) break;
          final p = tester.state<ScrollableState>(s.last).position;
          if (!p.hasPixels || p.pixels >= p.maxScrollExtent) break;
          p.jumpTo((p.pixels + size.height * .6).clamp(0, p.maxScrollExtent));
          await tester.pump();
          await fingers();
        }
        await tester.pump();
      }

      Future<void> show(String name, Widget home) async {
        at = name;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(MaterialApp(theme: theme.toThemeData(), home: home));
        await look(name);
      }

      Future<void> data() => tester.runAsync(() async {
            await repo.setSetting('ui_lang', lang);
            await mistakes.collect(const [
              Correction('Mul on kaks koer.', 'Mul on kaks koera.',
                  'partitive after a number'),
              Correction('Homme ma lähen tööle.', 'Homme lähen ma tööle.', ''),
              Correction('Kuulilennuteetunneliluuk on lahti.',
                  'Kuulilennuteetunneliluugid on lahti.', ''),
            ], source: 'letter', verified: false);
            for (final c in (await vocab.session()).take(6)) {
              await vocab.grade(
                  c, Grade.easy, outcomes(c.srs, DateTime.now())[Grade.easy]!);
            }
            await repo.setExamDate(addDays(dayOf(DateTime.now()), 40));
            for (final s in ['kuulamine', 'lugemine']) {
              await repo.saveMockResult(
                  section: s,
                  assetId: 'x',
                  given: const [],
                  correct: const [],
                  pct: 62,
                  durationS: 600);
            }
            for (final k in ['course', 'vocab', 'speech', 'exam_prep', 'writing']) {
              await repo.logActivity(95, k);
            }
            await repo.saveFullMock(FullMock(
                id: 'full-1',
                startedAt: DateTime.now(),
                writing: [(task: 'Kirjuta kiri.', text: 'Tere! ' * 40)],
                writingSeconds: 1800,
                listening: 60,
                reading: 71,
                skipped: {MockPart.speaking}));
          });

      Future<void> all(String state) async {
        await show('$state vocab', VocabScreen(vocab: vocab, tokens: theme, l: l, speak: (_) async {}));
        await tester.tap(find.byIcon(Icons.add));
        await look('$state card dialog');
        await show('$state review', ReviewScreen(
            vocab: vocab, tokens: theme, l: l, speak: (_) async => throw 'x'));
        if (find.byType(FilledButton).evaluate().isNotEmpty) {
          await tester.tap(find.byType(FilledButton));
          await look('$state review back');
        }
        await show('$state check', KnownCheckScreen(
            vocab: vocab, tokens: theme, l: l, speak: (_) async => throw 'x'));
        await tester.tap(find.byIcon(Icons.volume_up));
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await look('$state check meaning');
        await show('$state verbs', VerbCasesScreen(repo: verbs, tokens: theme, l: l));
        if (find.byType(TextField).evaluate().isNotEmpty) {
          await tester.enterText(find.byType(TextField), 'kuulilennuteetunneliluuk');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await look('$state verbs answer');
        }
        await show('$state dictation', DictationScreen(
            repo: DictationRepo(repo), tokens: theme, l: l, speaker: speaker));
        if (find.byType(TextField).evaluate().isNotEmpty) {
          await tester.enterText(find.byType(TextField), 'kuulilennuteetunneliluuk');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await look('$state dictation answer');
        }
        await show('$state forms', FormsScreen(repo: forms, tokens: theme, l: l));
        if (find.byType(TextField).evaluate().isNotEmpty) {
          for (var i = 0; i < 2; i++) {
            await tester.enterText(find.byType(TextField).at(i), 'kuulilennuteetunneliluuk');
          }
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await look('$state forms checked');
        }
        await show('$state mistakes', MistakesScreen(repo: mistakes, tokens: theme, l: l));
        if (find.byIcon(Icons.expand_more).evaluate().isNotEmpty) {
          await tester.tap(find.byIcon(Icons.expand_more).last, warnIfMissed: false);
          await look('$state mistakes open');
        }
        await show('$state vault', VaultScreen(repo: repo, tokens: theme, l: l));
        await tester.tap(find.byType(Tab).last);
        await look('$state history');
        await show('$state full mock', FullMockScreen(
            repo: repo, tokens: theme, l: l, assets: FakeAssets(db), host: FakeExamHost()));
        await show('$state progress', ProgressScreen(repo: ProgressRepo(repo), tokens: theme, l: l));
        at = '$state home';
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(RadaApp(
            db: db, syncConfigured: false, initialThemeName: theme.name));
        await look('$state home');
        await tester.tap(find.byIcon(Icons.settings_outlined));
        await look('$state settings');
      }

      await tester.runAsync(() => repo.setSetting('ui_lang', lang));
      await all('empty');
      await data();
      await all('full');
      await tester.runAsync(() => afterBreak(vocab, 300));
      await show('break vocab', VocabScreen(
          vocab: vocab, tokens: theme, l: l, speak: (_) async {}));

      final drills = (await tester.runAsync(mistakes.all))!;
      for (final m in drills) {
        await show('drill ${m.kind}', DrillScreen(
            key: UniqueKey(), repo: mistakes, drills: [m], tokens: theme, l: l));
        if (find.byType(TextField).evaluate().isNotEmpty) {
          await tester.enterText(find.byType(TextField), 'valesti');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await look('drill checked ${m.kind}');
        }
      }
      for (final skill in Skill.values) {
        await show('$skill list', ExercisesScreen(
            skill: skill, repo: practice, tokens: theme, l: l, config: config, speaker: speaker));
        final e = (await tester.runAsync(() => practice.exercises(skill)))!.first;
        await show('$skill task', skill == Skill.reading
            ? ReadingTaskScreen(repo: practice, entry: e, tokens: theme, l: l)
            : ListeningTaskScreen(
                repo: practice, entry: e, speaker: speaker, tokens: theme, l: l));
      }
      final dead = FakeSpeaker(FakeTts()..works = false);
      await show('no voice', ListeningTaskScreen(
          repo: practice,
          entry: (await tester.runAsync(() => practice.exercises(Skill.listening)))!.first,
          speaker: dead, tokens: theme, l: l));
      await show('missions', MissionsScreen(
          repo: practice, tokens: theme, l: l, config: config, speaker: speaker));
      final m = (await tester.runAsync(practice.missions))!.first.mission;
      await show('mission', MissionScreen(
          repo: practice, mission: m, tokens: theme, l: l, config: config, speaker: speaker));
      final did = find.byIcon(Icons.flag_outlined);
      if (did.evaluate().isNotEmpty) {
        await tester.tap(did, warnIfMissed: false);
        await look('mission report');
      }
      await show('new full mock', FullMockScreen(
          key: UniqueKey(), repo: repo, tokens: theme, l: l,
          show: FullMock(id: 'x', startedAt: DateTime.now()),
          assets: FakeAssets(db), host: FakeExamHost()));
      await show('full mock result', FullMockScreen(
          key: UniqueKey(), repo: repo, tokens: theme, l: l,
          show: (await tester.runAsync(repo.fullMocks))!.first,
          assets: FakeAssets(db), host: FakeExamHost()));
      await show('writing', WritingMockScreen(tokens: theme, l: l));
      for (final kind in WritingKind.values) {
        await show('write ${kind.name}', Scaffold(
            body: WriteTab(repo: repo, tokens: theme, l: l, config: config, kind: kind)));
        await tester.tap(find.byIcon(Icons.lightbulb_outline));
        await look('write ${kind.name} phrases');
      }
      final assets = (await tester.runAsync(repo.examAssets))!;
      for (final s in ['kuulamine', 'lugemine']) {
        await show('run $s', MockRunScreen(
            repo: repo, assets: FakeAssets(db), tokens: theme, l: l,
            title: l.t('Listening', 'Kuulamine'), section: s,
            tasks: s == 'kuulamine'
                ? sectionTasks('samples', s, assets)
                : [MockTask(sheet: assets.first, key: const SampleKey(1, ['a', 'pikk vastus / teine pikk vastus']))]));
        if (s == 'lugemine') {
          await tester.ensureVisible(find.byIcon(Icons.check));
          await tester.tap(find.byIcon(Icons.check));
          await look('run result');
        }
      }
      await show('exam sheet', Scaffold(body: ExamSheet(plan: null, tokens: theme, l: l, now: DateTime(2027, 2, 10))));
      await show('postcard', PostcardScreen(
          card: postcard(
                  now: DateTime(2026, 12, 24),
                  minutesByDay: {for (var i = 0; i < 28; i++) DateTime(2026, 12, 1 + i): 180},
                  goal: 25,
                  newWords: const [(et: 'Ma ostan leiba.', en: 'I buy bread.')])!,
          tokens: theme, l: l));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 15));
      FlutterError.onError = before;
      expect(wrong.join('\n'), '');
      expect(
          [
            for (final e in heights.entries)
              // The weeks of the time chart are touched along its width.
              if (!e.key.startsWith('full progress')) '${e.key} ${e.value}'
          ].join('\n'),
          '');
    });
  }
}
