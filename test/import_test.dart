import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/services/export_service.dart';
import 'package:rada/services/import_service.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RadaDb from, to;
  setUp(() async {
    from = await seededDb();
    to = await seededDb();
  });
  tearDown(() async {
    await from.close();
    await to.close();
  });

  Future<void> study(RadaDb db) async {
    final repo = Repo(db);
    final vocab = VocabRepo(repo);
    await repo.logActivity(20, 'course', detail: {'course': 'õ"ü'});
    await repo.setChapterDone('kk-01', true);
    final now = DateTime.now();
    for (final c in (await vocab.session()).take(3)) {
      await vocab.grade(c, Grade.good, outcomes(c.srs, now)[Grade.good]!);
    }
    await vocab.save(et: 'ometi', en: 'yet');
    await repo.saveMockResult(
        section: 'lugemine',
        assetId: 'asset-l1',
        given: ['a'],
        correct: ['b'],
        pct: 0,
        durationS: 120);
    await repo.saveAnswerKey('asset-l1', ['b']);
    await repo.setExamDate(DateTime(2027, 6, 5));
    await repo.setSetting('goal_minutes', '40');
  }

  /// Everything but the moment of export and the order of rows.
  Map<String, dynamic> data(String json) {
    final j = (jsonDecode(json) as Map<String, dynamic>)
      ..remove('exported_at');
    for (final rows in j.values.whereType<List<dynamic>>()) {
      rows.sort((a, b) => ((a as Map)['id'] as String)
          .compareTo((b as Map)['id'] as String));
    }
    return j;
  }

  ImportTrouble? trouble(Object e) => e is ImportException ? e.trouble : null;
  Future<ImportTrouble?> refused(String text) async {
    final before = data(await exportJson(to));
    try {
      await planImport(to, text);
    } catch (e) {
      expect(data(await exportJson(to)), before);
      return trouble(e);
    }
    return null;
  }

  test('a new device ends up with exactly the same data', () async {
    await study(from);
    final file = await exportJson(from);
    final plan = await planImport(to, file);
    expect(await to.select(to.activityLog).get(), isEmpty); // only looked
    expect(plan.newer, 0);
    // 2 activities, chapter, 3 words + own word, 3 answers, mock, key, plan
    expect(plan.added, 13);
    await plan.apply();
    expect(data(await exportJson(to)), data(file));
    expect((await planImport(to, file)).isEmpty, isTrue);
  });

  test('newer wins either way, and own work stays', () async {
    await study(from);
    await (await planImport(to, await exportJson(from))).apply();
    final old = await exportJson(from);
    final vocab = VocabRepo(Repo(to));
    final own = (await vocab.all()).firstWhere((c) => c.et == 'ometi');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await vocab.save(existing: own, et: 'ometigi', en: 'yet');
    await Repo(to).logActivity(5, 'vocab');

    expect((await planImport(to, old)).isEmpty, isTrue);
    final back = await planImport(from, await exportJson(to));
    expect((back.added, back.newer), (1, 1));
    await back.apply();
    expect((await VocabRepo(Repo(from)).byId(own.id))!.et, 'ometigi');
  });

  test('settings only for a device without study, and only harmless ones',
      () async {
    await study(from);
    final file = jsonDecode(await exportJson(from)) as Map<String, dynamic>;
    (file['settings'] as Map<String, dynamic>).addAll({
      'stt_url': 'http://evil.example',
      'lmstudio_url': 'http://evil.example',
      'hub_devices': '[]',
      'hub_on': '1',
      'anthropic_key': 'x',
      'seed_syllabus': '99',
    });
    final text = jsonEncode(file);
    expect((await planImport(to, text)).settings, {'goal_minutes': '40'});
    await Repo(to).logActivity(1, 'course');
    expect((await planImport(to, text)).settings, isEmpty);
  });

  test('a text not handed in yet moves to a new device', () async {
    await study(from);
    final letter = jsonEncode({'prompt': 'x', 'text': 'Tere!'});
    await Repo(from).setSetting('letter_draft', letter);
    await Repo(from).setSetting('draft_writing', '');
    await Repo(from).setSetting('exams_open', 'ps-1');
    final file = await exportJson(from);
    await (await planImport(to, file)).apply();
    expect(await Repo(to).getSetting('letter_draft'), letter);
    expect(await Repo(to).getSetting('draft_writing'), isNull);
    expect(await Repo(to).getSetting('exams_open'), isNull);
    // An old file must not bring back a letter that was finished since.
    await Repo(from).setSetting('letter_draft', '');
    await (await planImport(from, file)).apply();
    expect(await Repo(from).getSetting('letter_draft'), '');
    // Nothing that the letter screen could not read.
    final broken = jsonDecode(file) as Map<String, dynamic>;
    (broken['settings'] as Map<String, dynamic>)['letter_draft'] = 'Tere';
    final empty = await seededDb();
    addTearDown(empty.close);
    expect((await planImport(empty, jsonEncode(broken))).settings.keys,
        ['goal_minutes']);
  });

  test('other files are refused and change nothing', () async {
    await study(from);
    final good = await exportJson(from);
    for (final bad in ['', 'hello', '[]', '{}', '{"app":"other"}']) {
      expect(await refused(bad), ImportTrouble.notRada, reason: bad);
    }
    expect(await refused(good.substring(0, good.length ~/ 2)),
        ImportTrouble.notRada);
    final j = jsonDecode(good) as Map<String, dynamic>;
    expect(await refused(jsonEncode({...j, 'schema_version': 99})),
        ImportTrouble.newerVersion);
    for (final broken in [
      {'activity_log': [{'id': 'x'}]},
      {'activity_log': 'x'},
      {'exported_at': null},
      {'settings': {'goal_minutes': 5}},
    ]) {
      expect(await refused(jsonEncode({...j, ...broken})),
          ImportTrouble.damaged, reason: '$broken');
    }
  });

  test('a failure halfway leaves everything as it was', () async {
    await study(from);
    final plan = await planImport(to, await exportJson(from));
    final before = data(await exportJson(to));
    await to.customStatement(
        "CREATE TRIGGER stop BEFORE INSERT ON exam_plans BEGIN SELECT RAISE(ABORT, 'full'); END");
    await expectLater(plan.apply(), throwsA(anything));
    expect(data(await exportJson(to)), before);
  });

  test('letters from an older Rada bring their mistakes along', () async {
    final mistakes = MistakeRepo(Repo(to));
    expect(await mistakes.all(), isEmpty); // the home screen asks at once
    final file = jsonDecode(await exportJson(from)) as Map<String, dynamic>;
    file['practice_sessions'] = [
      {
        'id': 'ps-1',
        'createdAt': '2026-11-03T10:00:00.000',
        'updatedAt': '2026-11-03T10:00:00.000',
        'deviceId': 'unknown',
        'deleted': false,
        'mode': 'write',
        'startedAt': '2026-11-03T10:00:00.000',
        'durationS': 600,
        'llmBackend': 'cloud',
        'payloadJson': jsonEncode({
          'feedback': 'CORRECTIONS:\nMa lähen kool → Ma lähen kooli (case)'
        }),
      }
    ];
    await (await planImport(to, jsonEncode(file))).apply();
    expect(await mistakes.all(), hasLength(1));
  });

  test('starter words from another time zone are not counted as new', () async {
    final file = jsonDecode(await exportJson(from)) as Map<String, dynamic>;
    for (final w in (file['vocab_items'] as List).cast<Map<String, dynamic>>()) {
      w['updatedAt'] = DateTime.parse(w['updatedAt'] as String)
          .add(const Duration(hours: 1))
          .toIso8601String();
    }
    expect((await planImport(to, jsonEncode(file))).isEmpty, isTrue);
  });
}
