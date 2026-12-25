import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/progress_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/speaking_repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/mistakes.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/features/speech/pronounce_tab.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/features/trail/progress_screen.dart';
import 'package:rada/features/trail/trend_chart.dart';
import 'package:rada/services/stt_service.dart';
import 'package:rada/theme/themes.dart';
import 'package:rada/theme/tokens.dart';

import 'practice_journey_test.dart' show FakeSpeaker, FakeTts;
import 'support/fonts.dart';
import 'support/helpers.dart';

final _shots = Platform.environment['RADA_SHOTS'];

class FakeRecorder implements DrillRecorder {
  bool permission = true;
  @override
  Future<bool> allowed() async => permission;
  @override
  Future<void> start() async {}
  @override
  Future<String?> stop() async => 'mine.wav';
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  void dispose() {}
}

/// Hears whatever [says] holds; throws when it is null.
class FakeStt implements SttService {
  String? says;
  @override
  Future<String> transcribe(String path) async =>
      says ?? (throw Exception('no Whisper'));
}

class _Config extends SpeechConfig {
  @override
  final SttService stt;
  _Config(this.stt)
      : super(
            sttUrl: '',
            llmMode: 'cloud',
            lmstudioUrl: '',
            lmstudioModel: '',
            anthropicKey: '',
            anthropicModel: '',
            ttsVoice: 'mari');
}

