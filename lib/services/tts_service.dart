import 'dart:io';
import 'package:crypto/crypto.dart' show sha256;
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Spec §6.1 — Neurokõne (TartuNLP) TTS with disk cache.
abstract class TtsService {
  /// Returns a local file path to synthesized audio for [text].
  Future<String> synthesize(String text, {String voice, double speed});
}

/// A line to say and who says it.
typedef VoiceLine = ({String text, String voice});

/// Neurokõne over the public TartuNLP API, each sound fetched once. The
/// service can take many seconds for a sentence, so screens that know what
/// comes next prepare it ahead.
class NeurokoneTts implements TtsService {
  static const _endpoint = 'https://api.tartunlp.ai/text-to-speech/v2';

  /// Its own gateway gives up after 30 to 60 seconds.
  static const _limit = Duration(seconds: 70);

  /// Shared, so that listening to a line that is being prepared waits for it
  /// instead of asking twice.
  static final Map<String, Future<String>> _running = {};

  static Future<File> _file(String text, String voice, double speed) async {
    final key = sha256.convert(utf8.encode('$voice|$speed|$text')).toString();
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/tts_cache/$key.wav');
  }

  @override
  Future<String> synthesize(String text,
      {String voice = 'mari', double speed = 1.0}) async {
    final file = await _file(text, voice, speed);
    if (await file.exists()) return file.path;
    return _running[file.path] ??= _fetch(file, text, voice, speed)
        .whenComplete(() => _running.remove(file.path));
  }

  Future<String> _fetch(
      File file, String text, String voice, double speed) async {
    final resp = await http
        .post(
          Uri.parse(_endpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'text': text, 'speaker': voice, 'speed': speed}),
        )
        .timeout(_limit);
    if (resp.statusCode != 200) {
      throw TtsException('Neurokõne HTTP ${resp.statusCode}');
    }
    // Written aside first: a half-written file would be broken for good.
    final part = File('${file.path}.part');
    await part.create(recursive: true);
    await part.writeAsBytes(resp.bodyBytes);
    await part.rename(file.path);
    return file.path;
  }
}

/// Fetches lines before they are needed, two at a time to go easy on a free
/// service. A new call replaces the one before.
class VoicePrep {
  final TtsService tts;
  VoicePrep(this.tts);

  /// After this many failures in a row the service counts as down.
  static const giveUpAfter = 3;
  int _run = 0;

  void cancel() => _run++;

  /// [onProgress] hears how many lines are ready, and at the end whether the
  /// service gave up.
  Future<void> prepare(List<VoiceLine> lines,
      {void Function(int ready, bool gaveUp)? onProgress}) async {
    final run = ++_run;
    final queue = lines.toSet().toList();
    var ready = 0, failed = 0;
    Future<void> worker() async {
      while (queue.isNotEmpty && failed < giveUpAfter) {
        final line = queue.removeAt(0);
        try {
          await tts.synthesize(line.text, voice: line.voice);
          ready++;
          failed = 0;
        } catch (_) {
          failed++;
        }
        if (run != _run) return;
        onProgress?.call(ready, false);
      }
    }

    await Future.wait([worker(), worker()]);
    if (run == _run) onProgress?.call(ready, failed >= giveUpAfter);
  }
}

class TtsException implements Exception {
  final String message;
  TtsException(this.message);
  @override
  String toString() => 'TtsException: $message';
}
