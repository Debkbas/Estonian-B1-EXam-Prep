import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../domain/hub.dart';
import '../../domain/l10n.dart';
import '../../services/llm_service.dart';
import '../../services/stt_service.dart';

enum HubTrouble {
  unreachable,
  notPaired,
  wrongCode,
  noCode,
  failed,
  oldPairing,
  oldMac,
  unproven
}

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
        HubTrouble.oldPairing =>
          'Rada now protects the link to your Mac better. Update Rada on the Mac too, then pair again in Speech settings.',
        HubTrouble.oldMac =>
          'Your Mac has an older Rada. Update Rada on the Mac, then pair again.',
        HubTrouble.unproven =>
          'Rada ignored an answer that did not come from your Mac. Try again on your own Wi-Fi.',
      };
}

/// What went wrong, for the learner.
String hubMessage(Object e, L10n l) {
  final et = switch (e is HubException ? e.trouble : null) {
    HubTrouble.oldPairing =>
      'Rada kaitseb ühendust Maciga nüüd paremini. Uuenda Rada ka Macis ja seo siis kõne seadetes uuesti.',
    HubTrouble.oldMac =>
      'Macis on vanem Rada. Uuenda Rada Macis ja seo siis uuesti.',
    HubTrouble.unproven =>
      'Rada jättis kõrvale vastuse, mis ei tulnud sinu Macist. Proovi uuesti oma koduvõrgus.',
    _ => null,
  };
  return et == null ? '$e' : l.t('$e', et);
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
    // An older Mac would use up the code for a key that is no use here.
    if ((await _hello(host, port))['v'] != hubVersion) {
      throw const HubException(HubTrouble.oldMac);
    }
    r = await http
        .post(Uri.http('$host:$port', '/pair'),
            body: jsonEncode({
              'v': hubVersion,
              'code': code,
              'device': device,
              'name': deviceName
            }))
        .timeout(const Duration(seconds: 8));
  } on HubException {
    rethrow;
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

Future<Map<String, dynamic>> _hello(String host, int port,
    [Map<String, String>? query]) async {
  final r = await http
      .get(Uri.http('$host:$port', '/hello', query))
      .timeout(const Duration(seconds: 3));
  final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  if (j['id'] is! String) throw const FormatException('not a Rada Mac');
  return j;
}

/// The phone's connection to a paired Mac. Finds the Mac again by itself
/// when the router has given it a new address.
class HubClient {
  HubLink link;
  final Future<void> Function(HubLink)? onMoved;
  final Discover discover;

  /// Answers are short texts.
  static const _maxAnswer = 4 * 1024 * 1024;

  HubClient(this.link, {this.onMoved, this.discover = discoverHubs});

  Future<({bool stt, bool llm})> status() async {
    final j =
        await _call('GET', '/status', const [], const Duration(seconds: 10));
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
      String method, String path, List<int> body, Duration wait) async {
    if (link.version != hubVersion) {
      throw const HubException(HubTrouble.oldPairing);
    }
    final bodyHash = (await readHashed(_pieces(body), body.length))!.hash;
    for (var attempt = 0;; attempt++) {
      // Asked each time: a quick check now beats minutes of silence later.
      final challenge = await _find();
      final seal = requestSeal(
          link.key, method, path, link.device, challenge, bodyHash);
      final int status;
      final String? sealed;
      final ({List<int> bytes, String hash})? answer;
      try {
        final request = http.Request(
            method, Uri.http('${link.host}:${link.port}', path))
          ..followRedirects = false
          ..headers.addAll({
            deviceHeader: link.device,
            challengeHeader: challenge,
            bodyHeader: bodyHash,
            sealHeader: seal,
          });
        if (body.isNotEmpty) request.bodyBytes = body;
        // A sleeping Mac does not refuse, it just never answers.
        (status, sealed, answer) = await request
            .send()
            .then((r) async => (
                  r.statusCode,
                  r.headers[sealHeader],
                  await readHashed(r.stream, _maxAnswer)
                ))
            .timeout(wait);
      } on TimeoutException {
        throw const HubException(HubTrouble.failed, 'it took too long');
      } catch (_) {
        // Moved or fell asleep in this very moment: look once more.
        if (attempt == 0) continue;
        throw const HubException(HubTrouble.unreachable);
      }
      if (answer == null ||
          sealed == null ||
          !sameSeal(sealed, answerSeal(link.key, seal, status, answer.hash))) {
        // The Mac restarted since its hello, or this is not the Mac. Either
        // way it says nothing about the pairing: the next hello will.
        if (attempt == 0) continue;
        throw const HubException(HubTrouble.unproven);
      }
      final j = jsonDecode(utf8.decode(answer.bytes)) as Map<String, dynamic>;
      if (status != 200) {
        throw HubException(HubTrouble.failed, '${j['error']}');
      }
      return j;
    }
  }

  static Stream<List<int>> _pieces(List<int> bytes) async* {
    const size = 64 * 1024;
    for (var i = 0; i < bytes.length; i += size) {
      yield bytes.sublist(i, min(i + size, bytes.length));
      await Future<void>.delayed(Duration.zero); // let the screen draw
    }
  }

  /// Finds the Mac and returns its challenge for the next request.
  Future<String> _find() async {
    final here = await _challengeFrom(link.host, link.port);
    if (here != null) return here;
    List<FoundHub> found;
    try {
      found = await discover();
    } catch (_) {
      found = const [];
    }
    for (final f in found) {
      if (f.id != link.id) continue;
      final challenge = await _challengeFrom(f.host, f.port);
      if (challenge == null) continue;
      link = link.movedTo(f.host, f.port);
      await onMoved?.call(link);
      return challenge;
    }
    throw const HubException(HubTrouble.unreachable);
  }

  /// Null if this is not my Mac. Speech only ever goes to one that passes.
  Future<String?> _challengeFrom(String host, int port) async {
    final nonce = randomKey();
    final Map<String, dynamic> j;
    try {
      j = await _hello(host, port, {'device': link.device, 'nonce': nonce});
    } catch (_) {
      return null;
    }
    if (j['id'] != link.id) return null;
    if (j['v'] != hubVersion) throw const HubException(HubTrouble.oldMac);
    final challenge = j['challenge'], seal = j['seal'];
    // Nobody can prove this one: a Mac that forgot the phone has no key. So
    // it is only ever shown, and the pairing stays until the learner acts.
    if (seal == null) throw const HubException(HubTrouble.notPaired);
    return challenge is String &&
            seal is String &&
            sameSeal(seal,
                helloSeal(link.key, link.id, link.device, nonce, challenge))
        ? challenge
        : null;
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
