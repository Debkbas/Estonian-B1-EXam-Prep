import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/grammar.dart';
import 'package:rada/domain/hub.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/domain/speaking_drill.dart';
import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/features/speech/converse_tab.dart';
import 'package:rada/features/speech/correction_list.dart';
import 'package:rada/features/speech/exam_controller.dart';
import 'package:rada/features/speech/exam_report_screen.dart';
import 'package:rada/features/speech/exam_tab.dart';
import 'package:rada/features/speech/hub_server.dart';
import 'package:rada/features/speech/pronounce_tab.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/features/speech/write_tab.dart';
import 'package:rada/services/llm_service.dart';
import 'package:rada/services/piper_voice.dart';
import 'package:rada/services/stt_service.dart';
import 'package:rada/services/tartu_nlp.dart';
import 'package:rada/services/tts_service.dart';
import 'package:rada/theme/themes.dart';
import 'package:record/record.dart';

import 'support/fake_brain.dart';
import 'support/fake_exam_host.dart';
import 'support/fonts.dart';
import 'support/helpers.dart';

/// Answers when the test says so.
class _Llm implements LlmService {
  _Llm(this.backendLabel);
  @override
  final String backendLabel;
  final answers = <Completer<String>>[];
  @override
  Future<String> chat(
      {required String system, required List<ChatMsg> messages}) {
    answers.add(Completer());
    return answers.last.future;
  }
}

class _Stt implements SttService {
  @override
  Future<String> transcribe(String audioFilePath) async => 'tere';
}

class _Config extends SpeechConfig {
  @override
  LlmService llm;
  _Config(this.llm)
      : super(
            sttUrl: '',
            llmMode: 'cloud',
            lmstudioUrl: '',
            lmstudioModel: '',
            anthropicKey: '',
            anthropicModel: '',
            ttsVoice: 'mari');
  @override
  SttService get stt => _Stt();
}

class _SlowTts implements TtsService {
  final ready = Completer<String>();
  @override
  Future<String> synthesize(String text,
          {String voice = 'mari', double speed = 1}) =>
      ready.future;
}

class _Speaker extends Speaker {
  _Speaker(super.tts);
  final played = <String>[];
  int stops = 0;
  @override
  Future<void> playFile(String path) async => played.add(path);
  @override
  Future<void> stop() {
    stops++;
    return super.stop();
  }
}

class _Mic implements DrillRecorder {
  final log = <String>[];
  @override
  Future<bool> allowed() async => true;
  @override
  Future<void> start() async => log.add('start');
  @override
  Future<String?> stop() async => '/drill.wav';
  @override
  Future<void> pause() async => log.add('pause');
  @override
  Future<void> resume() async => log.add('resume');
  @override
  void dispose() {}
}

