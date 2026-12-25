import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/practice_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/speaking_repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/listening.dart';
import 'package:rada/domain/speaking_drill.dart';

import 'support/helpers.dart';

String missed(String said, String heard) => [
      for (final w in compareSpeech(said, heard))
        if (!w.ok) '${w.word}:${w.heard ?? '-'}'
    ].join(' ');

SpeakAttempt attempt(String et, String heard, DateTime at,
        [SpeakSource source = SpeakSource.basics]) =>
    SpeakAttempt(at, SpeakItem(et, null, source), compareSpeech(et, heard));

void main() {
  group('what was understood', () {
    test('the same words, whatever the punctuation', () {
      expect(missed('Tere! Kas korter on vaba?', 'tere kas korter on vaba'), '');
    });

    test('digits are how the recogniser writes numbers', () {
      expect(missed('Buss number seitse sõidab kesklinna.',
          'Buss number 7 sõidab kesklinna.'), '');
      expect(missed('Nelisada viiskümmend eurot kuus.', '450 eurot kuus.'), '');
      expect(missed('See väljub kell kümme viisteist.',
          'See väljub kell 10.15.'), '');
      expect(missed('kakskümmend viis minutit', '26 minutit'),
          isNot(''));
    });

    test('a compound written apart or together is not a mistake', () {
      expect(missed('Korter on kahetoaline.', 'Korter on kahe toaline.'), '');
      expect(missed('Osta teatri piletid.', 'Osta teatripiletid.'), '');
      expect(missed('Lõuna-Eestis paistab päike.', 'Lõuna Eestis paistab päike'),
          '');
    });

    test('a wrong, a missing and an extra word', () {
      expect(missed('Mul on väike koer.', 'Mul on meike koer'), 'väike:meike');
      expect(missed('Ma ei saa tulla.', 'Ma saa tulla'), 'ei:-');
      expect(missed('Ma tulen homme.', 'Ja ma tulen homme'), '');
      expect(missed('Ma tulen homme.', ''), 'ma:- tulen:- homme:-');
    });

    test('ordinals and endings are written in digits too', () {
      for (final (said, heard) in [
        ('Kursus algab esimesel septembril.', 'Kursus algab 1. septembril.'),
        ('Eksam on kahekümne kolmandal mail.', 'Eksam on 23. mail.'),
        ('Olen seal kaheksast viieni.', 'Olen seal 8-st 5-ni.'),
        ('Olen seal kaheksast viieni.', 'Olen seal 8st 5ni.'),
        ('Tulen kella kümneks.', 'Tulen kella 10ks.'),
        ('Sõidan kahekümnendal.', 'Sõidan 20ndal.'),
        ('Tuhande üheksasaja kaheksateistkümnendal aastal', '1918. aastal'),
        ('Kahe tuhande kahekümne seitsmendal aastal', '2027. aastal'),
        ('Ta elab teisel korrusel.', 'Ta elab 2. korrusel.'),
        ('Kohtume 14. mail.', 'Kohtume neljateistkümnendal mail.'),
        ('Töötan 8-st.', 'Töötan kaheksast.'),
      ]) {
        expect(missed(said, heard), '', reason: heard);
      }
    });

    test('another number or a lost word still counts', () {
      expect(missed('Eksam on kolmandal mail.', 'Eksam on 4. mail.'),
          isNot(''));
      expect(missed('Kell kaheksa ta tuli.', 'Kell 8 tuli.'), 'ta:-');
      expect(missed('Kuu on ilus.', 'See 6 on ilus.'), isNot(''));
    });

    test('numbers with endings', () {
      for (final (word, n) in [
        ('esimene', 1), ('esimest', 1), ('ühel', 1), ('ühte', 1), ('teine', 2),
        ('teiseks', 2), ('kahega', 2), ('kaht', 2), ('kolmas', 3),
        ('kolmandat', 3), ('kolmest', 3), ('neljas', 4), ('viit', 5),
        ('viienda', 5), ('kuues', 6), ('kuut', 6), ('seitsmes', 7),
        ('seitset', 7), ('kaheksas', 8), ('kaheksat', 8), ('üheksandaks', 9),
        ('kümnes', 10), ('kümmet', 10), ('üheteistkümnes', 11),
        ('kaheteistkümneks', 12), ('kolmekümnendal', 30), ('sajas', 100),
        ('kahesaja', 200), ('tuhandes', 1000), //
      ]) {
        expect(numberOf([word]), n, reason: word);
      }
      for (final word in [
        'kuu', 'kuul', 'viin', 'teile', 'ta', 'st', 's', 'maja', 'kolmapäev', //
      ]) {
        expect(numberOf([word]), isNull, reason: word);
      }
    });

    test('numbers in words', () {
      expect(numberOf(['kakskümmend', 'viis']), 25);
      expect(numberOf(['kaks', 'tuhat', 'kakskümmend', 'seitse']), 2027);
      expect(numberOf(['tuhat', 'üheksasada']), 1900);
      expect(numberOf(['sada']), 100);
      expect(numberOf(['kümme', 'viisteist']), isNull);
      expect(numberOf(['viis', 'kuus']), isNull);
      expect(numberOf(['maja']), isNull);
      expect(numberOf([]), isNull);
    });
  });

  group('what comes back', () {
    final d = DateTime(2026, 10, 24, 18); // the clocks change that night
    SpeakAttempt bad(int day) => attempt('Üks kaks', 'Üks', d.add(Duration(days: day)));
    SpeakAttempt good(int day) =>
        attempt('Üks kaks', 'Üks kaks', d.add(Duration(days: day)));

    test('missed today, back tomorrow, then after three days, then done', () {
      expect(speakDue([good(0)]), isNull);
      expect(speakDue([bad(0)]), DateTime(2026, 10, 25));
      expect(speakDue([bad(0), good(0)]), DateTime(2026, 10, 27));
      expect(speakDue([bad(0), good(1)]), DateTime(2026, 10, 28));
      expect(speakDue([bad(0), good(1), good(4)]), isNull);
    });

    test('one that never works comes less and less often', () {
      expect(speakDue([bad(0), bad(1), bad(3)]), DateTime(2026, 10, 31));
      expect(speakDue([for (var i = 0; i < 9; i++) bad(i)]),
          DateTime(2026, 11, 9));
    });

    test('due first, then new ones from each source in turn, then the rest',
        () {
      SpeakItem item(String s, SpeakSource x) => SpeakItem(s, null, x);
      final items = [
        item('viga üks', SpeakSource.mistake),
        item('viga kaks', SpeakSource.mistake),
        item('apteek üks', SpeakSource.mission),
        item('lihtne üks', SpeakSource.basics),
        item('lihtne kaks', SpeakSource.basics),
        item('lihtne kolm', SpeakSource.basics),
      ];
      final q = speakQueue(items, [
        attempt('lihtne üks', 'lihtne üks', d),
        attempt('lihtne kaks', 'lihtne', d),
        attempt('lihtne kolm', 'kolm', d.add(const Duration(days: 1))),
        // A correction that has been removed since.
        attempt('vale lause', 'vale', d, SpeakSource.mistake),
      ], d.add(const Duration(days: 1)));
      expect(q.due, 1);
      expect(q.queue.map((i) => i.et), [
        'lihtne kaks',
        'viga üks', 'apteek üks', 'viga kaks', //
        'lihtne üks', 'lihtne kolm',
      ]);
      expect(speakQueue(items, [], d, focus: 'ee').queue.map((i) => i.et),
          ['apteek üks']);
    });
  });

  test('sounds heard as others, with how often they were right', () {
    final at = DateTime(2026, 12, 1);
    final s = misheardSounds([
      attempt('Ma võtan õuna.', 'Ma votan õuna', at),
      attempt('Kas sõidad?', 'kas soidad', at),
      attempt('Korter on vaba.', 'Koorter on vaba', at),
      // Something quite different says nothing about single sounds.
      attempt('Lähme õue.', 'Lähme bussiga', at),
    ]);
    expect(s, hasLength(1));
    expect((s[0].sound, s[0].heard, s[0].times, s[0].of), ('õ', 'o', 2, 3));
    expect(s[0].words, ['sõidad', 'võtan']);
    expect(soundsOf('saada'), ['s', 'aa', 'd', 'a']);
    expect(
        misheardSounds([
          for (final w in ['linna', 'kanna'])
            attempt(w, w.replaceAll('nn', 'n'), at)
        ]).map((x) => '${x.sound}>${x.heard}'),
        ['nn>n']);
  });

  group('sentences and attempts in the database', () {
    late RadaDb db;
    late Repo repo;
    late SpeakingRepo speaking;
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      db = await seededDb();
      repo = Repo(db);
      speaking = SpeakingRepo(
          repo, PracticeRepo(repo, (a) async => seedFile(a.split('/').last)));
    });
    tearDown(() => db.close());

    test('from mistakes, missions and only the listening already answered',
        () async {
      Future<Set<SpeakSource>> sources() async =>
          {for (final i in await speaking.items()) i.source};
      expect(await sources(), {SpeakSource.mission, SpeakSource.basics});
      final task = (await speaking.practice.exercises(Skill.listening)).first;
      await speaking.practice
          .saveExercise(task, [for (final _ in task.task.questions) 0]);
      await MistakeRepo(repo).collect(const [
        Correction('Mul on kaks koer.', 'Mul on kaks koera.', ''),
      ], source: 'letter', verified: false);
      expect(await sources(), SpeakSource.values.toSet());
      final items = await speaking.items();
      expect(items.first.et, 'Mul on kaks koera.');
      expect(items.first.verified, isFalse);
      expect(items.every((i) => speechTokens(i.et).length <= 14), isTrue);
    });

    test('an attempt survives saving, and counts as speaking', () async {
      final a = attempt('Mul on väike koer.', 'Mul on meike', DateTime.now(),
          SpeakSource.mission);
      await speaking.save(a);
      final back = (await speaking.attempts()).single;
      expect(back.score, 50);
      expect(back.item.source, SpeakSource.mission);
      expect([for (final w in back.words) '${w.word} ${w.ok} ${w.heard}'],
          [for (final w in a.words) '${w.word} ${w.ok} ${w.heard}']);
      final log = await db.select(db.activityLog).get();
      expect(log.single.kind, 'speech');
      expect(log.single.detailJson, contains('"score":50'));
    });
  });
}
