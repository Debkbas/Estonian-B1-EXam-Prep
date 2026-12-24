/// The agreement between a phone and the Mac that does its speech work
/// (spec §6.2, "hub mode").
///
/// The phone finds the Mac by a broadcast on the local network and pairs once
/// with a 6-digit code. It then holds a random key; the Mac keeps only the
/// key's hash. Before the phone sends its key anywhere, the other side must
/// prove that it knows that hash, so another device cannot simply pose as the
/// Mac. Traffic itself is not encrypted: this is for a home network.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Same number for the broadcast (UDP) and the connection (TCP).
const hubPort = 8787;
const hubQuestion = 'RADA-HUB?1';

const codeLifetime = Duration(minutes: 10);
const codeAttempts = 5;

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

String keyHash(String key) => sha256.convert(utf8.encode(key)).toString();

/// What the Mac answers to a [nonce] to show it paired with this phone.
String hubProof(String hash, String nonce) =>
    Hmac(sha256, utf8.encode(hash)).convert(utf8.encode(nonce)).toString();

/// A Mac that answered the broadcast.
class FoundHub {
  final String id, name, host;
  final int port;
  const FoundHub(this.id, this.name, this.host, this.port);
}

/// The phone's side of a pairing.
class HubLink {
  final String id, name, host, device, key;
  final int port;
  const HubLink({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.device,
    required this.key,
  });

  HubLink movedTo(String host, int port) => HubLink(
      id: id, name: name, host: host, port: port, device: device, key: key);

  String encode() => jsonEncode({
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
    );
  }
}

/// The Mac's side of a pairing.
class HubDevice {
  final String id, name, hash;
  final DateTime pairedAt;
  const HubDevice(this.id, this.name, this.hash, this.pairedAt);

  Map<String, Object> toJson() => {
        'id': id,
        'name': name,
        'hash': hash,
        'paired_at': pairedAt.toIso8601String(),
      };

  static List<HubDevice> decodeList(String? s) => [
        if (s != null)
          for (final j in (jsonDecode(s) as List).cast<Map<String, dynamic>>())
            HubDevice(j['id'] as String, j['name'] as String,
                j['hash'] as String, DateTime.parse(j['paired_at'] as String)),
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
