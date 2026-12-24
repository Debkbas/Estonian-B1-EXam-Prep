import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/features/speech/exam_tab.dart';
import 'package:rada/theme/themes.dart';

import 'support/fake_exam_host.dart';
import 'support/fonts.dart';
import 'support/helpers.dart';

/// Set RADA_SHOTS to a folder to keep a picture of every step.
final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  late RadaDb db;
  late FakeExamHost host;
  setUpAll(loadFonts);

  Future<void> open(WidgetTester tester, Size size, String mode) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
    await tester.pumpWidget(RepaintBoundary(
      key: const Key('shot'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: vaikus.toThemeData(),
        home: Scaffold(
          body: ExamTab(
              repo: Repo(db), tokens: vaikus, l: L10n(mode), host: host),
        ),
      ),
    ));
    await settle(tester);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    if (_shots == null) return;
    final box = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('shot')));
    await tester.runAsync(() async {
      final image = await box.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  Future<void> say(WidgetTester tester, String text,
      {String button = 'Done'}) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.text(button));
    await settle(tester);
  }

  setUp(() {
    host = FakeExamHost();
    // A file cached during one test never arrives in the next one's zone.
    rootBundle.clear();
  });

  for (final (name, size, mode) in [
    ('phone', const Size(360, 740), 'en'),
    ('phone-both', const Size(360, 740), 'both'),
    ('desktop', const Size(1200, 800), 'en'),
  ]) {
    testWidgets('a whole typed exam on $name', (tester) async {
      final l = L10n(mode);
      final done = l.short('Done', 'Valmis');
      await open(tester, size, mode);
      await tester.tap(find.text(l.short('Type', 'Kirjutan')));
      await settle(tester);
      await shot(tester, '$name-1-start');
      await tester.tap(find.text(l.short('Start exam', 'Alusta')));
      await settle(tester);
      await shot(tester, '$name-2-warmup');
      await say(tester, 'Tere, ma olen Mari', button: done);
      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
      await tester.tap(find.text(l.short('Show text', 'Näita teksti')));
      await settle(tester);
      expect(find.textContaining('Tänase vestluse teema on'), findsOneWidget);
      await shot(tester, '$name-3-question');
      for (var i = 0; i < 5; i++) {
        await say(tester, 'Vastus $i', button: done);
      }
      final agree = l.short('Done, we agree', 'Kokku lepitud');
      expect(find.text(agree), findsNothing);
      await say(tester, 'Lähme laupäeval', button: done);
      await tester.tap(find.text(l.short('Show text', 'Näita teksti')));
      await settle(tester);
      expect(find.textContaining('Kujutage ette'), findsNothing);
      await tester.tap(find.text(l.short('Show the task', 'Ülesanne')));
      await settle(tester);
      expect(find.textContaining('Kujutage ette'), findsOneWidget);
      await shot(tester, '$name-4-discussion');
      await say(tester, 'Sobib!', button: agree);
      await shot(tester, '$name-5-ask');
      for (var i = 0; i < 5; i++) {
        await say(tester, 'Kui palju see maksab?', button: done);
      }
      await shot(tester, '$name-6-answer');
      for (var i = 0; i < 5; i++) {
        await say(tester, 'Kaheksa eurot', button: done);
      }
      expect(find.text('Ma lähen kool  →  Ma lähen kooli\ncase'),
          findsOneWidget);
      expect(find.textContaining('18/25'), findsNothing);
      await shot(tester, '$name-7-report');
      await tester.pageBack();
      await settle(tester);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      await shot(tester, '$name-8-history');
      final minutes = await tester.runAsync(Repo(db).minutesByDay);
      expect(minutes!.values.single, greaterThan(0));
    });
  }

  testWidgets('recorded only: stop early and still get a report',
      (tester) async {
    host
      ..stt = false
      ..llm = false;
    await open(tester, const Size(360, 740), 'en');
    expect(find.textContaining('Whisper cannot be reached'), findsOneWidget);
    await shot(tester, 'norec-1-start');
    await tester.tap(find.text('Start exam'));
    await settle(tester);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1100)));
    await tester.tap(find.text('Done'));
    await settle(tester);
    await shot(tester, 'norec-2-question');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Stop the exam?'), findsOneWidget);
    await shot(tester, 'norec-3-stop');
    await tester.tap(find.text('Finish and see report'));
    await settle(tester);
    expect(find.textContaining('Your answers were only recorded'),
        findsOneWidget);
    await tester.scrollUntilVisible(find.byIcon(Icons.play_arrow).first, 200);
    await tester.tap(find.byIcon(Icons.play_arrow).first);
    await settle(tester);
    expect(host.played.last, endsWith('/01.wav'));
    expect(host.chats, isEmpty);
    await shot(tester, 'norec-4-report');
  });

  testWidgets('discard leaves nothing behind', (tester) async {
    await open(tester, const Size(360, 740), 'en');
    await tester.tap(find.text('Type'));
    await settle(tester);
    await tester.tap(find.text('Start exam'));
    await settle(tester);
    await say(tester, 'Tere');
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tester.tap(find.text('Discard'));
    await settle(tester);
    expect(find.text('Start exam'), findsOneWidget);
    expect(await tester.runAsync(Repo(db).speakingExams), isEmpty);
    expect(host.deleted, hasLength(1));
  });

  testWidgets('no microphone permission is explained', (tester) async {
    host.mic = false;
    await open(tester, const Size(360, 740), 'en');
    await tester.tap(find.text('Start exam'));
    await settle(tester);
    expect(find.textContaining('microphone is not allowed'), findsOneWidget);
  });

  testWidgets('failed feedback can be tried again', (tester) async {
    host.chatFails = true;
    await open(tester, const Size(360, 740), 'en');
    await tester.tap(find.text('Type'));
    await settle(tester);
    await tester.tap(find.text('Start exam'));
    await settle(tester);
    await say(tester, 'Tere');
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tester.tap(find.text('Finish and see report'));
    await settle(tester);
    expect(find.textContaining('model down'), findsOneWidget);
    host.chatFails = false;
    await tester.tap(find.text('Get feedback'));
    await settle(tester);
    expect(find.textContaining('TASK 1: Good.'), findsOneWidget);
    final saved = await tester.runAsync(Repo(db).speakingExams);
    expect(saved!.single.feedback, contains('Good'));
  });
}
