import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/seed_loader.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/services/sync_service.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('0.1 install upgrades: progress kept, links fixed, deck added',
      () async {
    final dir = Directory.systemTemp.createTempSync('rada_migration');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/rada.sqlite');

    // Rebuild what version 0.1 left behind: schema 3, placeholder syllabus.
    final fresh = RadaDb(NativeDatabase(file));
    await seedSyllabus(fresh);
    await Repo(fresh).setChapterDone('kk-01', true);
    await Repo(fresh).logActivity(30, 'course');
    await fresh.close();
    sqlite3.open(file.path)
      ..execute('ALTER TABLE vocab_items DROP COLUMN fsrs_step')
      ..execute('ALTER TABLE vocab_items DROP COLUMN fsrs_last_review')
      ..execute('ALTER TABLE vocab_items DROP COLUMN chapter_id')
      ..execute('ALTER TABLE vocab_items DROP COLUMN prompt')
      ..execute('ALTER TABLE vocab_items DROP COLUMN edited_at')
      ..execute('ALTER TABLE vocab_items DROP COLUMN fsrs_updated_at')
      ..execute("DELETE FROM settings_kv WHERE key = 'seed_syllabus'")
      ..execute("UPDATE courses SET base_url = 'https://www.keeletee.edu.ee' "
          "WHERE slug = 'keeletee'")
      ..execute("UPDATE chapters SET title_en = NULL, url_fragment = NULL, "
          "title_et = 'Peatükk ' || \"index\"")
      ..execute('PRAGMA user_version = 3')
      ..dispose();

    final db = RadaDb(NativeDatabase(file));
    addTearDown(db.close);
    await seedSyllabus(db);
    await seedVocab(db);

    final trail = await Repo(db).loadTrail();
    expect(trail.doneChapterIds, {'kk-01'});
    expect(trail.currentChapter!.titleEn, "Let's get acquainted!");
    expect(trail.courses.last.baseUrl,
        'https://www.keeleklikk.ee/en/B1/coursemap');
    expect((await Repo(db).minutesByDay()).values, [30]);
    expect((await vocabOf(db).stats()).fresh, 10);
  });

  test('0.10.1 install upgrades: every word kept, both parts dated', () async {
    final dir = Directory.systemTemp.createTempSync('rada_migration');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/rada.sqlite');
    DateTime at(int minute) => DateTime(2026, 12, 20, 9, minute);

    final before = RadaDb(NativeDatabase(file));
    await seedSyllabus(before);
    await seedVocab(before);
    final v = vocabOf(before);
    final [reviewed, edited, removed, untouched, ...] = await v.session();
    Future<void> review(VocabItem c, int minute) => v.grade(
        c, Grade.good, outcomes(c.srs, at(minute))[Grade.good]!);
    await v.save(existing: reviewed, et: 'tere!', en: 'hi', now: at(1));
    await review(reviewed, 2);
    await review(edited, 3);
    await v.save(existing: edited, et: edited.et, en: 'mine', now: at(4));
    await v.setDeleted(removed, true, now: at(5));
    await v.save(et: 'ometi', en: 'yet', now: at(6));
    await v.addCorrection(
        const Correction('Ma lähen kool', 'Ma lähen kooli', 'case'),
        verified: true);
    // Read as the old version left it: without the two dates.
    Future<List<VocabItem>> rows(RadaDb db) async => [
          for (final r in await db.select(db.vocabItems).get())
            r.copyWith(
                editedAt: const Value(null), fsrsUpdatedAt: const Value(null))
        ];
    final old = await rows(before);
    await before.close();
    sqlite3.open(file.path)
      ..execute('ALTER TABLE vocab_items DROP COLUMN edited_at')
      ..execute('ALTER TABLE vocab_items DROP COLUMN fsrs_updated_at')
      ..execute('PRAGMA user_version = 4')
      ..dispose();

    final db = RadaDb(NativeDatabase(file));
    addTearDown(db.close);
    await seedVocab(db);
    expect(await rows(db), old);
    expect(await db.select(db.reviewLog).get(), hasLength(2));
    Future<(DateTime?, DateTime?)> dates(VocabItem c) async {
      final now = (await vocabOf(db).byId(c.id))!;
      return (now.editedAt, now.fsrsUpdatedAt);
    }

    // The row's date for both: its edit at minute 1 has left no trace.
    expect(await dates(reviewed), (at(2), at(2)));
    expect(await dates(edited), (at(4), at(4)));
    expect(await dates(removed), (at(5), at(5)));
    expect(await dates(untouched), (null, null));

    final sync = SyncService(FakeRemote(), db, deviceId: 'macos');
    expect((await sync.syncNow()).pushed, 7); // 5 words, 2 answers
    final again = await sync.syncNow();
    expect((again.pushed, again.pulled), (0, 0));
  });
}
