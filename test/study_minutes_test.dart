import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/forms_repo.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/listening.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/domain/study_clock.dart';
import 'package:rada/features/course/course_webview_screen.dart';
import 'package:rada/features/practice/drill_screen.dart';
import 'package:rada/features/practice/listening_task_screen.dart';
import 'package:rada/features/practice/reading_task_screen.dart';
import 'package:rada/features/vault/writing_mock_screen.dart';
import 'package:rada/features/vocab/forms_screen.dart';
import 'package:rada/theme/themes.dart';

import 'practice_journey_test.dart' show FakeSpeaker, FakeTts;
import 'support/fonts.dart';
import 'support/helpers.dart';

/// A screen left open overnight is not a night of study.
void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;
  late DateTime now;
  const l = L10n('en');

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    now = DateTime(2026, 12, 24, 22);
    db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
    repo = Repo(db);
  }

  Future<void> show(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(MaterialApp(
        theme: vaikus.toThemeData(), home: home));
    await settle(tester);
  }

  Future<List<int>> minutes(WidgetTester tester) async => [
        for (final a in (await tester
            .runAsync(() => db.select(db.activityLog).get()))!)
          a.minutes
      ];

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.tap(find.text(text).first);
    await settle(tester);
  }

  for (final skill in Skill.values) {
    testWidgets('${skill.name}: the night does not count, nor the first try '
        'twice', (tester) async {
      await start(tester);
      final practice =
          PracticeRepo(repo, (a) async => seedFile(a.split('/').last));
      final e =
          (await tester.runAsync(() => practice.exercises(skill)))!.first;
      final clock = StudyClock(() => now);
      await show(
          tester,
          skill == Skill.reading
              ? ReadingTaskScreen(
                  repo: practice, entry: e, tokens: vaikus, l: l, clock: clock)
              : ListeningTaskScreen(
                  repo: practice,
                  entry: e,
                  speaker: FakeSpeaker(FakeTts()),
                  tokens: vaikus,
                  l: l,
                  clock: clock));
      Future<void> answer() async {
        if (skill == Skill.listening) {
          await tester.tap(find.byIcon(Icons.play_arrow));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.tap(find.byIcon(Icons.stop));
          await tester.pump(const Duration(seconds: 3));
        }
        for (final q in e.task.questions) {
          await tap(tester, q.options[q.answer]);
        }
        now = now.add(const Duration(minutes: 3));
        await tester.ensureVisible(find.text('Check'));
        for (var i = 0; i < 3; i++) {
          await tester.tap(find.text('Check'));
          await tester.runAsync(
              () => Future<void>.delayed(Duration(milliseconds: 50 * i)));
        }
        await settle(tester);
      }

      now = now.add(const Duration(hours: 9));
      await answer();
      await tap(tester, 'Do it again');
      await answer();
      expect(await minutes(tester), [3, 3]);
    });
  }

  testWidgets('drill and word forms: the night does not count',
      (tester) async {
    await start(tester);
    final r = MistakeRepo(repo);
    await tester.runAsync(() async {
      await r.collect(
          const [Correction('Ma lähen kool.', 'Ma lähen kooli.', 'case')],
          source: 'letter', verified: true);
      final vocab = VocabRepo(repo);
      final c = (await vocab.all()).firstWhere((c) => c.et == 'raamat');
      await vocab.grade(
          c, Grade.easy, outcomes(c.srs, DateTime.now())[Grade.easy]!);
    });
    Future<void> finish() async {
      now = now.add(const Duration(hours: 9));
      for (var i = 0; i < find.byType(TextField).evaluate().length; i++) {
        await tester.enterText(find.byType(TextField).at(i), 'x');
      }
      await tester.pump();
      now = now.add(const Duration(minutes: 2));
      await tap(tester, 'Check');
      await tap(tester, 'Next');
    }

    await show(
        tester,
        DrillScreen(
            repo: r,
            drills: (await tester.runAsync(r.all))!,
            tokens: vaikus,
            l: l,
            clock: StudyClock(() => now)));
    await finish();
    await show(
        tester,
        FormsScreen(
            repo: FormsRepo(repo, (_) async => seedFile('forms.tsv')),
            tokens: vaikus,
            l: l,
            clock: StudyClock(() => now)));
    await finish();
    expect(await minutes(tester), [2, 2]);
  });

  testWidgets('full mock writing: the night does not count', (tester) async {
    await start(tester);
    WritingResult? result;
    await show(
        tester,
        Builder(
            builder: (context) => TextButton(
                child: const Text('go'),
                onPressed: () async => result = await Navigator.of(context)
                    .push(MaterialPageRoute<WritingResult>(
                        builder: (_) => WritingMockScreen(
                            tokens: vaikus,
                            l: l,
                            clock: StudyClock(() => now)))))));
    await tap(tester, 'go');
    now = now.add(const Duration(hours: 9));
    await tester.enterText(find.byType(TextField).first, 'Tere!');
    await tester.pump();
    now = now.add(const Duration(minutes: 4));
    await tap(tester, 'Hand in');
    expect(result!.seconds, 240);
  });

  testWidgets('course: the minutes are kept when the app goes out of sight',
      (tester) async {
    await start(tester);
    final kept = <int>[];
    int? rest;
    await show(
        tester,
        Builder(
            builder: (context) => TextButton(
                child: const Text('go'),
                onPressed: () async => rest = await Navigator.of(context)
                    .push<int>(MaterialPageRoute(
                        builder: (_) => StudyTimeScreen(
                            title: 'Keeleklikk',
                            l: l,
                            clock: StudyClock(() => now),
                            save: (s) async => kept.add(s),
                            builder: (_) => const Text('page')))))));
    await tap(tester, 'go');
    now = now.add(const Duration(minutes: 7, seconds: 20));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(kept, [420]);
    now = now.add(const Duration(hours: 1));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    now = now.add(const Duration(minutes: 1));
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(rest, 80); // only what has not been kept yet
  });
}
