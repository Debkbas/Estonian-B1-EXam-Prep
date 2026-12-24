import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/hub.dart';
import '../../services/llm_service.dart';
import '../../services/stt_service.dart';

enum HubTrouble { unreachable, notPaired, wrongCode, noCode, failed }

class HubException implements Exception {
  final HubTrouble trouble;
  final String detail;
  const HubException(this.trouble, [this.detail = '']);

  @override
  String toString() => switch (trouble) {
        HubTrouble.unreachable =>
          'Your Mac cannot be reached. Is it awake with Rada open, and are you on the same Wi-Fi?',
        HubTrouble.notPaired =>
          'Your Mac no longer knows this phone. Pair again in Speech settings.',
        HubTrouble.wrongCode => 'That code is not right.',
        HubTrouble.noCode =>
          'The code is no longer valid. Make a new one on the Mac.',
        HubTrouble.failed => 'Your Mac reports: $detail',
      };
}

typedef Discover = Future<List<FoundHub>> Function();

/// Asks the local network which Macs offer speech.
Future<List<FoundHub>> discoverHubs({
  Duration wait = const Duration(seconds: 3),
  int port = hubPort,
  List<InternetAddress>? targets,
}) async {
  final found = <String, FoundHub>{};
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.broadcastEnabled = true;
  socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final d = socket.receive();
    if (d == null) return;
    try {
      final j = jsonDecode(utf8.decode(d.data)) as Map<String, dynamic>;
      final id = j['id'] as String;
      found[id] =
          FoundHub(id, j['name'] as String, d.address.address, j['port'] as int);
    } catch (_) {} // something else on the network
  }, onError: (_) {});
  try {
    final to = targets ?? await _broadcastTargets();
    // Wi-Fi drops broadcasts easily, so ask three times.
    for (var i = 0; i < 3; i++) {
      for (final t in to) {
        try {
          socket.send(utf8.encode(hubQuestion), t, port);
        } catch (_) {} // no route on this interface
      }
      await Future<void>.delayed(wait ~/ 3);
    }
  } finally {
    socket.close();
  }
  return found.values.toList();
}

Future<List<InternetAddress>> _broadcastTargets() async => [
      InternetAddress('255.255.255.255'),
      // Some phones only let the network's own broadcast address through.
      for (final i
          in await NetworkInterface.list(type: InternetAddressType.IPv4))
        for (final a in i.addresses)
          InternetAddress(
              '${a.address.substring(0, a.address.lastIndexOf('.'))}.255'),
    ];

/// Pairs with the Mac at [host] and returns the lasting connection.
Future<HubLink> pairWithHub({
  required String host,
  required int port,
  required String code,
  required String device,
  required String deviceName,
}) async {
  final http.Response r;
  try {
    r = await http
        .post(Uri.http('$host:$port', '/pair'),
            body: jsonEncode(
                {'code': code, 'device': device, 'name': deviceName}))
        .timeout(const Duration(seconds: 8));
  } catch (_) {
    throw const HubException(HubTrouble.unreachable);
  }
  switch (r.statusCode) {
    case 200:
      break;
    case 403:
      throw const HubException(HubTrouble.wrongCode);
    case 410:
      throw const HubException(HubTrouble.noCode);
    default:
      throw const HubException(HubTrouble.unreachable); // not a Rada Mac
  }
  final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  return HubLink(
      id: j['id'] as String,
      name: j['name'] as String,
      host: host,
      port: port,
      device: device,
      key: j['key'] as String);
}

/// The phone's connection to a paired Mac. Finds the Mac again by itself
/// when the router has given it a new address.
class HubClient {
  HubLink link;
  final Future<void> Function(HubLink)? onMoved;
  final Discover discover;

  HubClient(this.link, {this.onMoved, this.discover = discoverHubs});

  Future<({bool stt, bool llm})> status() async {
    final j = await _call('GET', '/status', null, const Duration(seconds: 10));
    return (stt: j['stt'] == true, llm: j['llm'] == true);
  }

  Future<String> transcribe(String path) async {
    final j = await _call('POST', '/transcribe',
        await File(path).readAsBytes(), const Duration(minutes: 3));
    return j['text'] as String;
  }

  Future<String> chat(String system, List<ChatMsg> messages) async {
    final j = await _call(
        'POST',
        '/chat',
        utf8.encode(jsonEncode({
          'system': system,
          'messages': [
            for (final m in messages) {'role': m.role, 'content': m.content}
          ],
        })),
        const Duration(minutes: 3));
    return j['text'] as String;
  }

  Future<void> unpair() async =>
      _call('POST', '/unpair', const [], const Duration(seconds: 5));

  Future<Map<String, dynamic>> _call(
      String method, String path, List<int>? body, Duration wait) async {
    for (var attempt = 0;; attempt++) {
      // Asked each time: a quick check now beats minutes of silence later.
      await _find();
      final http.Response r;
      try {
        final request = http.Request(
            method, Uri.http('${link.host}:${link.port}', path))
          ..headers['Authorization'] = 'Bearer ${link.key}';
        if (body != null) request.bodyBytes = body;
        // A sleeping Mac does not refuse, it just never answers.
        final sent = request.send().then(http.Response.fromStream);
        r = await sent.timeout(wait);
      } on TimeoutException {
        throw const HubException(HubTrouble.failed, 'it took too long');
      } catch (_) {
        // Moved or fell asleep in this very moment: look once more.
        if (attempt == 0) continue;
        throw const HubException(HubTrouble.unreachable);
      }
      if (r.statusCode == 401) throw const HubException(HubTrouble.notPaired);
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (r.statusCode != 200) {
        throw HubException(HubTrouble.failed, '${j['error']}');
      }
      return j;
    }
  }

  Future<void> _find() async {
    if (await _isMyMac(link.host, link.port)) return;
    List<FoundHub> found;
    try {
      found = await discover();
    } catch (_) {
      found = const [];
    }
    for (final f in found) {
      if (f.id == link.id && await _isMyMac(f.host, f.port)) {
        link = link.movedTo(f.host, f.port);
        await onMoved?.call(link);
        return;
      }
    }
    throw const HubException(HubTrouble.unreachable);
  }

  /// The key is only ever sent to a Mac that passes this.
  Future<bool> _isMyMac(String host, int port) async {
    final nonce = randomKey();
    final Map<String, dynamic> j;
    try {
      final r = await http
          .get(Uri.http('$host:$port', '/hello',
              {'device': link.device, 'nonce': nonce}))
          .timeout(const Duration(seconds: 3));
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      return false;
    }
    if (j['id'] != link.id) return false;
    if (j['proof'] == null) throw const HubException(HubTrouble.notPaired);
    return j['proof'] == hubProof(keyHash(link.key), nonce);
  }
}

class HubStt implements SttService {
  final HubClient hub;
  HubStt(this.hub);
  @override
  Future<String> transcribe(String audioFilePath) =>
      hub.transcribe(audioFilePath);
}

class HubLlm implements LlmService {
  final HubClient hub;
  HubLlm(this.hub);
  @override
  String get backendLabel => 'local';
  @override
  Future<String> chat(
          {required String system, required List<ChatMsg> messages}) =>
      hub.chat(system, messages);
}
