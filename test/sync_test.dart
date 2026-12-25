import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/mistake_repo.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/services/sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'support/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RadaDb mac, phone;
  late FakeRemote remote;
  late SyncService syncMac, syncPhone;

  setUp(() async {
    mac = await seededDb();
    phone = await seededDb();
    remote = FakeRemote();
    syncMac = SyncService(remote, mac, deviceId: 'macos');
    syncPhone = SyncService(remote, phone, deviceId: 'android');
  });
  tearDown(() async {
    await mac.close();
    await phone.close();
  });

  test('untouched starter cards are not uploaded', () async {
    final r = await syncMac.syncNow();
    expect((r.pushed, r.pulled, r.failed.length), (0, 0, 0));
  });

  test('tutor correction on the Mac is reviewed on the phone and back',
      () async {
    const c = Correction('Ma lähen kool', 'Ma lähen kooli', 'case');
    await vocabOf(mac).addCorrection(c, verified: true);
    await syncMac.syncNow();
    await syncPhone.syncNow();

    final card = (await vocabOf(phone).session()).first;
    expect(card.prompt, 'Ma lähen kool');
    final at = DateTime.now().add(const Duration(seconds: 2));
    final next = outcomes(card.srs, at)[Grade.easy]!;
    await vocabOf(phone).grade(card, Grade.easy, next);
    await syncPhone.syncNow();
    await syncMac.syncNow();

    final back = (await vocabOf(mac).byId(card.id))!;
    expect(back.fsrsState, 'review');
    expect(back.fsrsStability, closeTo(next.stability, 1e-9));
    expect(back.fsrsLastReview, isNotNull);
    expect((await vocabOf(mac).stats()).reviewedToday, 1);
  });

  test('the later change wins, and a settled pair stays quiet', () async {
    final card = (await vocabOf(mac).session()).first;
    await vocabOf(mac).save(existing: card, et: card.et, en: 'older');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await vocabOf(phone).save(existing: card, et: card.et, en: 'newer');
    await syncPhone.syncNow();
    await syncMac.syncNow();
    expect((await vocabOf(mac).byId(card.id))!.en, 'newer');
    final again = await syncMac.syncNow();
    expect((again.pushed, again.pulled), (0, 0));
  });

  test('chapters, minutes and removals travel too', () async {
    final v = vocabOf(mac);
    await v.repo.setChapterDone('kk-01', true);
    await v.repo.logActivity(20, 'course');
    final card = (await v.session()).first;
    await v.setDeleted(card, true);
    await syncMac.syncNow();
    await syncPhone.syncNow();
    final p = vocabOf(phone);
    expect((await p.repo.loadTrail()).doneChapterIds, {'kk-01'});
    expect((await p.repo.minutesByDay()).values, [20]);
    expect((await p.all()).any((c) => c.id == card.id), isFalse);
  });

  test('an old server schema blocks only the new tables', () async {
    remote.failing['vocab_items'] =
        const PostgrestException(message: 'no such table');
    await vocabOf(mac).repo.setChapterDone('kk-01', true);
    final r = await syncMac.syncNow();
    expect(r.failed.keys, ['vocab_items']);
    expect(r.pushed, 1);
  });

  test('being offline is an error, not a silent success', () async {
    remote.failing['progress_entries'] = Exception('offline');
    expect(syncMac.syncNow(), throwsException);
  });

  test('an answer given while a sync runs is not overwritten', () async {
    final card = (await vocabOf(mac).session()).first;
    await vocabOf(mac).save(existing: card, et: card.et, en: 'from the Mac');
    await syncMac.syncNow();
    // The phone has something to send, and the learner answers meanwhile.
    await vocabOf(phone).save(et: 'ometi', en: 'yet');
    remote.duringUpsert['vocab_items'] = () {
      final at = DateTime.now().add(const Duration(seconds: 5));
      return vocabOf(phone).grade(
          card, Grade.easy, outcomes(card.srs, at)[Grade.easy]!);
    };
    await syncPhone.syncNow();
    expect((await vocabOf(phone).byId(card.id))!.fsrsState, 'review');
  });

  test('a removed mistake stays removed when the other device finds it again',
      () async {
    const c = Correction('Ma lähen kool', 'Ma lähen kooli', 'case');
    final onMac = MistakeRepo(vocabOf(mac).repo);
    final onPhone = MistakeRepo(vocabOf(phone).repo);
    await onMac.collect([c], source: 'talk', verified: true);
    await onMac.setDismissed((await onMac.all()).single, true);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await onPhone.collect([c], source: 'talk', verified: true);
    for (final s in [syncMac, syncPhone, syncMac]) {
      await s.syncNow();
    }
    expect(await onPhone.all(), isEmpty);
    expect(await onMac.all(), isEmpty);
  });

  test('a new mistake reaches the other device, and its answer comes back',
      () async {
    const c = Correction('Ma lähen kool', 'Ma lähen kooli', 'case');
    final onMac = MistakeRepo(vocabOf(mac).repo);
    final onPhone = MistakeRepo(vocabOf(phone).repo);
    await onMac.collect([c], source: 'talk', verified: true);
    await syncMac.syncNow();
    await syncPhone.syncNow();
    final there = (await onPhone.all()).single;
    await onPhone.setDismissed(there, true);
    await syncPhone.syncNow();
    await syncMac.syncNow();
    expect(await onMac.all(), isEmpty);
  });

  test('letters from an older Rada bring their mistakes along', () async {
    final onPhone = MistakeRepo(vocabOf(phone).repo);
    expect(await onPhone.all(), isEmpty); // the home screen asks at once
    await mac.into(mac.practiceSessions).insert(
        PracticeSessionsCompanion.insert(
            id: 'ps-1',
            mode: 'write',
            startedAt: DateTime(2026, 11, 3),
            llmBackend: const Value('cloud'),
            payloadJson: Value(jsonEncode({
              'feedback': 'CORRECTIONS:\nMa lähen kool → Ma lähen kooli (case)'
            }))));
    await syncMac.syncNow();
    await syncPhone.syncNow();
    expect(await onPhone.all(), hasLength(1));
  });
}
