import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'tts_service.dart';

/// Piper's Estonian voice, which speaks on the device itself: four speakers
/// from the University of Tartu's news corpus (CC BY). Downloaded once.
class PiperVoice {
  static const _url = 'https://huggingface.co/rhasspy/piper-voices/resolve/'
      '6f75de497640247e030d7607ac2a5fe335b6f8e9/'
      'et/et_EE/news/medium/et_EE-news-medium.onnx';
  static const _sha256 =
      'e4a55ec42364c5a2d060bf51ef7525b141b24cd56426f61a3702b44f68f5f21f';
  static const megabytes = 77;

  final Future<Directory> Function() _support;
  final http.Client Function() _client;
  const PiperVoice(
      [this._support = getApplicationSupportDirectory,
      this._client = http.Client.new]);

  Future<Directory> folder() async =>
      Directory('${(await _support()).path}/piper_et_1');

  static String modelIn(Directory d) => '${d.path}/voice.onnx';

  Future<bool> installed() async => File(modelIn(await folder())).exists();

  Future<void> remove() async {
    final d = await folder();
    if (await d.exists()) await d.delete(recursive: true);
  }

  static Future<void>? _installing;
  static final _watchers = <void Function(double part)>[];

  /// [onProgress] hears 0 to 1. The model gets its final name last, so half a
  /// download never counts as installed. Asked again meanwhile, e.g. after
  /// the settings were closed and opened, it joins the running download: two
  /// would write into the same file.
  Future<void> install({void Function(double part)? onProgress}) {
    if (onProgress != null) _watchers.add(onProgress);
    return _installing ??= _install().whenComplete(() {
      _installing = null;
      _watchers.clear();
    });
  }

  Future<void> _install() async {
    final dir = await folder();
    await Directory('${dir.path}/espeak/lang/urj').create(recursive: true);
    for (final (asset, to) in [
      ('tokens.txt', 'tokens.txt'),
      for (final f in [
        'phondata',
        'phonindex',
        'phontab',
        'intonations',
        'et_dict'
      ])
        (f, 'espeak/$f'),
      ('et', 'espeak/lang/urj/et'),
    ]) {
      final data = await rootBundle.load('assets/voice/$asset');
      await File('${dir.path}/$to').writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    }

    final part = File('${dir.path}/voice.part');
    final client = _client();
    try {
      final answer = await client
          .send(http.Request('GET', Uri.parse(_url)))
          .timeout(const Duration(seconds: 25));
      if (answer.statusCode != 200) {
        throw TtsException('Voice download HTTP ${answer.statusCode}');
      }
      final total = answer.contentLength ?? megabytes * 1000 * 1000;
      var got = 0;
      final sink = part.openWrite();
      try {
        await for (final bytes
            in answer.stream.timeout(const Duration(seconds: 60))) {
          sink.add(bytes);
          got += bytes.length;
          for (final w in _watchers) {
            w((got / total).clamp(0, 1));
          }
        }
      } finally {
        await sink.close();
      }
      final sum = await sha256.bind(part.openRead()).first;
      if ('$sum' != _sha256) {
        throw TtsException('The voice file arrived damaged');
      }
      await part.writeAsBytes(_labels(), mode: FileMode.append, flush: true);
      await part.rename(modelIn(dir));
    } finally {
      client.close();
      if (await part.exists()) await part.delete();
    }
  }

  /// What sherpa-onnx wants to read from a Piper model. An ONNX file is a
  /// protobuf message, so entries (field 14) can simply be added at its end.
  static Uint8List _labels() {
    final out = BytesBuilder();
    List<int> text(int tag, String s) {
      final b = utf8.encode(s);
      return [tag, b.length, ...b];
    }

    for (final (key, value) in const [
      ('model_type', 'vits'),
      ('comment', 'piper'),
      ('language', 'Estonian'),
      ('voice', 'et'),
      ('has_espeak', '1'),
      ('n_speakers', '4'),
      ('sample_rate', '22050'),
    ]) {
      final entry = [...text(0x0A, key), ...text(0x12, value)];
      out.add([0x72, entry.length, ...entry]);
    }
    return out.toBytes();
  }
}

/// Speaks with [PiperVoice] on its own isolate, since one sentence takes
/// longer than a frame.
class PiperTts implements TtsService {
  final PiperVoice voice;

  /// Where the native library is, in tests.
  final String? library;
  PiperTts({this.voice = const PiperVoice(), this.library});

  /// Neurokõne's names stay valid: the nearest speaker answers.
  static int speaker(String voice) => switch (voice) {
        'albert' || 'tambet' || 'indrek' || 'peeter' => 0,
        'kalev' || 'meelis' || 'luukas' => 1,
        'vesta' || 'liivika' || 'kylli' => 3,
        _ => 2,
      };

