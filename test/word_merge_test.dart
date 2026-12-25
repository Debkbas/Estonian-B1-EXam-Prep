import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/vocab_repo.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/srs.dart';
import 'package:rada/services/export_service.dart';
import 'package:rada/services/import_service.dart';
import 'package:rada/services/sync_service.dart';

import 'support/helpers.dart';

/// A word's text and its review state are merged separately.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RadaDb mac, phone;
  late FakeRemote remote;
  late SyncService syncMac, syncPhone, syncOldPhone;
  late VocabItem word; // an untouched starter word, on both devices

  setUp(() async {
    mac = await seededDb();
    phone = await seededDb();
    remote = FakeRemote();
    syncMac = SyncService(remote, mac, deviceId: 'macos');
    syncPhone = SyncService(remote, phone, deviceId: 'android');
    syncOldPhone = SyncService(OldRada(remote), phone, deviceId: 'android');
    word = (await vocabOf(mac).session()).first;
  });
  tearDown(() async {
    await mac.close();
    await phone.close();
  });

  DateTime at(int minute) => DateTime(2026, 12, 20, 9, minute);
  Future<VocabItem> on(RadaDb db, [String? id]) async =>
      (await vocabOf(db).byId(id ?? word.id))!;
  Future<GradedCard> review(RadaDb db, int minute, [String? id]) async {
    final card = await on(db, id);
    return vocabOf(db)
        .grade(card, Grade.easy, outcomes(card.srs, at(minute))[Grade.easy]!);
  }

  Future<void> edit(RadaDb db, String en, int minute, [String? id]) async {
    final card = await on(db, id);
    await vocabOf(db)
        .save(existing: card, et: card.et, en: en, now: at(minute));
  }

  Future<void> remove(RadaDb db, int minute) async =>
      vocabOf(db).setDeleted(await on(db), true, now: at(minute));

  /// Every column that means something; the device name does not.
  Future<List<Object?>> words(RadaDb db) async => [
        for (final v in await (db.select(db.vocabItems)
              ..orderBy([(v) => OrderingTerm.asc(v.id)]))
            .get())
          v.copyWith(deviceId: '')
      ];

  /// Both devices and the server agree, and there is nothing left to send.
  Future<void> settled() async {
    for (final s in [syncMac, syncPhone]) {
      final r = await s.syncNow();
      expect((r.pushed, r.pulled, r.failed.length), (0, 0, 0));
    }
    expect(await words(phone), await words(mac));
  }

  for (final macFirst in [true, false]) {
    final order = macFirst ? 'Mac first' : 'phone first';
    Future<void> sync() async {
      for (final s in macFirst
          ? [syncMac, syncPhone, syncMac]
          : [syncPhone, syncMac, syncPhone]) {
        await s.syncNow();
      }
      await settled();
    }

    test('an edit survives a later review elsewhere ($order)', () async {
      await edit(mac, 'my meaning', 1);
      await review(phone, 2);
      await sync();
      expect((await on(mac)).en, 'my meaning');
      expect((await on(mac)).fsrsLastReview, at(2));
    });

    test('a removed word stays removed after a later review ($order)',
        () async {
      await remove(mac, 1);
      await review(phone, 2);
      await sync();
      expect((await on(phone)).deleted, isTrue);
      expect((await on(phone)).fsrsLastReview, at(2));
    });

    test('a review survives a later edit elsewhere ($order)', () async {
      await review(phone, 1);
      await edit(mac, 'my meaning', 2);
      await sync();
      expect((await on(phone)).en, 'my meaning');
      expect((await on(mac)).fsrsState, 'review');
    });

    test('of two edits and two reviews the later ones win ($order)', () async {
      await review(mac, 1);
      await edit(phone, 'older', 2);
      await review(phone, 3);
      await edit(mac, 'newer', 4);
      await sync();
      expect((await on(mac)).en, 'newer');
      expect((await on(mac)).fsrsLastReview, at(3));
    });

    test('changes within the same second still converge ($order)', () async {
      await edit(mac, 'one', 1);
      await edit(phone, 'two', 1);
      await sync();
    });

    test('an undone answer stays undone, even after an edit ($order)',
        () async {
      final g = await review(phone, 1);
      await sync();
      expect((await on(mac)).fsrsState, 'review');
      await vocabOf(phone).undo(g);
      await vocabOf(phone)
          .save(existing: await on(phone), et: word.et, en: 'my meaning');
      await sync();
      expect((await on(mac)).srs.isNew, isTrue);
      expect((await on(mac)).fsrsLastReview, isNull);
      expect((await on(mac)).en, 'my meaning');
    });
  }

  test('undo takes back the answer, not an edit made since', () async {
    final g = await review(mac, 1);
    await edit(mac, 'my meaning', 2);
    await vocabOf(mac).undo(g);
    expect((await on(mac)).en, 'my meaning');
    expect((await on(mac)).srs.isNew, isTrue);
  });

  test('a second change within the second is not lost to the first', () async {
    await edit(mac, 'zzz', 1);
    await syncMac.syncNow();
    await edit(mac, 'aaa', 1);
    await syncMac.syncNow();
    await syncPhone.syncNow();
    expect((await on(phone)).en, 'aaa');
    await settled();
  });

  test('a removed correction added again starts afresh everywhere', () async {
    const c = Correction('Ma lähen kool', 'Ma lähen kooli', 'case');
    final id = VocabRepo.correctionId(c);
    await vocabOf(mac).addCorrection(c, verified: true);
    await syncMac.syncNow();
    await syncPhone.syncNow();
    await review(phone, 1, id);
    await syncPhone.syncNow();
    await syncMac.syncNow();
    await vocabOf(mac).setDeleted(await on(mac, id), true);
    await vocabOf(mac).addCorrection(c, verified: true);
    await syncMac.syncNow();
    await syncPhone.syncNow();
    expect((await on(phone, id)).deleted, isFalse);
    expect((await on(phone, id)).srs.isNew, isTrue);
    await settled();
  });

  test('the same correction added on both devices keeps its reviews',
      () async {
    const c = Correction('Ma lähen kool', 'Ma lähen kooli', 'case');
    final id = VocabRepo.correctionId(c);
    await vocabOf(phone).addCorrection(c, verified: true);
    await review(phone, 1, id);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await vocabOf(mac).addCorrection(c, verified: true);
    for (final s in [syncMac, syncPhone, syncMac]) {
      await s.syncNow();
    }
    expect((await on(mac, id)).fsrsState, 'review');
    await settled();
  });

  test('an edit made while a sync runs keeps the review it brings', () async {
    await review(mac, 5);
    await syncMac.syncNow();
    await vocabOf(phone).save(et: 'ometi', en: 'yet'); // something to send
    remote.duringUpsert['vocab_items'] = () => edit(phone, 'my meaning', 6);
    await syncPhone.syncNow();
    expect((await on(phone)).en, 'my meaning');
    expect((await on(phone)).fsrsLastReview, at(5));
  });

  test('any mix of changes and syncs ends the same everywhere', () async {
    final random = Random(7);
    final ids = [
      for (final c in (await vocabOf(mac).session()).take(4)) c.id
    ];
    final en = <String, String>{}, seen = <String, DateTime>{};
    for (var i = 0; i < 120; i++) {
      final db = random.nextBool() ? mac : phone;
      final id = ids[random.nextInt(ids.length)];
      switch (random.nextInt(4)) {
        case 0:
          await edit(db, en[id] = 'meaning $i', i, id);
        case 1:
          await review(db, i, id);
          seen[id] = at(i);
        default:
          await (db == mac ? syncMac : syncPhone).syncNow();
      }
    }
    for (final s in [syncMac, syncPhone, syncMac]) {
      await s.syncNow();
    }
    await settled();
    for (final id in ids) {
      expect((await on(mac, id)).en, en[id], reason: id);
      expect((await on(mac, id)).fsrsLastReview, seen[id], reason: id);
    }
  });

  group('a server without the new columns', () {
    setUp(() => remote.hasWordDates = false);

    test('takes words as before, first into an empty table', () async {
      await edit(mac, 'my meaning', 1);
      final first = await syncMac.syncNow();
      expect((first.pushed, first.failed.length), (1, 0));
      await syncPhone.syncNow();
      expect((await on(phone)).en, 'my meaning');
      await review(phone, 2);
      await syncPhone.syncNow();
      await syncMac.syncNow();
      expect((await on(mac)).fsrsLastReview, at(2));
      for (final s in [syncMac, syncPhone]) {
        final r = await s.syncNow();
        expect((r.pushed, r.pulled, r.failed.length), (0, 0, 0));
      }
    });

    test('keeps the old rule: the later row wins as a whole', () async {
      await edit(mac, 'my meaning', 1);
      await syncMac.syncNow();
      await review(phone, 2);
      await syncPhone.syncNow();
      await syncMac.syncNow();
      expect((await on(mac)).en, word.en);
      expect((await on(mac)).fsrsLastReview, at(2));
    });

    test('works by parts once schema.sql has been run', () async {
      await edit(mac, 'my meaning', 1);
      await syncMac.syncNow();
      await syncPhone.syncNow();
      remote.hasWordDates = true;
      for (final s in [syncMac, syncPhone, syncMac]) {
        expect((await s.syncNow()).failed, isEmpty);
      }
      await settled();
      await remove(mac, 3);
      await review(phone, 4);
      for (final s in [syncPhone, syncMac, syncPhone]) {
        await s.syncNow();
      }
      await settled();
      expect((await on(phone)).deleted, isTrue);
      expect((await on(phone)).fsrsLastReview, at(4));
    });
  });

  group('a phone still on 0.10.1', () {
    test('has its later edit taken over, over the older dates', () async {
      await edit(mac, 'from the Mac', 1);
      await syncMac.syncNow();
      await syncOldPhone.syncNow();
      await edit(phone, 'from the phone', 3);
      await syncOldPhone.syncNow();
      await syncMac.syncNow();
      expect((await on(mac)).en, 'from the phone');
      final again = await syncMac.syncNow();
      expect((again.pushed, again.pulled), (0, 0));
    });

    test('has its later answer and undo taken over', () async {
      await edit(mac, 'from the Mac', 1);
      await syncMac.syncNow();
      await syncOldPhone.syncNow();
      final g = await review(phone, 3);
      await syncOldPhone.syncNow();
      await syncMac.syncNow();
      expect((await on(mac)).fsrsLastReview, at(3));
      expect((await on(mac)).en, 'from the Mac');
      await vocabOf(phone).undo(g);
      await syncOldPhone.syncNow();
      await syncMac.syncNow();
      expect((await on(mac)).srs.isNew, isTrue);
    });

    test('cannot overwrite a newer edit with a row sent too late', () async {
      await edit(phone, 'older', 2);
      remote.duringUpsert['vocab_items'] = () async {
        await edit(mac, 'newer', 4);
        await syncMac.syncNow();
      };
      await syncOldPhone.syncNow();
      expect(remote.tables['vocab_items']![word.id]!['en'], 'older');
      await syncMac.syncNow();
      await syncOldPhone.syncNow();
      expect((await on(mac)).en, 'newer');
      expect((await on(phone)).en, 'newer');
    });
  });

  group('import', () {
    test('takes the newer text and the newer review from either side',
        () async {
      await edit(phone, 'my meaning', 1);
      await review(mac, 2);
      final plan = await planImport(mac, await exportJson(phone));
      expect((plan.added, plan.newer), (0, 1));
      await plan.apply();
      expect((await on(mac)).en, 'my meaning');
      expect((await on(mac)).fsrsLastReview, at(2));
      expect((await planImport(mac, await exportJson(phone))).isEmpty, isTrue);

      await (await planImport(phone, await exportJson(mac))).apply();
      expect(await words(phone), await words(mac));
    });

    test('a file does not bring a removed word back', () async {
      await review(phone, 2);
      await remove(mac, 1);
      await (await planImport(mac, await exportJson(phone))).apply();
      expect((await on(mac)).deleted, isTrue);
      expect((await on(mac)).fsrsLastReview, at(2));
    });

    test('a file from 0.10.1 counts as a whole', () async {
      await edit(phone, 'my meaning', 1);
      await review(phone, 3);
      final file = jsonDecode(await exportJson(phone)) as Map<String, dynamic>;
      file['schema_version'] = 4;
      for (final w in (file['vocab_items'] as List).cast<Map>()) {
        w
          ..remove('editedAt')
          ..remove('fsrsUpdatedAt');
      }
      await edit(mac, 'older', 2);
      await (await planImport(mac, jsonEncode(file))).apply();
      expect((await on(mac)).en, 'my meaning');
      expect((await on(mac)).fsrsLastReview, at(3));
      expect((await planImport(mac, jsonEncode(file))).isEmpty, isTrue);

      await edit(mac, 'newest', 4);
      expect((await planImport(mac, jsonEncode(file))).isEmpty, isTrue);
    });
  });
}
