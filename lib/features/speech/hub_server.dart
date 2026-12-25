import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../data/repo.dart';
import '../../domain/hub.dart';
import '../../services/llm_service.dart';

/// What the Mac does for a phone. Whisper and LM Studio stay private to the
/// Mac; phones only ever reach them through [HubServer].
abstract class HubBrain {
  Future<bool> sttReady();
  Future<bool> llmReady();
  Future<String> transcribe(String path);
  Future<String> chat(String system, List<ChatMsg> messages);
}

/// Set at start-up on the Mac, null elsewhere.
HubServer? macHub;

/// Lets paired phones use this Mac's Whisper and LM Studio. Off by default.
class HubServer extends ChangeNotifier {
  final Repo repo;

  /// Asked anew for every request, so changed settings count at once.
  final Future<HubBrain> Function() brain;
  final int _wantedPort;
  final InternetAddress _bind;
  final DateTime Function() _now;

  HubServer(this.repo, this.brain,
      {int port = hubPort, InternetAddress? bind, DateTime Function()? now})
      : _wantedPort = port,
        _bind = bind ?? InternetAddress.anyIPv4,
        _now = now ?? DateTime.now;

  HttpServer? _http;
  RawDatagramSocket? _udp;
  String _id = '';
  List<HubDevice> devices = [];

  /// This Mac's addresses, for phones that cannot find it by themselves.
  List<String> addresses = [];
  String? error;

  String? _code;
  DateTime? _codeUntil;
  Timer? _codeEnd;
  int _triesLeft = 0;

  bool get running => _http != null;
  int get port => _http?.port ?? _wantedPort;

  /// The current pairing code, or null once used, expired or guessed at.
  String? get code =>
      _codeUntil != null && _now().isBefore(_codeUntil!) ? _code : null;

  static String get name =>
      Platform.localHostname.replaceFirst(RegExp(r'\.(local|lan|home)$'), '');

  /// Starts again after a relaunch if it was on.
  Future<void> restore() async {
    if (await repo.getSetting('hub_on') == '1') await _start();
  }

  Future<void> setOn(bool on) async {
    await repo.setSetting('hub_on', on ? '1' : '0');
    if (on) {
      await _start();
      if (running) newCode();
    } else {
      await stop();
    }
  }

  void newCode() {
    _code = randomCode();
    _codeUntil = _now().add(codeLifetime);
    _triesLeft = codeAttempts;
    // The panel must not go on showing a code that no longer works.
    _codeEnd?.cancel();
    _codeEnd = Timer(codeLifetime, () {
      _dropCode();
      notifyListeners();
    });
    notifyListeners();
  }

  void _dropCode() {
    _codeEnd?.cancel();
    _code = _codeUntil = null;
  }

  Future<void> remove(HubDevice d) async {
    devices = [...devices.where((x) => x.id != d.id)];
    await _saveDevices();
  }

  Future<void> _saveDevices() async {
    await repo.setSetting(
        'hub_devices', jsonEncode([for (final d in devices) d.toJson()]));
    notifyListeners();
  }

  Future<void> _start() async {
    if (running) return;
    error = null;
    try {
      _id = await repo.getSetting('hub_id') ?? '';
      if (_id.isEmpty) {
        _id = randomKey().substring(0, 16);
        await repo.setSetting('hub_id', _id);
      }
      devices = HubDevice.decodeList(await repo.getSetting('hub_devices'));
      HttpServer http;
      try {
        http = await HttpServer.bind(_bind, _wantedPort);
      } on SocketException {
        http = await HttpServer.bind(_bind, 0); // taken: the phone is told
      }
      _http = http;
      http.listen((r) => unawaited(_handle(r)), onError: (_) {});
      await _listenForPhones();
      addresses = [
        for (final i
            in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in i.addresses) '${a.address}:$port',
      ];
    } catch (e) {
      error = '$e';
      await stop();
    }
    notifyListeners();
  }

  /// Without this socket phones can still connect by address.
  Future<void> _listenForPhones() async {
    try {
      final udp = await RawDatagramSocket.bind(_bind, _wantedPort);
      _udp = udp;
      udp.listen((event) {
        if (event != RawSocketEvent.read) return;
        final d = udp.receive();
        if (d == null || String.fromCharCodes(d.data) != hubQuestion) return;
        udp.send(
            utf8.encode(jsonEncode({'id': _id, 'name': name, 'port': port})),
            d.address,
            d.port);
      }, onError: (_) {});
    } on SocketException catch (_) {}
  }

  int? get discoveryPort => _udp?.port;

