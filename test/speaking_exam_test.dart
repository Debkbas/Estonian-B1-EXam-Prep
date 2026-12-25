import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/features/speech/exam_controller.dart';

import 'support/fake_exam_host.dart';
import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bank = SpeakingBank.parse(seedFile('speaking.json'));

  group('task bank', () {
    test('is complete', () {
      expect(bank.topics, hasLength(16));
      expect(bank.cards, hasLength(16));
      final ids = [
        ...bank.topics.map((t) => t.id),
        ...bank.cards.map((c) => c.id)
      ];
      expect(ids.toSet(), hasLength(32));
      for (final t in bank.topics) {
        expect(t.questions.length, greaterThanOrEqualTo(questionsPerRound));
        expect(t.questions.every((q) => q.endsWith('?')), isTrue);
        expect(t.situation, startsWith('Kujutage ette, et '));
        expect(t.situation, contains('Arutage omavahel'));
        expect(t.ideas, hasLength(6));
      }
      for (final c in bank.cards) {
        expect(c.items, hasLength(questionsPerRound), reason: c.id);
        for (final i in c.items) {
          expect(i.cue.endsWith('?') && i.question.endsWith('?'), isTrue);
          expect(i.answer, endsWith('.'));
        }
      }
    });

    test('draws two different cards and nothing from last time', () {
      for (var seed = 0; seed < 200; seed++) {
        final p = ExamPaper.draw(bank, Random(seed),
            avoid: {'kodu', 'ujula', 'teater'});
        expect(p.askCard.id, isNot(p.answerCard.id));
        expect({p.topic.id, p.askCard.id, p.answerCard.id},
            isNot(anyElement(anyOf('kodu', 'ujula', 'teater'))));
        expect(p.questions.toSet(), hasLength(questionsPerRound));
      }
    });
  });

  group('exam', () {
    late FakeExamHost host;
    late DateTime now;
    late ExamController exam;
    late Future<ExamRecord?> result;
    void pass(int seconds) => now = now.add(Duration(seconds: seconds));
    Future<void> breathe() => pumpEventQueue();

    Future<void> begin({bool typed = false}) async {
      now = DateTime(2026, 12, 24, 10);
      exam = ExamController(
        paper: ExamPaper.draw(bank, Random(1)),
        io: host,
        typed: typed,
        canTranscribe: host.stt,
        canChat: host.llm,
        now: () => now,
      );
      addTearDown(exam.dispose);
      result = exam.run();
      await breathe();
    }

    /// Answers after [seconds]; checks it really is the learner's turn.
    Future<void> answer(int seconds,
        {String text = 'Jah, ma arvan küll', bool last = false}) async {
      expect(exam.stage, ExamStage.yourTurn);
      pass(seconds);
      exam.finishAnswer(text, lastWord: last);
      await breathe();
    }

    Future<void> answerUntil(ExamPart part, int seconds) async {
      for (var i = 0; exam.part != part; i++) {
        expect(i, lessThan(30));
        await answer(seconds);
      }
    }

    setUp(() => host = FakeExamHost());

    test('runs both tasks in order and keeps every answer', () async {
      await begin();
      expect(exam.limit, isNull); // the warm-up is not timed
      await answer(20);
      expect(exam.part, ExamPart.questions);
      expect(exam.limit, task1Limit);
      for (var i = 0; i < 5; i++) {
        await answer(20);
      }
      expect(exam.part, ExamPart.discussion);
      await answer(20);
      expect(exam.promptBy, ExamVoice.partner);
      await answer(20, last: true);
      expect(exam.part, ExamPart.ask);
      expect(exam.limit, task2Limit);
      for (var i = 0; i < 5; i++) {
        await answer(10);
      }
      expect(exam.part, ExamPart.answer);
      for (var i = 0; i < 5; i++) {
        await answer(10);
      }
      final r = (await result)!;
      expect(r.task1Seconds, 140);
      expect(r.task2Seconds, 100);
      expect(r.mine, hasLength(18));
      expect(r.mine.every((t) => t.text!.startsWith('vastus ')), isTrue);
      expect(r.dialogue, isTrue);
      expect(host.played.last, startsWith('Eksam on lõppenud'));
      expect(host.recording, isFalse);
    });

    test('slow answers cannot eat the discussion or the second card',
        () async {
      await begin();
      await answer(5);
      await answerUntil(ExamPart.discussion, 71);
      expect(exam.elapsed.inSeconds, 213); // three questions, then on
      await answerUntil(ExamPart.ask, 80);
      await answerUntil(ExamPart.answer, 60);
      expect(exam.elapsed.inSeconds, 180);
    });

    test('at zero you may finish your sentence, then it moves on', () async {
      await begin();
      await answer(5);
      await answerUntil(ExamPart.discussion, 71);
      pass(210);
      exam.tick();
      await breathe();
      expect(exam.timeUp, isTrue);
      expect(exam.stage, ExamStage.yourTurn);
      expect(exam.part, ExamPart.discussion);
      pass(8);
      exam.tick();
      await breathe();
      expect(exam.part, ExamPart.ask);
      expect(host.chats, isEmpty); // no partner reply after time is up
    });

    test('typed text counts when time runs out', () async {
      await begin(typed: true);
      await answer(5);
      await answerUntil(ExamPart.discussion, 71);
      exam.draft('Lähme laup');
      pass(300);
      exam.tick();
      await breathe();
      expect(exam.part, ExamPart.ask);
      expect(exam.turns.lastWhere((t) => t.who == ExamVoice.you).text,
          'Lähme laup');
      expect(host.recorded, isEmpty);
    });

    test('speech costs time, waiting for the model does not', () async {
      await begin();
      await answer(5);
      await answerUntil(ExamPart.discussion, 10);
      final before = exam.elapsed;
      host
        ..onChat = (() => pass(30))
        ..onPlay = ((_) => pass(4));
      await answer(10);
      expect((exam.elapsed - before).inSeconds, 14);
    });

    test('the clock stands still while the app is in the background',
        () async {
      await begin();
      await answer(5);
      final before = exam.elapsed;
      exam.setAsleep(true);
      pass(600);
      exam.tick();
      await breathe();
      expect(exam.elapsed, before);
      expect(exam.stage, ExamStage.yourTurn);
      exam.setAsleep(false);
      pass(3);
      expect((exam.elapsed - before).inSeconds, 3);
    });

    test('repeat plays the question again and restarts the recording',
        () async {
      await begin();
      final question = exam.prompt.join(' ');
      pass(40);
      await exam.replay();
      expect(host.played.last, question);
      expect(host.recorded, hasLength(2));
      await answer(5);
      final said = exam.turns.singleWhere((t) => t.who == ExamVoice.you);
      expect(said.audio, '02.wav');
      expect(said.seconds, 5); // not the 40 s before the repeat
    });

    test('without Whisper: recordings only, scripted partner', () async {
      host.stt = false;
      await begin();
      await answer(5);
      await answerUntil(ExamPart.ask, 10);
      expect(exam.activeItem, 0); // told what to ask, as nobody can hear
      final greeting = exam.paper.askCard.greeting;
      expect(exam.prompt, [greeting]);
      await answer(5);
      expect(host.played.last, exam.paper.askCard.items[0].answer);
      while (exam.stage != ExamStage.finished) {
        await answer(5);
      }
      final r = (await result)!;
      expect(host.chats, isEmpty);
      expect(r.dialogue, isFalse);
      expect(r.hasText, isFalse);
      expect(r.mine.every((t) => t.text == null && t.audio != null), isTrue);
    });

    test('a failing partner, transcript or microphone never stops the exam',
        () async {
      host.chatFails = true;
      await begin();
      await answer(5);
      await answerUntil(ExamPart.ask, 10);
      expect(exam.partnerFailed, isTrue);
      expect(host.chats, hasLength(1)); // not asked again and again
      host.transcribeFails = true;
      await answer(5);
      host.recordFails = true;
      await answer(5);
      expect(exam.micFailed, isTrue);
      expect(exam.typed, isTrue);
      while (exam.stage != ExamStage.finished) {
        await answer(5, text: 'kell viis');
      }
      expect(exam.transcriptFailed, isTrue);
      expect((await result)!.mine.last.text, 'kell viis');
    });

    test('no sound: the text is shown and the exam goes on', () async {
      host.sound = false;
      await begin();
      expect(exam.soundFailed, isTrue);
      expect(exam.stage, ExamStage.yourTurn);
      expect(exam.prompt.single, contains('rääkige natuke endast'));
    });

    test('ending early keeps the answers so far', () async {
      await begin();
      await answer(5);
      await answer(30);
      pass(12);
      exam.end();
      final r = (await result)!;
      expect(r.mine, hasLength(3)); // the unfinished one was being said
      expect(r.task1Seconds, 42);
      expect(r.task2Seconds, 0);
      expect(host.recording, isFalse);
    });

    test('leaving at any moment switches the microphone off', () async {
      for (var steps = 0; steps < 40; steps++) {
        host = FakeExamHost();
        now = DateTime(2026, 12, 24, 10);
        final e = ExamController(
            paper: ExamPaper.draw(bank, Random(1)),
            io: host,
            typed: false,
            canTranscribe: true,
            canChat: true,
            now: () => now);
        final r = e.run();
        for (var i = 0; i < steps; i++) {
          await Future<void>.microtask(() {});
        }
        e.end(discard: true);
        expect(await r, isNull);
        expect(host.recording, isFalse, reason: 'after $steps steps');
        e.dispose();
      }
    });

    test('ending before any answer leaves nothing to report', () async {
      await begin(typed: true);
      exam.end();
      expect(await result, isNull);
    });

    test('the partner hears the talk so far, starting with the learner',
        () async {
      await begin(typed: true);
      await answer(5);
      await answerUntil(ExamPart.discussion, 5);
      await answer(5, text: 'Lähme laupäeval');
      await answer(5, text: '');
      final (system, messages) = host.chats.last;
      expect(system, contains(exam.paper.topic.situation));
      expect(messages.map((m) => '${m.role}: ${m.content}'), [
        'user: Lähme laupäeval',
        'assistant: Hea mõte!',
        'user: (vaikus)',
      ]);
    });
  });

  group('report', () {
    ExamRecord record() => ExamRecord(
          id: 'ps-1',
          startedAt: DateTime(2026, 12, 24),
          taskIds: ['kodu', 'ujula', 'hotell'],
          title: 'Kodu',
          typed: false,
          dialogue: true,
          task1Seconds: 300,
          task2Seconds: 200,
          turns: [
            ExamTurn(ExamPart.questions, ExamVoice.examiner, text: 'Kus?'),
            ExamTurn(ExamPart.questions, ExamVoice.you,
                text: 'Tartus', audio: '02.wav', seconds: 7),
            ExamTurn(ExamPart.ask, ExamVoice.you, text: ''),
            ExamTurn(ExamPart.ask, ExamVoice.you, audio: '03.wav', seconds: 4),
          ],
        );

    test('is stored, found again, and updated in place', () async {
      final db = await seededDb();
      addTearDown(db.close);
      final repo = Repo(db);
      final r = record();
      await repo.saveSpeakingExam(r);
      r.feedback = 'TASK 1: fine';
      r.backend = 'cloud';
      await repo.saveSpeakingExam(r);
      final back = (await repo.speakingExams()).single;
      expect(back.toPayload(), r.toPayload());
      expect(back.backend, 'cloud');
      expect(back.turns.last.text, isNull);
    });

    test('the model is told what it cannot know', () {
      final text = transcriptForFeedback(record());
      expect(text, contains('stopped early'));
      expect(text, contains('YOU (7 s): Tartus'));
      expect(text, contains('YOU: (no answer)'));
      expect(text, contains('YOU: (not transcribed)'));
      expect(feedbackSystem, contains('Do NOT give a score'));
    });

    test('a score is removed even if the model adds one', () {
      final clean = withoutScore('SCORE: 18/25\nTASK 1: 4 of 5 answered\n'
          '**Total points: 20**\nGRAMMAR: ok\nCORRECTIONS:\na → b (x)');
      expect(clean, isNot(contains('18/25')));
      expect(clean, isNot(contains('Total points')));
      expect(clean, contains('4 of 5 answered'));
      expect(parseCorrections(correctionsSection(clean)),
          [const Correction('a', 'b', 'x')]);
    });
  });
}
