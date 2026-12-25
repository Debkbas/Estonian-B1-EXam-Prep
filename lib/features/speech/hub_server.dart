import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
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

  /// Only ever moves forward: setting the clock back must not make an old
  /// challenge valid again.
  final Duration Function() _uptime;

  final Future<List<String>> Function() _lookUp;

  static Future<List<String>> _myAddresses() async => [
        for (final i
            in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in i.addresses) a.address,
      ];

  /// How long a caller may stay silent in the middle of a request.
  final Duration patience;

  HubServer(this.repo, this.brain,
      {int port = hubPort,
      InternetAddress? bind,
      DateTime Function()? now,
      Duration Function()? uptime,
      this.patience = const Duration(seconds: 30),
      Future<List<String>> Function() myAddresses = _myAddresses})
      : _wantedPort = port,
        _lookUp = myAddresses,
        _bind = bind ?? InternetAddress.anyIPv4,
        _now = now ?? DateTime.now,
        _uptime = uptime ?? _stopwatch();

  static Duration Function() _stopwatch() {
    final w = Stopwatch()..start();
    return () => w.elapsed;
  }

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
  Timer? _addressCheck;
  int _triesLeft = 0;

  /// A phone with 0.10.1 or older had the right code. It cannot show why it
  /// was refused, so the Mac does.
  bool outdatedPhone = false;

  /// Marks the challenges of this run of Rada, so that none has to be kept
  /// until it is used, and none outlives a restart.
  final _ownKey = randomKey();
  int _challenges = 0;

  /// Used challenges with their age, until they expire. Only sealed requests
  /// get in here, so strangers cannot fill it.
  final _used = <String, int>{};
  static const _maxUsed = 1000;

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
    outdatedPhone = false;
    // The panel must not go on showing a code that no longer works.
    _codeEnd?.cancel();
    // They are only shown next to the code.
    unawaited(_findAddresses());
    _addressCheck?.cancel();
    _addressCheck = Timer.periodic(
        const Duration(seconds: 5), (_) => unawaited(_findAddresses()));
    _codeEnd = Timer(codeLifetime, () {
      _dropCode();
      notifyListeners();
    });
    notifyListeners();
  }

  /// The Mac may have moved to another network since it was switched on.
  Future<void> _findAddresses() async {
    final List<String> found;
    try {
      found = [for (final a in await _lookUp()) '$a:$port'];
    } catch (_) {
      return; // the last known ones are better than none
    }
    if (!running || found.join() == addresses.join()) return;
    addresses = found;
    notifyListeners();
  }

  void _dropCode() {
    _codeEnd?.cancel();
    _addressCheck?.cancel();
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
      await _findAddresses();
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
    _Sealed? from; // known: the answer gets a seal, also a refusal
    var read = false;
    Future<void> reply(int status, Map<String, Object?> answer) async {
      if (from == null && !read) await _skip(r);
      await _send(r, status, answer, from);
    }

    try {
      // Phones send no Origin; web pages in a browser do.
      if (r.headers.value('origin') != null) throw const _Refused(403, 'origin');
      final Map<String, Object?> answer;
      switch ('${r.method} ${r.uri.path}') {
        case 'GET /hello':
          answer = _hello(r.uri.queryParameters);
        case 'POST /pair':
          read = true;
          // Anyone may call this one, so there is a limit to the whole of it.
          answer = await _pair(_json(await _body(r, 2 * 1024)
              .timeout(patience, onTimeout: () => throw _tooSlow)));
        case 'GET /status':
          from = _sealed(r);
          await _body(r, 0, from);
          final b = await brain();
          final ready = await Future.wait([b.sttReady(), b.llmReady()]);
          answer = {'stt': ready[0], 'llm': ready[1]};
        case 'POST /transcribe':
          from = _sealed(r);
          answer = {
            'text': await _transcribe(await _body(r, maxAudioBytes, from))
          };
        case 'POST /chat':
          from = _sealed(r);
          answer = {
            'text': await _chat(_json(await _body(r, 512 * 1024, from)))
          };
        case 'POST /unpair':
          from = _sealed(r);
          await _body(r, 0, from);
          await remove(from.device);
          answer = {};
        default:
          throw const _Refused(404, 'unknown request');
      }
      await reply(200, answer);
    } on _Refused catch (e) {
      await reply(e.status, {'error': e.reason});
    } catch (e) {
      // Whisper or LM Studio failed; the phone shows why.
      await reply(502, {'error': '$e'});
    }
  }

  Future<void> _send(HttpRequest r, int status, Map<String, Object?> body,
      _Sealed? to) async {
    try {
      final bytes = utf8.encode(jsonEncode(body));
      if (to != null) {
        r.response.headers.set(sealHeader,
            answerSeal(to.device.key!, to.seal, status, '${sha256.convert(bytes)}'));
      }
      r.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..add(bytes);
      await r.response.close();
    } catch (_) {} // the phone has gone
  }

  /// dart:io reads an unread body to its end before it answers, however long
  /// or slow it is. For a stranger that ends early.
  Future<void> _skip(HttpRequest r) async {
    try {
      await _body(r, 64 * 1024).timeout(patience);
    } catch (_) {} // too long or too slow
  }

  static const _tooSlow = _Refused(408, 'too slow');

  Future<List<int>> _body(HttpRequest r, int max, [_Sealed? from]) async {
    if (r.contentLength > max) {
      // Paused, not cancelled: that would drop the connection unanswered.
      if (from == null) r.listen(null).pause();
      throw const _Refused(413, 'too large');
    }
    // Between two pieces, not in all: Wi-Fi may be slow with a long answer.
    final body = await readHashed(
        r.timeout(patience,
            onTimeout: (sink) => sink
              ..addError(_tooSlow)
              ..close()),
        max);
    if (body == null) throw const _Refused(413, 'too large');
    if (from != null && !sameSeal(body.hash, from.bodyHash)) {
      throw const _Refused(401, 'the request was changed on the way');
    }
    return body.bytes;
  }

  Map<String, dynamic> _json(List<int> body) {
    try {
      return jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
    } catch (_) {
      throw const _Refused(400, 'not understood');
    }
  }

  /// Decides by the headers alone, before any of the body is read.
  _Sealed _sealed(HttpRequest r) {
    String header(String name) => r.headers[name]?.join(',') ?? '';
    final id = header(deviceHeader), challenge = header(challengeHeader);
    final bodyHash = header(bodyHeader), seal = header(sealHeader);
    final device = devices.where((d) => d.id == id).firstOrNull;
    final key = device?.key;
    if (device == null ||
        key == null ||
        !sameSeal(seal,
            requestSeal(key, r.method, '${r.uri}', id, challenge, bodyHash)) ||
        !_useUp(challenge)) {
      throw const _Refused(401, 'not paired');
    }
    return _Sealed(device, seal, bodyHash);
  }

  String _challenge() {
    final c = '${_uptime().inMilliseconds}.${_challenges++}';
    return '$c.${hubSeal(_ownKey, ['challenge', c])}';
  }

  /// Whether [challenge] is ours, recent and new; it is not new afterwards.
  bool _useUp(String challenge) {
    final cut = challenge.lastIndexOf('.');
    if (cut < 0) return false;
    final c = challenge.substring(0, cut);
    if (!sameSeal(
        challenge.substring(cut + 1), hubSeal(_ownKey, ['challenge', c]))) {
      return false;
    }
    final oldest = _uptime().inMilliseconds - challengeLifetime.inMilliseconds;
    _used.removeWhere((_, given) => given <= oldest);
    final given = int.parse(c.substring(0, c.indexOf('.')));
    if (given <= oldest ||
        _used.length >= _maxUsed ||
        _used.containsKey(challenge)) {
      return false;
    }
    _used[challenge] = given;
    return true;
  }

  Map<String, Object?> _hello(Map<String, String> q) {
    final device = devices.where((d) => d.id == q['device']).firstOrNull;
    final nonce = q['nonce'] ?? '';
    final key = device?.key;
    final answer = {'v': hubVersion, 'id': _id, 'name': name};
    if (key == null || nonce.length < 16) return answer;
    final challenge = _challenge();
    return {
      ...answer,
      'challenge': challenge,
      // Not called "proof" as in version 1: an older phone that misses that
      // word asks to be paired again.
      'seal': helloSeal(key, _id, device!.id, nonce, challenge),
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
    if (j['v'] != hubVersion) {
      // Its key would travel with every request. This status makes an older
      // phone say "Make a new one on the Mac", where the reason is shown.
      _dropCode();
      outdatedPhone = true;
      notifyListeners();
      throw const _Refused(410, 'no code');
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
          key, _now()),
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

/// A request whose seal was right.
class _Sealed {
  final HubDevice device;
  final String seal, bodyHash;
  const _Sealed(this.device, this.seal, this.bodyHash);
}

class _Refused implements Exception {
  final int status;
  final String reason;
  const _Refused(this.status, this.reason);
}
