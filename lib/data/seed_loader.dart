import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../domain/official_words.dart';
import 'db.dart';
import 'repo.dart';

/// Official Harno B1 materials — URLs verified July 2026 (spec §7, Appendix A).
/// Downloaded on-device by AssetService; nothing is redistributed.
/// Title convention: "<Group> · <what>" — mock runner pairs a task PDF with
/// its audio by matching the group prefix before '·'.
const _examAssetsSeed = [
  // general
  ('g1', 'pdf', 'general', 'Konsultatsioonivihik · B1 töövihik',
      'https://harno.ee/sites/default/files/documents/2026-01/B1_konsultatsioon_2021.pdf'),
  ('g2', 'pdf', 'general', 'Sooritusnäidis · hinnatud näidis',
      'https://harno.ee/sites/default/files/documents/2021-07/B1-taseme-sooritusnaidis.pdf'),
  ('g3', 'pdf', 'general', 'Käsiraamat · Iseseisev keelekasutaja',
      'https://harno.ee/sites/default/files/documents/2021-06/Iseseisev-keelekasutaja.pdf'),
  // kirjutamine
  ('w1', 'pdf', 'kirjutamine', 'Kirjutamine · isiklik kiri',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Ki2B_isiklik-kiri.pdf'),
  // kuulamine (task PDFs + audio)
  ('k1', 'pdf', 'kuulamine', 'Kuulamine 1 · ülesanne',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Ku1_yl_2020.pdf'),
  ('k1a', 'mp3', 'kuulamine', 'Kuulamine 1 · heli',
      'https://projektid.edu.ee/download/attachments/343705183/B1%20kuulamis%C3%BClesanne%20nr%201.mp3?version=1&modificationDate=1769079737638&api=v2'),
  ('k2', 'pdf', 'kuulamine', 'Kuulamine 2 · ülesanne',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_ku2_yl_2020.pdf'),
  ('k2a', 'mp3', 'kuulamine', 'Kuulamine 2 · heli',
      'https://projektid.edu.ee/download/attachments/343705183/B1%20kuulamis%C3%BClesanne%20nr%202.mp3?version=1&modificationDate=1769079738169&api=v2'),
  ('k3', 'pdf', 'kuulamine', 'Kuulamine 3 · ülesanne',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Ku3_yl_l%C3%BCnk%C3%BClesanne.pdf'),
  ('k3a', 'mp3', 'kuulamine', 'Kuulamine 3 · heli',
      'https://projektid.edu.ee/download/attachments/343705183/B1%20kuulamis%C3%BClesanne%20nr%203.mp3?version=1&modificationDate=1769079738700&api=v2'),
  ('k4', 'pdf', 'kuulamine', 'Kuulamine 4 · ülesanne',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Ku4_yl_2020.pdf'),
  ('k4a', 'mp3', 'kuulamine', 'Kuulamine 4 · heli',
      'https://projektid.edu.ee/download/attachments/343705183/B1%20kuulamis%C3%BClesanne%20nr%204.mp3?version=1&modificationDate=1769079739330&api=v2'),
  ('kt', 'mp3', 'kuulamine', 'Kuulamistest · täispikk heli',
      'https://projektid.edu.ee/download/attachments/343705183/B1%20kuulamistest.mp3?version=1&modificationDate=1769081405331&api=v2'),
  // lugemine
  ('l1', 'pdf', 'lugemine', 'Lugemine 1 · kuulutused',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Lu1_kuulutus.pdf'),
  ('l2', 'pdf', 'lugemine', 'Lugemine 2 · valikvastused',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Lu2Avariant-1_2.pdf'),
  ('l3', 'pdf', 'lugemine', 'Lugemine 3 · lünkülesanne',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Lu3A_variandid.pdf'),
  ('l4', 'pdf', 'lugemine', 'Lugemine 4 · fraasid',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_Lu4_fraasid.pdf'),
  // rääkimine
  ('r1', 'pdf', 'raakimine', 'Rääkimine 1 · küsimused ja kokkulepe',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_R1_kysimused_kokkulepe.pdf'),
  ('r2', 'pdf', 'raakimine', 'Rääkimine 2 · infovahetus',
      'https://harno.ee/sites/default/files/documents/2021-06/B1_R2_infovahetus.pdf'),
];

Future<void> seedExamAssetsIfEmpty(RadaDb db) async {
  final existing = await db.select(db.examAssets).get();
  if (existing.isNotEmpty) return;
  await db.batch((b) {
    for (final (id, kind, section, title, url) in _examAssetsSeed) {
      b.insert(
        db.examAssets,
        ExamAssetsCompanion.insert(
          id: 'asset-$id',
          kind: kind,
          section: section,
          title: title,
          remoteUrl: url,
        ),
      );
    }
  });
}

/// Seeds courses + chapters from assets/seed/syllabus.json, and re-applies
/// them whenever the file's `version` goes up (B12) so corrected titles and
/// links reach existing installs. Ids never change, so progress is untouched.
Future<void> seedSyllabus(RadaDb db) async {
  final raw = await rootBundle.loadString('assets/seed/syllabus.json');
  final json = jsonDecode(raw) as Map<String, dynamic>;
  final version = '${json['version']}';
  final repo = Repo(db);
  if (await repo.getSetting('seed_syllabus') == version) return;

  await db.batch((b) {
    for (final c in (json['courses'] as List).cast<Map<String, dynamic>>()) {
      b.insert(
        db.courses,
        CoursesCompanion.insert(
          id: c['id'] as String,
          slug: c['slug'] as String,
          title: c['title'] as String,
          levelRange: c['level_range'] as String,
          chaptersTotal: c['chapters_total'] as int,
          baseUrl: c['base_url'] as String,
        ),
        mode: InsertMode.insertOrReplace,
      );
      for (final ch in (c['chapters'] as List).cast<Map<String, dynamic>>()) {
        b.insert(
          db.chapters,
          ChaptersCompanion.insert(
            id: ch['id'] as String,
            courseId: c['id'] as String,
            index: ch['index'] as int,
            titleEt: ch['title_et'] as String,
            titleEn: Value(ch['title_en'] as String?),
            urlFragment: Value(ch['url_fragment'] as String?),
            estMinutes: Value(ch['est_minutes'] as int? ?? 180),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    }
  });
  await repo.setSetting('seed_syllabus', version);
}

/// Starter-deck rows carry this timestamp so that any card the learner has
/// touched — on either device — is always newer than a freshly seeded one.
final seedTimestamp = DateTime.fromMillisecondsSinceEpoch(0);

/// Common words up to level A2, then up to B1, which belong to no chapter of
/// the course. Sorts after the chapters (kk, kt), and A2 before B1.
const commonWords = {'yl-a2', 'yl-b1'};

/// Adds starter-deck cards that are not there yet. Existing cards are never
/// overwritten: they hold the learner's schedule, edits and deletions.
Future<void> seedVocab(RadaDb db) async {
  final raw = await rootBundle.loadString('assets/seed/vocab.tsv');
  final cards = [
    ...parseVocabSeed(raw),
    ...parseVocabSeed(await rootBundle.loadString('assets/seed/common.tsv')),
  ];
  OfficialWords.list = OfficialWords.parse(
      await rootBundle.loadString('assets/seed/levels.txt'));
  // Only what is missing: with thousands of words, trying them all again would
  // slow every start.
  final id = db.vocabItems.id;
  final there = {
    for (final r in await (db.selectOnly(db.vocabItems)..addColumns([id])).get())
      r.read(id)
  };
  final missing = [
    for (final c in cards)
      if (!there.contains(c.id)) c
  ];
  if (missing.isEmpty) return;
  await db.batch((b) {
    b.insertAll(
      db.vocabItems,
      [
        for (final c in missing)
          VocabItemsCompanion.insert(
            id: c.id,
            et: c.et,
            en: c.en,
            exampleEt: Value(c.exampleEt),
            exampleEn: Value(c.exampleEn),
            source: const Value('starter'),
            chapterId: Value(c.chapterId),
            createdAt: Value(seedTimestamp),
            updatedAt: Value(seedTimestamp),
          ),
      ],
      mode: InsertMode.insertOrIgnore,
    );
  });
}

typedef VocabSeed = ({
  String id,
  String chapterId,
  String et,
  String en,
  String exampleEt,
  String exampleEn,
});

/// Tab-separated: chapter, Estonian, English, example (et), example (en).
List<VocabSeed> parseVocabSeed(String raw) => [
      for (final line in const LineSplitter().convert(raw))
        if (line.trim().isNotEmpty && !line.startsWith('#'))
          _parseVocabLine(line),
    ];

VocabSeed _parseVocabLine(String line) {
  final f = line.split('\t');
  if (f.length != 5) throw FormatException('vocab.tsv: bad line', line);
  return (
    id: 'v-${f[0]}-${f[1].replaceAll(' ', '_')}',
    chapterId: f[0],
    et: f[1],
    en: f[2],
    exampleEt: f[3],
    exampleEn: f[4],
  );
}
