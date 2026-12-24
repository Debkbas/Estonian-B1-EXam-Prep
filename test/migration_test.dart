import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/data/seed_loader.dart';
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
}
