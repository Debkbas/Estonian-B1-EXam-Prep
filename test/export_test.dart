import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rada/services/export_service.dart';

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('exports the learner\'s data and never the keys', () async {
    final db = await seededDb();
    addTearDown(db.close);
    final repo = vocabOf(db).repo;
    await repo.logActivity(20, 'course');
    await repo.setSetting('goal_minutes', '30');
    for (final k in [
      'anthropic_key',
      'supabase_key',
      'supabase_url',
      'hub_link',
      'hub_devices',
    ]) {
      await repo.setSetting(k, 'hidden-value');
    }
    final json = await exportJson(db);
    expect(json, isNot(contains('hidden-value')));
    final data = jsonDecode(json) as Map<String, dynamic>;
    expect(data['settings']['goal_minutes'], '30');
    expect(data['activity_log'], hasLength(1));
    expect(data['vocab_items'], hasLength(greaterThan(300)));
    expect(DateTime.tryParse(data['activity_log'][0]['date'] as String),
        isNotNull);
  });
}
