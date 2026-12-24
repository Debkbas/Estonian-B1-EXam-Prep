import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/seed_loader.dart';

import 'support/helpers.dart';

void main() {
  final syllabus = jsonDecode(seedFile('syllabus.json')) as Map<String, dynamic>;
  final chapters = [
    for (final c in syllabus['courses'] as List) ...c['chapters'] as List
  ];

  test('every chapter has a title, a link and starter words', () {
    final deck = parseVocabSeed(seedFile('vocab.tsv'));
    expect(chapters, hasLength(29));
    for (final ch in chapters) {
      expect(ch['title_en'], isNotEmpty);
      expect(ch['url_fragment'], '/list/${ch['index']}');
      expect(deck.where((c) => c.chapterId == ch['id']).length,
          greaterThanOrEqualTo(10),
          reason: '${ch['id']}');
    }
    expect({for (final c in deck) c.id}, hasLength(deck.length));
    expect({for (final c in deck) c.chapterId}.difference(
        {for (final ch in chapters) ch['id']}), isEmpty);
  });
}
