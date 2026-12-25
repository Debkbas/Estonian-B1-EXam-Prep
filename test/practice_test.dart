import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/dates.dart';
import 'package:rada/domain/final_stretch.dart';
import 'package:rada/domain/listening.dart';
import 'package:rada/domain/reading.dart';
import 'package:rada/domain/milestones.dart';
import 'package:rada/domain/missions.dart';
import 'package:rada/domain/mistakes.dart';
import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/services/llm_service.dart';

import 'support/helpers.dart';

/// Answers one after the other; an Exception is thrown.
class Script implements LlmService {
  final List<Object> replies;
  final List<String> asked = [];
  Script(this.replies);
  @override
  String get backendLabel => 'cloud';
  @override
  Future<String> chat(
      {required String system, required List<ChatMsg> messages}) async {
    asked.add('$system\n${messages.last.content}');
    final r = replies.removeAt(0);
    return r is String ? r : throw r;
  }
}

String exercise({int questions = 5, Object? answer = 0, String voice = 'f'}) =>
    jsonEncode({
      'title': 'Uus töö',
      'lines': [
        for (var i = 0; i < 8; i++)
          {
            'voice': i.isEven ? voice : 'm',
            'text': 'See on lause number $i, mida mari ja jaan räägivad.'
          }
      ],
      'questions': [
        for (var i = 0; i < questions; i++)
          {
            'q': 'Küsimus $i?',
            'options': ['õige$i', 'vale$i', 'viga$i'],
            'answer': answer
          }
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('kinds of mistakes', () {
    const cases = <(String, String, MistakeKind?)>[
      ('Mul on kaks raamatud.', 'Mul on kaks raamatut.', MistakeKind.number),
      ('Ostsin viis suur õun.', 'Ostsin viis suurt õuna.', MistakeKind.number),
      ('Ma olen 25 aasta vana.', 'Ma olen 25 aastat vana.', MistakeKind.number),
      ('Ma lähen kool.', 'Ma lähen kooli.', MistakeKind.ending),
      ('Ma elan Tallinn.', 'Ma elan Tallinnas.', MistakeKind.ending),
      ('Ma nägin sina.', 'Ma nägin sind.', MistakeKind.ending),
      ('Ma läheb koju.', 'Ma lähen koju.', MistakeKind.verb),
      ('Nad elab siin.', 'Nad elavad siin.', MistakeKind.verb),
      ('Ma pean minna koju.', 'Ma pean minema koju.', MistakeKind.infinitive),
      ('Ma tahan magama.', 'Ma tahan magada.', MistakeKind.infinitive),
      ('Ma ei lähen tööle.', 'Ma ei lähe tööle.', MistakeKind.negation),
      ('Homme ma lähen tööle.', 'Homme lähen ma tööle.', MistakeKind.order),
      ('Ma arvan see on hea.', 'Ma arvan, et see on hea.', MistakeKind.missing),
      ('Ma võtan bussi koju.', 'Ma sõidan bussi koju.', MistakeKind.word),
      ('Ma lähen tööle ja siis koju', 'Ma lähen tööle, ja siis koju.', null),
      ('ma elan siin', 'Ma elan siin.', null),
      ('Kohtume kell kuus õhtu.', 'Kohtume kell kuus õhtul.', MistakeKind.ending),
    ];
    for (final (wrong, right, kind) in cases) {
      test('$wrong → $right', () {
        expect(sort(Correction(wrong, right, ''))?.kind, kind);
      });
    }

    test('the reason decides where the words cannot', () {
      expect(sort(const Correction('a tere', 'a teret', 'partitive'))!.kind,
          MistakeKind.ending);
      expect(
          sort(const Correction('Ma soin suppi.', 'Ma sõin suppi.', 'spelling'))!
              .kind,
          MistakeKind.spelling);
    });
  });

  group('drills', () {
    Mistake mistake(String a, String b, [String reason = '']) => Mistake.decode('m', DateTime(2026),
        Mistake.encode(Correction(a, b, reason), source: 'letter', verified: true))!;

    test('a gap keeps the punctuation around it', () {
      final d = mistake('Ma lähen kool, sest on aeg.',
          'Ma lähen kooli, sest on aeg.').drill(Random(1)) as GapDrill;
      expect((d.before, d.missing, d.after, d.wrong),
          ('Ma lähen ', 'kooli', ', sest on aeg.', 'kool'));
    });
    test('a gap at the start and at the end', () {
      final first = mistake('Mina meeldib see.', 'Mulle meeldib see.')
          .drill(Random(1)) as GapDrill;
      expect((first.before, first.missing), ('', 'Mulle'));
      final last = mistake('Ma elan siin Tallinn.', 'Ma elan siin Tallinnas.')
          .drill(Random(1)) as GapDrill;
      expect((last.missing, last.after), ('Tallinnas', '.'));
    });
    test('an extra word means writing the sentence again', () {
      expect(mistake('See on on hea.', 'See on hea.').drill(Random(1)),
          isA<RewriteDrill>());
    });
    test('words to order never start in the right order', () {
      for (var i = 0; i < 50; i++) {
        final d = mistake('Homme ma lähen.', 'Homme lähen ma.')
            .drill(Random(i)) as OrderDrill;
        expect(sameAnswer(d.words.join(' '), d.answer), isFalse);
        expect(d.words, unorderedEquals(['Homme', 'lähen', 'ma']));
      }
    });
    test('one word cannot be put in order', () {
      final m = mistake('koolimaja', 'majakool', 'word order');
      expect(m.kind, MistakeKind.order);
      expect(m.drill(Random(1)), isA<RewriteDrill>());
    });

    test('capitals and commas do not count', () {
      expect(sameAnswer(' homme  lähen ma', 'Homme lähen ma.'), isTrue);
      expect(sameAnswer('homme lahen ma', 'Homme lähen ma.'), isFalse);
    });
    test('right answers come back later each time, a wrong one tomorrow', () {
      var m = mistake('Ma lähen kool.', 'Ma lähen kooli.');
      var now = DateTime(2026, 3, 27, 22); // the clocks change on the 29th
      final gaps = <int>[];
      while (!m.learned) {
        m = Mistake.decode('m', now, m.answered(true, now))!;
        if (m.learned) break;
        gaps.add(daysBetween(now, m.due));
        now = m.due;
      }
      expect(gaps, [1, 3, 7, 16]);
      expect(m.isDue(DateTime(2030)), isFalse);
      final again = mistake('Ma lähen kool.', 'Ma lähen kooli.');
      final wrong = Mistake.decode('m', now, again.answered(false, now))!;
      expect((wrong.step, daysBetween(now, wrong.due)), (0, 1));
    });
  });

  group('collecting mistakes', () {
    late RadaDb db;
    late MistakeRepo repo;
    setUp(() async {
      db = await seededDb();
      repo = MistakeRepo(Repo(db));
    });
    tearDown(() => db.close());
    const c = Correction('Ma lähen kool.', 'Ma lähen kooli.', 'case');

    test('once, however often it is found, and never after it was removed',
        () async {
      await repo.collect([c, c], source: 'letter', verified: false);
      await repo.collect([c], source: 'talk', verified: true);
      final all = await repo.all();
      expect(all.single.source, 'letter');
      await repo.setDismissed(all.single, true);
      await repo.collect([c], source: 'exam', verified: true);
      expect(await repo.all(), isEmpty);
      await repo.setDismissed(all.single, false);
      expect(await repo.all(), hasLength(1));
    });

    test('an answer keeps the kind and moves the date', () async {
      await repo.collect([c], source: 'letter', verified: true);
      final now = DateTime.now();
      final m = (await repo.all()).single;
      expect(todaysDrills([m], now.add(const Duration(seconds: 2))), [m]);
      await repo.answer(m, true);
      final after = (await repo.all()).single;
      expect((after.step, after.kind, after.verified),
          (1, MistakeKind.ending, true));
      expect(todaysDrills([after], now), isEmpty);
    });

    test('a card in the deck is not drilled twice', () async {
      await repo.collect([c], source: 'letter', verified: true);
      await vocabOf(db).addCorrection(c, verified: true);
      final m = (await repo.all()).single;
      expect(m.inDeck, isTrue);
      expect(todaysDrills([m], DateTime.now()), isEmpty);
    });

    test('letters, exams and cards from before are taken over once', () async {
      final then = DateTime(2026, 5, 4);
      Future<void> letter(String id, String backend, String feedback) =>
          db.into(db.practiceSessions).insert(PracticeSessionsCompanion.insert(
              id: id,
              mode: 'write',
              startedAt: then,
              llmBackend: Value(backend),
              payloadJson: Value(jsonEncode({'feedback': feedback}))));
      await letter('a', 'cloud',
          'SCORE: 20/25\nCORRECTIONS:\nMa elan Tallinn → Ma elan Tallinnas (case)\nIMPROVED VERSION:\nTere → Tervist');
      await letter('b', 'tartu',
          'Mul on kaks koer. → Mul on kaks koera. (koer → koera)');
      await repo.repo.saveSpeakingExam(ExamRecord(
          id: 'e', startedAt: then, title: 'x', taskIds: const [], typed: true, dialogue: true, task1Seconds: 1, task2Seconds: 1, turns: [], feedback: 'CORRECTIONS:\nNad elab siin → Nad elavad siin (verb form)', backend: 'local'));
      await vocabOf(db).addCorrection(c, verified: true);
      final all = await repo.all();
      expect({for (final m in all) m.correction.corrected: m.kind}, {
        'Ma elan Tallinnas': MistakeKind.ending,
        'Mul on kaks koera.': MistakeKind.number,
        'Nad elavad siin': MistakeKind.verb,
        'Ma lähen kooli.': MistakeKind.ending,
      });
      expect(all.where((m) => m.correction.corrected.contains('Tallinnas'))
          .single.madeAt, then);
    });
  });

  group('listening', () {
    test('built-in exercises are complete', () {
      final all = parseListening(seedFile('listening.json'));
      expect(all, hasLength(12));
      for (final t in all) {
        expect(t.questions.length, greaterThanOrEqualTo(4), reason: t.id);
        for (final q in t.questions) {
          expect(q.options.toSet(), hasLength(3));
          expect(q.answer, inInclusiveRange(0, 2));
        }
        final voices = {for (final l in t.lines) l.voice};
        expect({for (final l in t.lines) t.speaker(l)}, hasLength(voices.length));
      }
    });

    test('built-in reading exercises are complete, answers not in one place', () {
      final all = parseListening(seedFile('reading.json'));
      expect(all, hasLength(12));
      expect({for (final t in all) t.kind}, readingKinds.toSet());
      final places = <int>{};
      for (final t in all) {
        expect(t.questions, hasLength(5), reason: t.id);
        for (final q in t.questions) {
          expect(q.options.toSet(), hasLength(3), reason: q.q);
          places.add(q.answer);
        }
      }
      expect(places, {0, 1, 2});
    });

    test('a written reading text: paragraphs, checks, wrong shapes', () {
      Map<String, Object?> reply(Object? paragraphs) => {
            'title': 'Uudis',
            'paragraphs': paragraphs,
            'questions': [
              for (var i = 0; i < 5; i++)
                {
                  'q': 'Küsimus $i?',
                  'options': ['õige$i', 'vale$i', 'muu$i'],
                  'answer': 0
                }
            ],
          };
      final p = List.filled(40, 'sõna').join(' ');
      final t = parseWrittenReading(
          jsonEncode(reply([p, ' ', p])), 'x', 'article', Random(2));
      expect(t.lines, hasLength(2));
      expect(t.questions.first.options[t.questions.first.answer], 'õige0');
      for (final wrong in [null, 'x', <String>[], [1, 2], [p], ['a', 'b']]) {
        expect(
            () => parseWrittenReading(
                jsonEncode(reply(wrong)), 'x', 'article', Random(2)),
            throwsFormatException,
            reason: '$wrong');
      }
    });

    test('a written exercise is read, mixed and kept whole', () {
      final t = parseWritten('Here:\n```json\n${exercise()}\n```', 'x',
          'dialogue', Random(3));
      expect(t.questions, hasLength(5));
      for (final (i, q) in t.questions.indexed) {
        expect(q.options[q.answer], 'õige$i');
      }
      expect({for (final q in t.questions) q.answer}.length, greaterThan(1));
      final again = ListenTask.fromJson(
          jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>);
      expect(again.toJson(), t.toJson());
    });

    test('unusable replies are refused', () {
      for (final reply in [
        'Sorry, I cannot do that.',
        '{"title": 3',
        '{}',
        '[]',
        exercise(questions: 2),
        exercise(answer: 3),
        exercise(answer: 'a'),
        exercise(voice: 'x'),
      ]) {
        expect(() => parseWritten(reply, 'x', 'dialogue', Random(1)),
            throwsFormatException,
            reason: reply);
      }
    });

    test('questions the model answers differently itself are dropped', () {
      final t = parseWritten(exercise(), 'x', 'dialogue', Random(1));
      final key = [for (final q in t.questions) q.answer];
      String reply(List<int> a) => jsonEncode({'answers': a});
      expect(keepAgreed(t, reply(key)).questions, hasLength(5));
      expect(keepAgreed(t, reply([-1, ...key.skip(1)])).questions,
          hasLength(4));
      expect(() => keepAgreed(t, reply([-1, -1, -1, ...key.skip(3)])),
          throwsFormatException);
      expect(() => keepAgreed(t, 'yes'), throwsFormatException);
      // The key must not be in what the model gets to see.
      expect(listenCheckRequest(t), isNot(contains('answer')));
    });

    test('a second try after a bad reply, none after a dead connection',
        () async {
      final db = await seededDb();
      addTearDown(db.close);
      final repo = PracticeRepo(Repo(db), (a) async => seedFile(a.split('/').last));
      final r = Random(4);
      String keyOf(String asked) => jsonEncode({
            'answers': [
              for (final m in RegExp(r'\((\d)\) õige').allMatches(asked))
                int.parse(m.group(1)!)
            ]
          });
      final llm = _Smart(['nonsense', exercise()], keyOf);
      final e = await repo.write(llm, Skill.listening, 'home', random: r);
      expect(e.task.questions, hasLength(5));
      expect((await repo.exercises(Skill.listening)).first.task.title, 'Uus töö');
      expect((await repo.exercises(Skill.listening)), hasLength(13));

      await expectLater(repo.write(Script(['x', 'y']), Skill.listening, 'home'),
          throwsFormatException);
      final dead = Script([Exception('offline'), exercise()]);
      await expectLater(repo.write(dead, Skill.listening, 'home'), throwsException);
      expect(dead.asked, hasLength(1));
    });

    test('answers count for the week, an unopened exercise does not', () async {
      final db = await seededDb();
      addTearDown(db.close);
      final base = Repo(db);
      final repo = PracticeRepo(base, (a) async => seedFile(a.split('/').last));
      final from = DateTime.now().subtract(const Duration(hours: 1));
      final own = ListenEntry(
          parseWritten(exercise(), 'own-1', 'interview', Random(1)),
          backend: 'local');
      await repo.saveExercise(own, null);
      expect((await base.practiceSince(from))[PlanTask.listening], 0);
      final first = (await repo.exercises(Skill.listening))
          .firstWhere((e) => e.backend == null);
      await repo.saveExercise(
          first, [for (final q in first.task.questions) q.answer],
          seconds: 200);
      await repo.saveExercise(own, [null, 1, 2, 0, 0]);
      expect((await base.practiceSince(from))[PlanTask.listening], 2);
      final all = await repo.exercises(Skill.listening);
      expect(all, hasLength(13));
      expect(all.where((e) => e.task.id == first.task.id).single.right,
          first.task.questions.length);
      await repo.deleteExercise(own);
      expect(await repo.exercises(Skill.listening), hasLength(12));
    });
  });

  test('missions: rehearsed, done, own, and the milestone', () async {
    final db = await seededDb();
    addTearDown(db.close);
    final base = Repo(db);
    final repo = PracticeRepo(base, (a) async => seedFile(a.split('/').last));
    var all = await repo.missions();
    expect(all, hasLength(10));
    for (final m in all) {
      expect(m.mission.phrases, hasLength(5));
      expect(m.mission.system, contains(m.mission.goals.first.en));
    }
    expect(nextMission(all)!.mission.id, 'kohvik');

    await repo.setRehearsed(all[3].mission);
    all = await repo.missions();
    expect(nextMission(all)!.mission.id, all[3].mission.id);
    expect((await base.milestones(25)).keys, isEmpty);

    await repo.report(all[3].mission, Outcome.managed, ' Sain aja. ');
    all = await repo.missions();
    expect(all[3].reports.single.note, 'Sain aja.');
    expect(all[3].reports.single.outcome, Outcome.managed);
    expect((await base.milestones(25)).keys, [Milestone.realLife]);

    final own = await repo.addOwnMission('Lastevanemate koosolek');
    await repo.setRehearsed(own);
    all = await repo.missions();
    expect((all.first.mission.title, all.first.rehearsed),
        ('Lastevanemate koosolek', true));
    expect(own.system, contains('Lastevanemate koosolek'));
    await repo.deleteOwnMission(own);
    expect(await repo.missions(), hasLength(10));
    expect((await base.milestones(25)).keys, [Milestone.realLife]);
  });
}

/// Writes from a script, and answers its own questions rightly.
class _Smart extends Script {
  final String Function(String asked) key;
  _Smart(super.replies, this.key);
  @override
  Future<String> chat(
          {required String system, required List<ChatMsg> messages}) async =>
      system == listenCheckSystem
          ? key(messages.last.content)
          : super.chat(system: system, messages: messages);
}
