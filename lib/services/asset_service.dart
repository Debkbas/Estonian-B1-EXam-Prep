import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../data/db.dart';
import 'export_service.dart';

/// Spec §7 — downloads official exam materials once, checksums them,
/// records local_path. Files live in the app's support directory.
class AssetService {
  final RadaDb db;
  AssetService(this.db);

  /// Removes a download that turned out to be unusable, so that the next try
  /// fetches it again.
  Future<void> discard(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  Future<String> ensureDownloaded(ExamAsset asset) async {
    if (asset.localPath != null && await File(asset.localPath!).exists()) {
      return asset.localPath!;
    }
    final dir = await getApplicationSupportDirectory();
    final ext = asset.kind == 'mp3' ? 'mp3' : 'pdf';
    final file = File('${dir.path}/exam_assets/${asset.id}.$ext');

    // A server that says nothing gives up after a while; a slow download of a
    // long recording may take its time.
    final client = http.Client();
    final http.Response resp;
    try {
      final answer = await client
          .send(http.Request('GET', Uri.parse(asset.remoteUrl)))
          .timeout(const Duration(seconds: 25));
      resp = await http.Response.fromStream(answer);
    } finally {
      client.close();
    }
    if (resp.statusCode != 200) {
      throw Exception('Download failed HTTP ${resp.statusCode}');
    }
    await _keep(asset, file, resp.bodyBytes);
    return file.path;
  }

  /// Uses the learner's own recording in place of the download, for when the
  /// official address cannot be reached.
  Future<String> useOwnFile(ExamAsset asset, SoundFile sound) async {
    final ext = RegExp(r'\.([A-Za-z0-9]{2,4})$').firstMatch(sound.name)?.group(1);
    final dir = await getApplicationSupportDirectory();
    // A new name each time: a player must not mistake it for the old file.
    final file = File(
        '${dir.path}/exam_assets/${asset.id}-own-${DateTime.now().millisecondsSinceEpoch}.${ext ?? 'mp3'}');
    await _keep(asset, file, sound.bytes);
    final old = asset.localPath;
    if (old != null && old != file.path) await discard(old);
    return file.path;
  }

  Future<void> _keep(ExamAsset asset, File file, List<int> bytes) async {
    await file.create(recursive: true);
    await file.writeAsBytes(bytes);
    await (db.update(db.examAssets)..where((a) => a.id.equals(asset.id)))
        .write(ExamAssetsCompanion(
      localPath: Value(file.path),
      sha256: Value(sha256.convert(bytes).toString()),
      updatedAt: Value(DateTime.now()),
    ));
  }
}