void main() {
  setUpAll(loadFonts);
  late RadaDb db;
  late Repo repo;

  Future<void> start(WidgetTester tester, String lang, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    repo = Repo(db);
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

  Widget page(Widget home, [RadaTokens tokens = vaikus]) => RepaintBoundary(
      key: const Key('shot'),
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: tokens.toThemeData(),
          home: home));

  Future<void> settle(WidgetTester tester, [int times = 8]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  for (final lang in L10n.modes) {
    testWidgets('read aloud: missed words come back ($lang)', (tester) async {
      await start(tester, lang, const Size(360, 740));
      final l = L10n(lang);
      await tester.runAsync(() => MistakeRepo(repo).collect(const [
            Correction('Ma votan õun.', 'Ma võtan õuna.', ''),
          ], source: 'letter', verified: false));
      final stt = FakeStt(), mic = FakeRecorder();
      final speaker = FakeSpeaker(FakeTts());
      final speaking = SpeakingRepo(
          repo, PracticeRepo(repo, (a) async => seedFile(a.split('/').last)));
      await tester.pumpWidget(page(Scaffold(
          body: PronounceTab(
              repo: repo,
              tokens: vaikus,
              l: l,
              config: _Config(stt),
              speaker: speaker,
              speaking: speaking,
              recorder: mic))));
      await settle(tester);
      expect(find.text(l.t('From your mistakes', 'Sinu vigadest')),
          findsOneWidget);
      await shot(tester, 'r-$lang-1-start');

      final speak = find.text(l.short('Speak', 'Räägi'));
      Future<void> say(String? heard) async {
        stt.says = heard;
        await tester.tap(speak);
        await settle(tester, 3);
        await tester.tap(find.text(l.short('Stop', 'Stopp')));
        await settle(tester);
      }

      mic.permission = false;
      await tester.tap(speak);
      await settle(tester, 3);
      expect(find.textContaining(lang == 'et' ? 'luba puudub' : 'denied'),
          findsOneWidget);
      mic.permission = true;

      // Neither a missing Whisper nor silence counts as an attempt.
      await say(null);
      expect(find.textContaining('no Whisper'), findsOneWidget);
      await say('  ');
      expect((await tester.runAsync(speaking.attempts))!, isEmpty);

      await say('Ma votan ouna');
      expect(find.text('võtan → votan'), findsOneWidget);
      await shot(tester, 'r-$lang-2-missed');
      await tester.tap(find.byTooltip(l.t('Hear yourself', 'Kuula end')));
      await tester.pump(const Duration(seconds: 2));
      expect(speaker.played, ['mine.wav']);
      expect(find.text('õ → o'), findsOneWidget);

      // It returns after three others.
      final next = find.text(l.short('Next', 'Järgmine'));
      for (var i = 0; i < 3; i++) {
        await tester.tap(next);
        await settle(tester, 2);
        expect(find.text('võtan'), findsNothing);
      }
      await tester.tap(next);
      await settle(tester, 2);
      expect(find.text('võtan'), findsOneWidget);
      await say('ma võtan õuna');
      expect(
          find.text(l.t('Every word was understood', 'Iga sõna oli arusaadav')),
          findsOneWidget);
      await shot(tester, 'r-$lang-3-understood');

      await tester.ensureVisible(find.text(l.short('Practise', 'Harjuta')));
      await tester.tap(find.text(l.short('Practise', 'Harjuta')));
      await settle(tester, 3);
      expect(find.text(l.t('Only “õ”', 'Ainult „õ“')), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        final sentence = tester
            .widgetList<Text>(find.byWidgetPredicate(
                (w) => w is Text && w.style?.fontSize == 22))
            .map((w) => w.data)
            .join(' ');
        expect(sentence.toLowerCase(), contains('õ'));
        await tester.tap(next);
        await settle(tester, 2);
      }
      await shot(tester, 'r-$lang-4-sound');
      expect(tester.takeException(), isNull);
    });
  }

  /// Half a year of an ordinary learner.
  Future<void> halfYear() async {
    final now = DateTime.now(), r = Random(3);
    var n = 0;
    Future<void> log(DateTime at, int minutes, String kind, [Map? detail]) =>
        db.into(db.activityLog).insert(ActivityLogCompanion.insert(
            id: 'a${n++}',
            date: dayOf(at),
            minutes: minutes,
            kind: kind,
            detailJson: Value(detail == null ? null : jsonEncode(detail))));
    await db.transaction(() async {
      for (var day = 180; day >= 0; day--) {
        final at = addDays(now, -day);
        if (r.nextInt(6) == 0) continue;
        await log(at, 8 + r.nextInt(25), 'course');
        await log(at, 4 + r.nextInt(8), 'vocab');
        if (day < 120 && r.nextInt(3) == 0) {
          for (var i = 0; i < 4; i++) {
            await log(at, 1, 'speech', {
              'mode': 'pronounce',
              'score': min(100, 62 + (120 - day) / 5 + r.nextInt(16))
            });
          }
        }
        if (day % 9 == 0) await log(at, 20, 'writing');
        if (day % 14 == 0) await log(at, 30, 'exam_prep');
      }
      for (final (ago, section, pct) in [
        (75, 'kuulamine', 40.0), (60, 'lugemine', 52.0), //
        (40, 'kuulamine', 55.0), (33, 'lugemine', 71.0),
        (12, 'kuulamine', 68.0), (5, 'lugemine', 74.0),
      ]) {
        await db.into(db.mockExams).insert(MockExamsCompanion.insert(
            id: 'm$ago',
            startedAt: addDays(now, -ago),
            sectionsJson: jsonEncode({'section': section}),
            totalPct: Value(pct)));
      }
      final vocab = VocabRepo(repo);
      for (final (i, c) in (await vocab.all()).take(90).indexed) {
        var at = addDays(now, -170 + i * 2);
        for (var k = 0; k < 9 && at.isBefore(now); k++) {
          final card = (await vocab.byId(c.id))!;
          final grade = r.nextInt(9) == 0 ? Grade.again : Grade.good;
          final next = outcomes(card.srs, at)[grade]!;
          await vocab.grade(card, grade, next);
          at = next.due!.add(const Duration(minutes: 5));
        }
      }
      final mistakes = MistakeRepo(repo);
      await mistakes.collect([
        for (var i = 0; i < 9; i++)
          Correction('Mul on kaks koer $i.', 'Mul on kaks koera $i.', '')
      ], source: 'letter', verified: true, at: addDays(now, -100));
      for (final (i, m) in (await mistakes.all()).indexed) {
        var cur = m;
        for (var k = 0; k < (i < 3 ? 5 : (i < 6 ? 2 : 0)); k++) {
          await mistakes.answer(cur, true,
              now: addDays(now, -60 + i * 12 + drillSteps[k]));
          cur = (await mistakes.all()).firstWhere((x) => x.id == m.id);
        }
      }
    });
  }

  for (final (lang, size, tokens) in [
    ('both', const Size(360, 1900), vaikus),
    ('et', const Size(360, 1900), vaikusDark),
    ('en', const Size(1200, 1000), vaikus),
    ('both', const Size(1200, 1000), pohjavalgus),
  ]) {
    testWidgets('progress over time ($lang ${size.width} ${tokens.name})',
        (tester) async {
      await start(tester, lang, size);
      final l = L10n(lang);
      final name = 'g-$lang-${size.width.round()}';
      Widget screen() => page(
          ProgressScreen(
              key: UniqueKey(),
              repo: ProgressRepo(repo),
              tokens: tokens,
              l: l),
          tokens);
      await tester.pumpWidget(screen());
      await settle(tester);
      expect(find.byType(TrendChart), findsNothing);
      await shot(tester, '$name-1-empty');

      await tester.runAsync(halfYear);
      await tester.pumpWidget(screen());
      await settle(tester, 20);
      expect(find.byType(TrendChart), findsNWidgets(9));
      expect(find.textContaining('74%'), findsOneWidget);
      await shot(tester, '$name-2-weeks');

      // One tap shows the same week everywhere; a second one ends it.
      final chart = find.byType(TrendChart).at(1);
      final hint =
          find.text(l.t('Tap a chart to see a week', 'Nädala nägemiseks puuduta graafikut'));
      expect(hint, findsOneWidget);
      await tester.tap(chart);
      await tester.pump();
      expect(hint, findsNothing);
      await shot(tester, '$name-3-week');
      await tester.tap(chart);
      await tester.pump();
      expect(hint, findsOneWidget);

      await tester.tap(find.text(l.one('1 year', '1 aasta')));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, '$name-4-year');
      expect(tester.takeException(), isNull);
    });
  }
}