  /// The model takes about 200 MB of memory, so it goes when nobody speaks.
  static const _rest = Duration(minutes: 2);

  Future<SendPort>? _worker;
  Timer? _idle;
  int _busy = 0;

  @override
  Future<String> synthesize(String text,
      {String voice = 'mari', double speed = 1.0}) async {
    final dir = await this.voice.folder();
    final key = sha256
        .convert(utf8.encode('piper2|${speaker(voice)}|$speed|$text'))
        .toString();
    final file = File('${dir.parent.path}/tts_cache/p-$key.wav');
    if (await file.exists()) return file.path;
    await file.parent.create(recursive: true);

    _idle?.cancel();
    _busy++;
    try {
      final port = await (_worker ??= _start(dir.path));
      final answer = ReceivePort();
      final part = '${file.path}.${DateTime.now().microsecondsSinceEpoch}';
      port.send((text, speaker(voice), speed, part, answer.sendPort));
      final error = await answer.first as String?;
      if (error != null) throw TtsException(error);
      await File(part).rename(file.path);
      return file.path;
    } catch (_) {
      if (_busy == 1) close();
      rethrow;
    } finally {
      _busy--;
      if (_busy == 0) _idle = Timer(_rest, close);
    }
  }

  static const _rate = 22050;

  /// One by one, since the library hardly pauses between them. "7. märtsil"
  /// stays together.
  static List<String> sentences(String text) => text
      .split(RegExp(r'(?<=[^\d\s][.!?…])\s+(?=[\p{Lu}\d„"«–])|\n+', unicode: true))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  /// With a breath between sentences and a little quiet around them, and as
  /// loud as the voice allows.
  static Float32List joined(List<Float32List> parts, int rate) {
    var peak = 0.0;
    for (final p in parts) {
      for (final x in p) {
        if (x.abs() > peak) peak = x.abs();
      }
    }
    if (peak == 0) return Float32List(0);
    final edge = rate ~/ 8, breath = rate * 2 ~/ 5;
    final out = Float32List(edge * 2 +
        breath * (parts.length - 1) +
        parts.fold(0, (n, p) => n + p.length));
    var at = edge;
    for (final p in parts) {
      for (var i = 0; i < p.length; i++) {
        out[at + i] = p[i] * 0.95 / peak;
      }
      at += p.length + breath;
    }
    return out;
  }

  void close() {
    _idle?.cancel();
    _worker?.then((p) => p.send(null)).ignore();
    _worker = null;
  }

  Future<SendPort> _start(String dir) async {
    final ready = ReceivePort();
    await Isolate.spawn(_work, (ready.sendPort, dir, library));
    final first = await ready.first;
    if (first is SendPort) return first;
    _worker = null;
    throw TtsException('$first');
  }

  static void _work((SendPort, String, String?) start) {
    final (ready, dir, library) = start;
    final sherpa.OfflineTts tts;
    try {
      sherpa.initBindings(library);
      tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(
            model: '$dir/voice.onnx',
            tokens: '$dir/tokens.txt',
            dataDir: '$dir/espeak',
            noiseScale: 0.5,
            noiseScaleW: 0.333,
            lengthScale: 1.1, // a little slower than the news
          ),
          numThreads: 2,
          debug: false,
        ),
        maxNumSenetences: 1,
      ));
    } catch (e) {
      ready.send('Voice: $e');
      return;
    }
    final inbox = ReceivePort();
    ready.send(inbox.sendPort);
    inbox.listen((message) {
      if (message == null) {
        tts.free();
        inbox.close();
        return;
      }
      final (text, sid, speed, path, answer)
          = message as (String, int, double, String, SendPort);
      try {
        final parts = [
          for (final s in sentences(text))
            tts.generate(text: s, sid: sid, speed: speed).samples
        ];
        final sound = joined(parts, _rate);
        final ok = sound.isNotEmpty &&
            sherpa.writeWave(
                filename: path, samples: sound, sampleRate: _rate);
        answer.send(ok ? null : 'The voice could not say this');
      } catch (e) {
        answer.send('Voice: $e');
      }
    });
  }
}

/// The offline voice once it is installed, Tartu's service before that.
class RadaTts implements TtsService {
  static final _piper = PiperTts();
  static final _online = NeurokoneTts();
  const RadaTts();

  @override
  Future<String> synthesize(String text,
      {String voice = 'mari', double speed = 1.0}) async {
    if (await _piper.voice.installed()) {
      try {
        return await _piper.synthesize(text, voice: voice, speed: speed);
      } on TtsException {
        // Rather a slow voice than none.
      }
    }
    return _online.synthesize(text, voice: voice, speed: speed);
  }

  /// Before the files go away.
  static void release() => _piper.close();
}