  Future<void> stop() async {
    _udp?.close();
    _udp = null;
    final http = _http;
    _http = null;
    _dropCode();
    await http?.close(force: true);
    notifyListeners();
  }

  // ---- requests ----------------------------------------------------------------

  Future<void> _handle(HttpRequest r) async {
    try {
      // Phones send no Origin; web pages in a browser do.
      if (r.headers.value('origin') != null) throw const _Refused(403, 'origin');
      final Map<String, Object?> answer;
      switch ('${r.method} ${r.uri.path}') {
        case 'GET /hello':
          answer = _hello(r.uri.queryParameters);
        case 'POST /pair':
          answer = await _pair(await _json(r, 2 * 1024));
        case 'GET /status':
          _device(r);
          final b = await brain();
          final ready = await Future.wait([b.sttReady(), b.llmReady()]);
          answer = {'stt': ready[0], 'llm': ready[1]};
        case 'POST /transcribe':
          _device(r);
          answer = {'text': await _transcribe(await _body(r, maxAudioBytes))};
        case 'POST /chat':
          _device(r);
          answer = {'text': await _chat(await _json(r, 512 * 1024))};
        case 'POST /unpair':
          await remove(_device(r));
          answer = {};
        default:
          throw const _Refused(404, 'unknown request');
      }
      await _send(r, 200, answer);
    } on _Refused catch (e) {
      await _send(r, e.status, {'error': e.reason});
    } catch (e) {
      // Whisper or LM Studio failed; the phone shows why.
      await _send(r, 502, {'error': '$e'});
    }
  }

  Future<void> _send(HttpRequest r, int status, Map<String, Object?> body) async {
    try {
      r.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await r.response.close();
    } catch (_) {} // the phone has gone
  }

  Future<List<int>> _body(HttpRequest r, int max) async {
    if (r.contentLength > max) throw const _Refused(413, 'too large');
    final out = BytesBuilder(copy: false);
    await for (final chunk in r) {
      out.add(chunk);
      if (out.length > max) throw const _Refused(413, 'too large');
    }
    return out.takeBytes();
  }

  Future<Map<String, dynamic>> _json(HttpRequest r, int max) async {
    try {
      return jsonDecode(utf8.decode(await _body(r, max)))
          as Map<String, dynamic>;
    } on _Refused {
      rethrow;
    } catch (_) {
      throw const _Refused(400, 'not understood');
    }
  }

  HubDevice _device(HttpRequest r) {
    final auth = r.headers.value('authorization') ?? '';
    final hash = keyHash(auth.replaceFirst('Bearer ', ''));
    return devices.firstWhere((d) => d.hash == hash,
        orElse: () => throw const _Refused(401, 'not paired'));
  }

  Map<String, Object?> _hello(Map<String, String> q) {
    final device = devices.where((d) => d.id == q['device']).firstOrNull;
    final nonce = q['nonce'] ?? '';
    return {
      'id': _id,
      'name': name,
      if (device != null && nonce.length >= 16)
        'proof': hubProof(device.hash, nonce),
    };
  }

  Future<Map<String, Object?>> _pair(Map<String, dynamic> j) async {
    if (code == null) throw const _Refused(410, 'no code');
    if (j['code'] != code) {
      if (--_triesLeft <= 0) {
        _dropCode();
        notifyListeners();
        throw const _Refused(410, 'no code');
      }
      throw const _Refused(403, 'wrong code');
    }
    final id = j['device'], label = j['name'];
    if (id is! String || id.length < 16 || id.length > 64 || label is! String) {
      throw const _Refused(400, 'not understood');
    }
    _dropCode(); // one phone per code
    final key = randomKey();
    devices = [
      ...devices.where((d) => d.id != id),
      HubDevice(id, label.length > 40 ? label.substring(0, 40) : label,
          keyHash(key), _now()),
    ];
    await _saveDevices();
    return {'id': _id, 'name': name, 'key': key};
  }

  Future<String> _transcribe(List<int> audio) async {
    final dir = await Directory.systemTemp.createTemp('rada-hub');
    try {
      final file = File('${dir.path}/speech.wav');
      await file.writeAsBytes(audio);
      return await (await brain()).transcribe(file.path);
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<String> _chat(Map<String, dynamic> j) async {
    final List<ChatMsg> messages;
    final String system;
    try {
      system = j['system'] as String;
      messages = [
        for (final m in j['messages'] as List)
          ChatMsg(m['role'] as String, m['content'] as String),
      ];
    } catch (_) {
      throw const _Refused(400, 'not understood');
    }
    return (await brain()).chat(system, messages);
  }
}

class _Refused implements Exception {
  final int status;
  final String reason;
  const _Refused(this.status, this.reason);
}
