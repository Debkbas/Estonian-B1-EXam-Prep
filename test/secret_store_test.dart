import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/hub.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/services/secret_store.dart';

class FakeSecrets implements SecretStore {
  final Map<String, String> values = {};
  bool broken = false;

  void _check() {
    if (broken) throw Exception('keystore');
  }

  @override
  Future<String?> read(String key) async {
    _check();
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _check();
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    values.remove(key);
  }
}

void main() {
  late RadaDb db;
  late Repo repo;
  late FakeSecrets secrets;
  setUp(() {
    db = RadaDb(NativeDatabase.memory());
    repo = Repo(db);
    secrets = FakeSecrets();
  });
  tearDown(() => db.close());

  Future<Set<String>> inDatabase() async =>
      {for (final r in await db.select(db.settingsKv).get()) r.key};

  test('without a store everything stays as it was', () async {
    await repo.setSetting('anthropic_key', 'k');
    expect(await inDatabase(), {'anthropic_key'});
    expect(await repo.getSetting('anthropic_key'), 'k');
  });

  test('only secrets go to the store', () async {
    db.secrets = secrets;
    await repo.setSetting('anthropic_key', 'k');
    await repo.setSetting('goal_minutes', '30');
    expect(await inDatabase(), {'goal_minutes'});
    expect(secrets.values, {'anthropic_key': 'k'});
    expect(await repo.getSetting('anthropic_key'), 'k');
    expect(await repo.getSetting('goal_minutes'), '30');
    await repo.setSetting('anthropic_key', '');
    expect(secrets.values, isEmpty);
    expect(await repo.getSetting('anthropic_key'), isNull);
  });

  test('speech settings and the Mac pairing use it', () async {
    db.secrets = secrets;
    final c = await SpeechConfig.load(repo)
      ..anthropicKey = 'k';
    await c.save(repo);
    await c.setHub(
        repo,
        const HubLink(
            id: 'i', name: 'Mac', host: 'h', port: 1, device: 'd', key: 'x'));
    expect(secrets.values.keys, {'anthropic_key', 'hub_link'});
    final again = await SpeechConfig.load(repo);
    expect(again.anthropicKey, 'k');
    expect(again.hub!.link.key, 'x');
    await again.setHub(repo, null);
    expect((await SpeechConfig.load(repo)).hub, isNull);
  });

  test('an unreadable store means entering the key again, not a crash',
      () async {
    db.secrets = secrets;
    await repo.setSetting('anthropic_key', 'k');
    secrets.broken = true;
    expect(await repo.getSetting('anthropic_key'), isNull);
    // Saving still works, and the newest value wins once it recovers.
    await repo.setSetting('anthropic_key', 'new');
    expect(await repo.getSetting('anthropic_key'), 'new');
    secrets.broken = false;
    expect(await repo.getSetting('anthropic_key'), 'new');
    await moveSecrets(db, secrets);
    expect(secrets.values, {'anthropic_key': 'new'});
    expect(await inDatabase(), isEmpty);
  });

  test('moving: kept until the store has it', () async {
    await repo.setSetting('anthropic_key', 'k');
    secrets.broken = true;
    await moveSecrets(db, secrets);
    expect(await inDatabase(), {'anthropic_key'});
  });

  test('after moving, the key is gone from the database file', () async {
    final dir = await Directory.systemTemp.createTemp('secrets');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/rada.sqlite');
    final onDisk = RadaDb(NativeDatabase(file));
    final r = Repo(onDisk);
    const key = 'example-key-that-must-disappear';
    await r.setSetting('anthropic_key', key);
    await r.setSetting('goal_minutes', '30');
    bool visible() => [
          for (final f in dir.listSync().whereType<File>())
            String.fromCharCodes(f.readAsBytesSync())
        ].any((s) => s.contains(key));
    expect(visible(), isTrue);
    await moveSecrets(onDisk, secrets);
    expect(visible(), isFalse);
    expect(secrets.values, {'anthropic_key': key});
    expect(await r.getSetting('goal_minutes'), '30');
    await onDisk.close();
  });
}
