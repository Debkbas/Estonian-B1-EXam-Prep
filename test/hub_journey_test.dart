import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/hub.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/features/speech/exam_report_screen.dart';
import 'package:rada/features/speech/hub_panel.dart';
import 'package:rada/features/speech/hub_server.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/theme/themes.dart';

import 'support/fake_brain.dart';
import 'support/fake_exam_host.dart';
import 'support/fonts.dart';
import 'support/helpers.dart';

final _shots = Platform.environment['RADA_SHOTS'];

void main() {
  setUpAll(loadFonts);

  Future<void> show(WidgetTester tester, Widget child,
      {bool screen = false}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: const Key('shot'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: vaikus.toThemeData(),
        home: screen
            ? child
            : Scaffold(
                body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16), child: child)),
      ),
    ));
    await settle(tester);
  }

  /// Real network calls take as long as they take, up to three seconds.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 25 && finder.evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(finder, findsOneWidget);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    if (_shots == null) return;
    final box = tester
        .renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await tester.runAsync(() async {
      final image = await box.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  for (final mode in ['en', 'both']) {
    testWidgets('pair a phone, see it work, unpair ("$mode")', (tester) async {
      HttpOverrides.global = null; // real calls, to this machine only
      final l = L10n(mode);
      final brain = FakeBrain()..llm = false;
      late RadaDb macDb, phoneDb;
      late HubServer mac;
      await tester.runAsync(() async {
        macDb = await seededDb();
        phoneDb = await seededDb();
        mac = HubServer(Repo(macDb), () async => brain,
            port: 0, bind: InternetAddress.loopbackIPv4);
      });
      addTearDown(() => tester.runAsync(() async {
            await mac.stop();
            await macDb.close();
            await phoneDb.close();
          }));

      await show(tester, HubServerPanel(hub: mac, tokens: vaikus, l: l));
      expect(find.byType(SelectableText), findsNothing);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      mac.addresses = ['192.168.1.20:8787'];
      mac.newCode();
      await settle(tester);
      final code = mac.code!;
      expect(find.text('${code.substring(0, 3)} ${code.substring(3)}'),
          findsOneWidget);
      await shot(tester, 'hub-$mode-1-mac');

      final phone = Repo(phoneDb);
      final config = (await tester.runAsync(() => SpeechConfig.load(phone)))!;
      var visible = false;
      await show(
          tester,
          HubClientPanel(
            repo: phone,
            config: config,
            tokens: vaikus,
            l: l,
            discover: () async => [
              if (visible)
                FoundHub('any', 'Kodu-Mac', '127.0.0.1', mac.port),
            ],
          ));
      await tester.tap(find.text(l.short('Pair with a Mac', 'Seo Maciga')));
      await settle(tester);
      expect(find.textContaining('No Mac found'), findsOneWidget);
      await shot(tester, 'hub-$mode-2-notfound');
      visible = true;
      await tester.tap(find.text(l.short('Search again', 'Otsi uuesti')));
      await settle(tester);
      expect(find.text('Kodu-Mac'), findsOneWidget);
      await tester.enterText(
          find.byType(TextField), code == '111111' ? '222222' : '111111');
      await settle(tester);
      await tester.tap(find.text(l.short('Pair', 'Seo')));
      await settle(tester);
      await waitFor(tester, find.text('That code is not right.'));
      await shot(tester, 'hub-$mode-3-wrong');
      await tester.enterText(find.byType(TextField),
          '${code.substring(0, 3)} ${code.substring(3)}');
      await settle(tester);
      await tester.tap(find.text(l.short('Pair', 'Seo')));
      await settle(tester);
      await waitFor(tester, find.textContaining('Whisper is ready'));
      expect(find.text(HubServer.name), findsOneWidget);
      expect(find.textContaining('LM Studio'), findsNothing);
      await shot(tester, 'hub-$mode-4-paired');
      expect(await tester.runAsync(() => phone.getSetting('hub_link')),
          isNotEmpty);

      brain.stt = false;
      await tester.tap(find.byIcon(Icons.refresh));
      await settle(tester);
      await waitFor(tester, find.textContaining('Whisper is not running'));

      await tester.tap(find.text(l.short('Unpair', 'Eemalda')));
      await settle(tester);
      expect(
          find.text(l.short('Pair with a Mac', 'Seo Maciga')), findsOneWidget);
      for (var i = 0; i < 25 && mac.devices.isNotEmpty; i++) {
        await settle(tester);
      }
      expect(mac.devices, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an exam recorded away from home becomes text later',
      (tester) async {
    final db = (await tester.runAsync(seededDb))!;
    addTearDown(() => tester.runAsync(db.close));
    final host = FakeExamHost()..transcribeFails = true;
    final record = ExamRecord(
      id: 'ps-1',
      startedAt: DateTime(2026, 12, 24),
      taskIds: ['kodu', 'ujula', 'hotell'],
      title: 'Kodu ja elukoht',
      typed: false,
      dialogue: false,
      task1Seconds: 300,
      task2Seconds: 200,
      turns: [
        for (var i = 1; i <= 3; i++) ...[
          ExamTurn(ExamPart.questions, ExamVoice.examiner, text: 'Kus?'),
          ExamTurn(ExamPart.questions, ExamVoice.you,
              audio: '0$i.wav', seconds: 7),
        ]
      ],
    );
    await show(
        tester,
        ExamReportScreen(
            repo: Repo(db),
            tokens: vaikus,
            l: const L10n('en'),
            host: host,
            record: record),
        screen: true);
    await shot(tester, 'later-1');
    await tester.tap(find.text('Turn into text'));
    await settle(tester);
    expect(find.textContaining('whisper down'), findsOneWidget);
    expect(find.text('Turn into text'), findsOneWidget); // try again
    host.transcribeFails = false;
    await tester.tap(find.text('Turn into text'));
    await settle(tester);
    expect(find.text('vastus 03.wav'), findsOneWidget);
    await tester.tap(find.text('Get feedback'));
    await settle(tester);
    expect(find.textContaining('TASK 1: Good.'), findsOneWidget);
    await shot(tester, 'later-2');
    final saved = (await tester.runAsync(Repo(db).speakingExams))!.single;
    expect(saved.mine.map((t) => t.text),
        ['vastus 01.wav', 'vastus 02.wav', 'vastus 03.wav']);
  });
}
