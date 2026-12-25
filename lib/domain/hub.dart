/// The agreement between a phone and the Mac that does its speech work
/// (spec §6.2, "hub mode").
///
/// The phone finds the Mac by a broadcast on the local network and pairs once
/// with a 6-digit code. The Mac's answer to that code carries a random key,
/// readable for anyone listening in that moment; afterwards the key never
/// travels again. Instead both sides seal what they send with it (HMAC):
///
/// 1. `GET /hello` with a fresh nonce. The Mac answers with a challenge and
///    seals both, which shows the phone that it reached its own Mac.
/// 2. The phone seals method, path, device, that challenge and the hash of
///    the body. A challenge works once, for a minute on the Mac's own clock.
/// 3. The Mac seals status and body of its answer together with the seal of
///    the request, so an answer fits only the question it was given to.
///
/// Traffic itself is not encrypted: this is for a home network.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Same number for the broadcast (UDP) and the connection (TCP).
const hubPort = 8787;
const hubQuestion = 'RADA-HUB?1';

/// Up to 0.10.1 (version 1) the phone sent its key with every request.
const hubVersion = 2;

const deviceHeader = 'rada-device';
const challengeHeader = 'rada-challenge';
const bodyHeader = 'rada-body';
const sealHeader = 'rada-seal';

const codeLifetime = Duration(minutes: 10);
const codeAttempts = 5;

/// From the Mac's hello to the start of the request; sending the sound may
/// take longer.
const challengeLifetime = Duration(minutes: 1);

/// An exam answer is a few megabytes at most.
const maxAudioBytes = 60 * 1024 * 1024;

String randomKey([Random? random]) {
  final r = random ?? Random.secure();
  return [
    for (var i = 0; i < 32; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')
  ].join();
}

String randomCode([Random? random]) =>
    (random ?? Random.secure()).nextInt(1000000).toString().padLeft(6, '0');

/// As JSON, so that no two different lists of [parts] look the same.
String hubSeal(String key, List<Object> parts) => Hmac(sha256, utf8.encode(key))
    .convert(utf8.encode(jsonEncode([hubVersion, ...parts])))
    .toString();

String helloSeal(
        String key, String id, String device, String nonce, String challenge) =>
    hubSeal(key, ['hello', id, device, nonce, challenge]);

String requestSeal(String key, String method, String path, String device,
        String challenge, String bodyHash) =>
    hubSeal(key, ['request', method, path, device, challenge, bodyHash]);

String answerSeal(String key, String request, int status, String bodyHash) =>
    hubSeal(key, ['answer', request, status, bodyHash]);

/// Takes equally long wherever the difference is, so that a seal cannot be
/// guessed piece by piece.
bool sameSeal(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// All bytes and their hash, or null if there are more than [max]. Hashed as
/// they come, so that a long recording does not freeze the screen.
Future<({Uint8List bytes, String hash})?> readHashed(
    Stream<List<int>> from, int max) async {
  final out = BytesBuilder(copy: false);
  late final String hash;
  final hasher = sha256.startChunkedConversion(
      ChunkedConversionSink.withCallback((d) => hash = '${d.single}'));
  await for (final chunk in from) {
    if (out.length + chunk.length > max) return null;
    out.add(chunk);
    hasher.add(chunk);
  }
  hasher.close();
  return (bytes: out.takeBytes(), hash: hash);
}

/// A Mac that answered the broadcast.
class FoundHub {
  final String id, name, host;
  final int port;
  const FoundHub(this.id, this.name, this.host, this.port);
}

/// The phone's side of a pairing.
class HubLink {
  final String id, name, host, device, key;
  final int port, version;
  const HubLink({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.device,
    required this.key,
    this.version = hubVersion,
  });

  HubLink movedTo(String host, int port) => HubLink(
      id: id,
      name: name,
      host: host,
      port: port,
      device: device,
      key: key,
      version: version);

  String encode() => jsonEncode({
        'v': version,
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'device': device,
        'key': key,
      });

  static HubLink? decode(String? s) {
    if (s == null || s.isEmpty) return null;
    final j = jsonDecode(s) as Map<String, dynamic>;
    return HubLink(
      id: j['id'] as String,
      name: j['name'] as String,
      host: j['host'] as String,
      port: j['port'] as int,
      device: j['device'] as String,
      key: j['key'] as String,
      version: j['v'] as int? ?? 1,
    );
  }
}

/// The Mac's side of a pairing.
///
/// Checking a seal takes the key itself, not a hash of it. Whoever reads the
/// Mac's database can therefore act as this phone, or as the Mac towards it,
/// until the phone is removed or paired again.
class HubDevice {
  final String id, name;

  /// Null for a phone paired by 0.10.1 or older, which must pair again. The
  /// hash kept then could serve as a key without sending anything, but it is
  /// no secret: the key it came from crossed the network with every request.
  final String? key;
  final DateTime pairedAt;
  const HubDevice(this.id, this.name, this.key, this.pairedAt);

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'key': key,
        'paired_at': pairedAt.toIso8601String(),
      };

  static List<HubDevice> decodeList(String? s) => [
        if (s != null)
          for (final j in (jsonDecode(s) as List).cast<Map<String, dynamic>>())
            HubDevice(j['id'] as String, j['name'] as String,
                j['key'] as String?, DateTime.parse(j['paired_at'] as String)),
      ];
}

/// Accepts "192.168.1.20" and "192.168.1.20:8787"; null if it is neither.
({String host, int port})? parseHubAddress(String input) {
  final m = RegExp(r'^\s*(?:http://)?([A-Za-z0-9.\-]+)(?::(\d{1,5}))?/?\s*$')
      .firstMatch(input);
  if (m == null) return null;
  final port = int.parse(m.group(2) ?? '$hubPort');
  return port < 1 || port > 65535 ? null : (host: m.group(1)!, port: port);
}
