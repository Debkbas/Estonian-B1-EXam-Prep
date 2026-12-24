import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/db.dart';
import 'data/repo.dart';
import 'data/seed_loader.dart';
import 'features/speech/hub_server.dart';
import 'features/speech/speech_config.dart';
import 'services/day_status.dart';
import 'services/secret_store.dart';
import 'services/sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = RadaDb();
  if (Platform.isAndroid) {
    db.secrets = AndroidSecretStore();
    await moveSecrets(db, db.secrets!);
  }
  await seedSyllabus(db);
  await seedExamAssetsIfEmpty(db);
  await seedVocab(db);

  final repo = Repo(db);
  final syncConfigured = await initSupabaseFromSettings(repo);
  final themeName = await repo.getSetting('theme');

  if (Platform.isMacOS) {
    macHub = HubServer(repo, () => LocalBrain.load(repo));
    unawaited(macHub!.restore());
  }

  runApp(RadaApp(
    db: db,
    syncConfigured: syncConfigured,
    initialThemeName: themeName,
    menuBar: Platform.isMacOS ? MacStreakBar() : null,
    reminders: Platform.isAndroid ? AndroidReminders() : null,
  ));
}
