import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/db.dart';

/// Settings that belong in the phone's secure storage, not in the database:
/// Android's automatic backup may copy the database to the user's account.
///
/// The Mac keeps them in the database. Rada has no developer signature, so
/// macOS sees every update as a different app and would ask for the login
/// password before handing the key over (tested 24 Dec 2026).
const secretKeys = {'anthropic_key', 'hub_link'};

abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class AndroidSecretStore implements SecretStore {
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Stores [value] and makes sure that it can be read back.
Future<bool> putSecret(SecretStore store, String key, String value) async {
  try {
    if (value.isEmpty) {
      await store.delete(key);
      return true;
    }
    await store.write(key, value);
    return await store.read(key) == value;
  } catch (_) {
    return false;
  }
}

/// Moves keys saved by earlier versions out of the database. A key leaves the
/// database only once secure storage has it.
Future<void> moveSecrets(RadaDb db, SecretStore store) async {
  final rows = await (db.select(db.settingsKv)
        ..where((s) => s.key.isIn(secretKeys)))
      .get();
  var moved = false;
  for (final r in rows) {
    if (!await putSecret(store, r.key, r.value)) continue;
    await (db.delete(db.settingsKv)..where((s) => s.key.equals(r.key))).go();
    moved = true;
  }
  // Deleted rows stay readable in the file until it is rewritten.
  if (moved) {
    await db.customStatement('VACUUM');
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
  }
}