final _letterA = List.filled(5, 'Tere Mari, ma tulen homme.').join(' ');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  final bank = SpeakingBank.parse(seedFile('speaking.json'));

  group('exam', () {
    late FakeExamHost host;
    late DateTime now;
    late ExamController exam;
    late Future<ExamRecord?> result;

    Future<void> begin() async {
      now = DateTime(2026, 12, 24, 10);
      exam = ExamController(
          paper: ExamPaper.draw(bank, Random(1)),
          io: host,
          typed: false,
          canTranscribe: true,
          canChat: true,
          now: () => now);
      addTearDown(exam.dispose);
      result = exam.run();
      await pumpEventQueue();
    }

    void pass(int seconds) => now = now.add(Duration(seconds: seconds));

    Future<void> answer() async {
      expect(exam.stage, ExamStage.yourTurn);
      pass(5);
      exam.finishAnswer('');
      await pumpEventQueue();
    }

    setUp(() => host = FakeExamHost());

    test('a hidden app does not listen, and that time is not speaking time',
        () async {
      await begin();
      pass(4);
      exam.setAsleep(true);
      expect(host.paused, isTrue);
      pass(3600);
      exam.setAsleep(false);
      expect(host.paused, isFalse);
      pass(2);
      exam.finishAnswer('');
      await pumpEventQueue();
      expect(exam.turns.singleWhere((t) => t.who == ExamVoice.you).seconds, 6);
    });

    test('a question that ends while hidden does not open the microphone',
        () async {
      await begin();
      host.onPlay = (_) => exam.setAsleep(true);
      await answer();
      expect(exam.stage, ExamStage.yourTurn);
      expect(host.paused, isTrue);
    });

    test('discard works while Whisper hangs', () async {
      host.whisper = Completer();
      await begin();
      for (var i = 0; exam.part != ExamPart.discussion; i++) {
        expect(i, lessThan(9));
        await answer();
      }
      await answer(); // the partner needs the text of this one
      expect(exam.stage, ExamStage.thinking);
      exam.end(discard: true);
      expect(await result.timeout(const Duration(seconds: 2)), isNull);
    });

    test('a hanging Whisper cannot hold back a finished exam', () async {
      host.whisper = Completer();
      await begin();
      await answer();
      await answer();
      exam.end(); // stops the exam, then waits for the transcripts
      await pumpEventQueue();
      expect(exam.stage, ExamStage.thinking);
      exam.end();
      final r = await result.timeout(const Duration(seconds: 2));
      expect(r!.mine.where((t) => t.audio != null), hasLength(2));
      expect(exam.transcriptFailed, isTrue);
    });
  });

  testWidgets('minutes away from the exam are not study time', (tester) async {
    var now = DateTime(2026, 12, 24, 10);
    final exam = ExamController(
        paper: ExamPaper.draw(bank, Random(1)),
        io: FakeExamHost(),
        typed: true,
        canTranscribe: true,
        canChat: true,
        now: () => now);
    now = now.add(const Duration(minutes: 5));
    exam.setAsleep(true);
    now = now.add(const Duration(hours: 2));
    expect(exam.spent.inMinutes, 5);
    exam.setAsleep(false);
    now = now.add(const Duration(minutes: 1));
    expect(exam.spent.inMinutes, 6);
    exam.dispose();
  });

  group('on screen', () {
    late RadaDb db;
    late Repo repo;

    Future<void> start(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      db = (await tester.runAsync(seededDb))!;
      repo = Repo(db);
      addTearDown(() => tester.runAsync(db.close));
    }

    Future<void> show(WidgetTester tester, Widget body) async {
      await tester.pumpWidget(MaterialApp(
          theme: vaikus.toThemeData(), home: Scaffold(body: body)));
      await settle(tester);
    }

    void visible(bool on) {
      final b = TestWidgetsFlutterBinding.instance;
      for (final s in on
          ? [AppLifecycleState.inactive, AppLifecycleState.resumed]
          : [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
        b.handleAppLifecycleStateChanged(s);
      }
    }

    Future<void> typedAnswer(WidgetTester tester) async {
      await tester.enterText(find.byType(TextField), 'Tere');
      await tester.tap(find.text('Done'));
      await settle(tester);
    }

    testWidgets('an exam in progress survives the app being closed',
        (tester) async {
      await start(tester);
      final host = FakeExamHost();
      await show(
          tester,
          ExamTab(
              repo: repo, tokens: vaikus, l: const L10n('en'), host: host));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Type'));
      await settle(tester);
      await tester.tap(find.text('Start exam'));
      await settle(tester);
      await typedAnswer(tester);
      await typedAnswer(tester);
      await tester.pumpWidget(const SizedBox()); // gone without a goodbye
      await settle(tester);
      final kept = (await tester.runAsync(repo.speakingExams))!;
      expect(kept.single.mine, hasLength(2));
      expect(host.deleted, isEmpty);
    });

    testWidgets('answers Whisper missed can still become text after feedback',
        (tester) async {
      await start(tester);
      final record = ExamRecord(
          id: 'ps-1',
          startedAt: DateTime(2026, 12, 24),
          taskIds: ['kodu', 'ujula', 'hotell'],
          title: 'Kodu',
          typed: false,
          dialogue: true,
          task1Seconds: 300,
          task2Seconds: 200,
          turns: [
            ExamTurn(ExamPart.questions, ExamVoice.you,
                text: 'Tartus', audio: '01.wav', seconds: 7),
            ExamTurn(ExamPart.ask, ExamVoice.you, audio: '02.wav', seconds: 4),
          ]);
      await show(
          tester,
          ExamReportScreen(
              repo: repo,
              tokens: vaikus,
              l: const L10n('en'),
              host: FakeExamHost()
                ..feedbackReply = 'TASK 1: a few corrections below.\n'
                    'GRAMMAR: good word order.\n'
                    'CORRECTIONS:\nMa lähen kool → Ma lähen kooli (case)',
              record: record,
              askFeedback: true));
      // A mention of corrections is not the heading.
      expect(find.textContaining('good word order'), findsOneWidget);
      await tester.tap(find.text('Turn into text'));
      await settle(tester);
      expect(find.text('vastus 02.wav'), findsOneWidget);
      expect(find.textContaining('good word order'), findsOneWidget);
      expect((await tester.runAsync(repo.speakingExams))!.single.mine.last.text,
          'vastus 02.wav');
    });

    Widget writeTab(LlmService llm, [Key? key]) => WriteTab(
        key: key,
        repo: repo,
        tokens: vaikus,
        l: const L10n('en'),
        config: _Config(llm),
        nlp: const TartuNlp());

    Future<List<Map<String, dynamic>>> letters(WidgetTester tester) async {
      final rows =
          (await tester.runAsync(() => db.select(db.practiceSessions).get()))!;
      return [
        for (final r in rows)
          if (r.mode == 'write')
            jsonDecode(r.payloadJson!) as Map<String, dynamic>
      ];
    }

    testWidgets('a letter under way is there after leaving the screen',
        (tester) async {
      await start(tester);
      await show(tester, writeTab(_Llm('cloud')));
      await tester.enterText(find.byType(TextField), _letterA);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      await show(tester, writeTab(_Llm('cloud')));
      expect(find.text(_letterA), findsOneWidget);
    });

    testWidgets('a checked letter is not brought back as a draft',
        (tester) async {
      await start(tester);
      final llm = _Llm('cloud');
      await show(tester, writeTab(llm));
      await tester.enterText(find.byType(TextField), _letterA);
      await tester.pump();
      await tester.tap(find.text('Get feedback'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox()); // left before the answer
      await settle(tester);
      llm.answers.single.complete('SCORE: 18/25');
      await settle(tester);
      expect((await letters(tester)).single['feedback'], 'SCORE: 18/25');
      await show(tester, writeTab(llm));
      expect(find.text(_letterA), findsNothing);
    });

    testWidgets('feedback is filed under the letter and task it is about',
        (tester) async {
      await start(tester);
      final llm = _Llm('cloud');
      await show(tester, writeTab(llm));
      await tester.enterText(find.byType(TextField), _letterA);
      await tester.pump();
      final task = tester.widget<ListTile>(find.byType(ListTile).first).title;
      await tester.tap(find.text('Get feedback'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.refresh)); // another task
      await tester.pump();
      final letterB = _letterA.replaceAll('homme', 'täna');
      await tester.enterText(find.byType(TextField), letterB);
      await tester.pump();
      llm.answers.first.complete('SCORE: 10/25');
      await settle(tester);
      await tester.tap(find.text('Get feedback'));
      await tester.pump();
      llm.answers.last.complete('SCORE: 20/25');
      await settle(tester);
      final saved = await letters(tester);
      expect(saved, hasLength(2));
      final a = saved.singleWhere((l) => l['feedback'] == 'SCORE: 10/25');
      expect(a['text'], _letterA);
      expect((task as dynamic).text, a['prompt']);
      expect(saved.singleWhere((l) => l != a)['text'], letterB);
    });

    testWidgets('a local correction stays unverified after a change of model',
        (tester) async {
      await start(tester);
      final llm = _Llm('local');
      final config = _Config(llm);
      Widget tab() => WriteTab(
          repo: repo, tokens: vaikus, l: const L10n('en'), config: config);
      await show(tester, tab());
      await tester.enterText(find.byType(TextField), _letterA);
      await tester.pump();
      await tester.tap(find.text('Get feedback'));
      await tester.pump();
      llm.answers.single
          .complete('CORRECTIONS:\nMa lähen kool → Ma lähen kooli (case)');
      await settle(tester);
      config.llm = _Llm('cloud');
      await show(tester, tab());
      expect(tester.widget<CorrectionList>(find.byType(CorrectionList)).verified,
          isFalse);
    });

    testWidgets('read aloud: hidden stops listening, the sentence cannot change',
        (tester) async {
      await start(tester);
      final mic = _Mic();
      // Two words misheard the same way make a sound to practise.
      await tester.runAsync(() async {
        for (final s in ['Kus on pood?', 'Kas pood on lahti?']) {
          await db.into(db.practiceSessions).insert(
              PracticeSessionsCompanion.insert(
                  id: 's$s',
                  mode: 'pronounce',
                  startedAt: DateTime.now(),
                  payloadJson: Value(SpeakAttempt(
                          DateTime.now(),
                          SpeakItem(s, null, SpeakSource.basics),
                          compareSpeech(s, s.replaceAll('pood', 'pod')))
                      .encode())));
        }
      });
      await show(
          tester,
          PronounceTab(
              repo: repo,
              tokens: vaikus,
              l: const L10n('en'),
              config: _Config(_Llm('cloud')),
              speaker: _Speaker(_SlowTts()),
              recorder: mic));
      await tester.tap(find.text('Practise'));
      await settle(tester);
      await tester.tap(find.text('Speak'));
      await settle(tester);
      expect(tester.widget<InputChip>(find.byType(InputChip)).onDeleted, isNull);
      visible(false);
      visible(true);
      expect(mic.log, ['start', 'pause', 'resume']);
      await tester.tap(find.text('Stop'));
      await settle(tester);
      expect(tester.widget<InputChip>(find.byType(InputChip)).onDeleted,
          isNotNull);
    });

    testWidgets('conversation: the tutor falls silent when you speak',
        (tester) async {
      await start(tester);
      final calls = <String>[];
      var broken = false;
      final messenger = tester.binding.defaultBinaryMessenger;
      const mic = MethodChannel('com.llfbandit.record/messages');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(mic, (c) async {
        calls.add(c.method);
        if (c.method == 'create') {
          final id = (c.arguments as Map)['recorderId'];
          messenger.setMockMethodCallHandler(
              MethodChannel('com.llfbandit.record/events/$id'),
              (_) async => null);
        }
        if (c.method == 'start' && broken) {
          throw PlatformException(code: 'record', message: 'mic in use');
        }
        return c.method == 'hasPermission' ? true : null;
      });
      messenger.setMockMethodCallHandler(paths, (_) async => '/tmp');
      addTearDown(() {
        messenger.setMockMethodCallHandler(mic, null);
        messenger.setMockMethodCallHandler(paths, null);
      });
      final tts = _SlowTts();
      final speaker = _Speaker(tts);
      await show(
          tester,
          ConverseTab(
              repo: repo,
              tokens: vaikus,
              l: const L10n('en'),
              config: _Config(_Llm('cloud')),
              speaker: speaker,
              opening: 'Tere! Kuidas läheb?'));
      broken = true;
      await tester.tap(find.byIcon(Icons.mic));
      await settle(tester);
      expect(find.textContaining('mic in use'), findsOneWidget);
      broken = false;
      await tester.tap(find.byIcon(Icons.mic));
      await settle(tester);
      expect(find.byIcon(Icons.stop), findsOneWidget);
      expect(speaker.stops, greaterThan(0));
      tts.ready.complete('late.wav'); // the voice arrives now
      await settle(tester);
      expect(speaker.played, isEmpty);
      visible(false);
      await settle(tester);
      expect(calls, contains('pause'));
      visible(true);
      await settle(tester);
      expect(calls.last, 'resume');
    });
  });

  test('a voice that arrives after leaving is not played', () async {
    final tts = _SlowTts();
    final speaker = _Speaker(tts);
    final speaking = speaker.speak('Tere');
    speaker.dispose();
    tts.ready.complete('late.wav');
    await speaking;
    expect(speaker.played, isEmpty);
  });

  test('a notification sound does not end a recording for good', () {
    expect(
        speechRecording.audioInterruption, AudioInterruptionMode.pauseResume);
  });

  testWidgets('the Mac stops showing a code when it expires', (tester) async {
    final db = RadaDb(NativeDatabase.memory());
    var now = DateTime(2026, 12, 24, 12);
    final mac = HubServer(Repo(db), () async => FakeBrain(), now: () => now);
    mac.newCode();
    var told = 0;
    mac.addListener(() => told++);
    now = now.add(codeLifetime);
    await tester.pump(codeLifetime);
    expect(told, 1);
    expect(mac.code, isNull);
    await tester.runAsync(db.close);
  });

  testWidgets('the Mac shows its new address after a network change',
      (tester) async {
    late RadaDb db;
    late HubServer mac;
    var mine = ['192.168.1.20'];
    await tester.runAsync(() async {
      db = RadaDb(NativeDatabase.memory());
      mac = HubServer(Repo(db), () async => FakeBrain(),
          port: 0,
          bind: InternetAddress.loopbackIPv4,
          myAddresses: () async => mine);
      await mac.setOn(true);
      await mac.stop();
      mine = ['10.0.0.7'];
      await mac.setOn(true);
    });
    expect(mac.addresses, ['10.0.0.7:${mac.port}']);
    mac.newCode(); // its timers now follow the test's clock
    mine = ['172.16.0.9'];
    await tester.pump(const Duration(seconds: 6));
    expect(mac.addresses, ['172.16.0.9:${mac.port}']);
    final last = mac.addresses;
    mine = [];
    await tester.runAsync(mac.stop);
    await tester.pump(const Duration(seconds: 6));
    expect(mac.addresses, last);
    await tester.runAsync(db.close);
  });

  test('something to add at the end or the start does not hang', () {
    Map<String, dynamic> fix(int from, int to, String value) => {
          'span': {'start': from, 'end': to},
          'replacements': [
            {'value': value}
          ]
        };
    const text = 'Ma tulen homme';
    expect(correctionsFrom(text, parseFixes(text, [fix(14, 14, '.')])),
        const [Correction(text, 'Ma tulen homme.', ' → .')]);
    expect(
        correctionsFrom(text, parseFixes(text, [fix(0, 0, 'Jah, ')]))
            .single
            .corrected,
        'Jah, Ma tulen homme');
    expect(
        correctionsFrom(text,
                parseFixes(text, [fix(3, 8, 'tuleme'), fix(14, 14, '.')]))
            .single
            .corrected,
        'Ma tuleme homme.');
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('a number in digits, heard in words, was said right', () {
    bool clean(String et, String heard) =>
        compareSpeech(et, heard).every((w) => w.ok);
    expect(clean('Tulen kell 7.', 'Tulen kell seitse.'), isTrue);
    expect(clean('See maksab 450 eurot.',
        'See maksab nelisada viiskümmend eurot.'), isTrue);
    expect(clean('Tulen kell 7.', 'Tulen kell kuus.'), isFalse);
  });

  test('asking for the voice twice downloads it once', () async {
    final dir = await Directory.systemTemp.createTemp('piper');
    addTearDown(() => dir.delete(recursive: true));
    var requests = 0;
    final voice = PiperVoice(
        () async => dir,
        () => MockClient((_) async {
              requests++;
              await Future<void>.delayed(const Duration(milliseconds: 50));
              return http.Response('not a voice', 200);
            }));
    final parts = <double>[];
    final both = [
      voice.install(),
      voice.install(onProgress: parts.add),
    ];
    for (final f in both) {
      await expectLater(f, throwsA(isA<TtsException>()));
    }
    expect(requests, 1);
    expect(parts, isNotEmpty);
    await expectLater(voice.install(), throwsA(isA<TtsException>()));
    expect(requests, 2); // a later try is a new one
  });
}
