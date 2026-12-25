import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/hub.dart';
import 'package:rada/domain/l10n.dart';
import 'package:rada/features/speech/hub_client.dart';
import 'package:rada/features/speech/hub_server.dart';
import 'package:rada/services/llm_service.dart';

import 'support/fake_brain.dart';

/// What somebody on the same network can see, keep, repeat and change.

final _loopback = InternetAddress.loopbackIPv4;
const _device = 'phone-0123456789ab';

Matcher _trouble(HubTrouble t) => throwsA(
    isA<HubException>().having((e) => e.trouble, 'trouble', t));

/// Sits between phone and Mac and may change what passes.
class _Wire {
  final ServerSocket _server;
  final List<String> up = [], down = [];
  String Function(String) changeUp = (s) => s, changeDown = (s) => s;
  _Wire._(this._server);

  int get port => _server.port;

  static Future<_Wire> to(int Function() macPort) async {
    final w = _Wire._(await ServerSocket.bind(_loopback, 0));
    w._server.listen((phone) async {
      final mac = await Socket.connect(_loopback, macPort());
      void pass(Socket from, Socket to, List<String> log,
          String Function(String) change) {
        from.listen((d) {
          final s = latin1.decode(d);
          log.add(s);
          to.add(latin1.encode(change(s)));
        }, onDone: to.destroy, onError: (_) => to.destroy());
        to.done.ignore();
      }

      pass(phone, mac, w.up, (s) => w.changeUp(s));
      pass(mac, phone, w.down, (s) => w.changeDown(s));
    });
    addTearDown(w._server.close);
    return w;
  }
}

void main() {
  late Repo repo;
  late FakeBrain brain;
  late HubServer mac;
  late Duration uptime;
  late File audio;

  HubServer server({Duration patience = const Duration(seconds: 30)}) =>
      HubServer(repo, () async => brain,
          port: 0,
          bind: _loopback,
          uptime: () => uptime,
          patience: patience);

  setUp(() async {
    final db = RadaDb(NativeDatabase.memory());
    repo = Repo(db);
    brain = FakeBrain();
    uptime = Duration.zero;
    mac = server();
    final dir = await Directory.systemTemp.createTemp('hub-link-test');
    audio = File('${dir.path}/a.wav')..writeAsStringSync('RIFF-sound');
    addTearDown(() async {
      await mac.stop();
      await db.close();
      await dir.delete(recursive: true);
    });
  });

  Future<HubLink> pair() => pairWithHub(
      host: '127.0.0.1',
      port: mac.port,
      code: mac.code!,
      device: _device,
      deviceName: 'Test phone');

  Uri url(String path) => Uri.parse('http://127.0.0.1:${mac.port}$path');

  Future<List<FoundHub>> nobody() async => const [];

  HubClient phone(HubLink link, int port) =>
      HubClient(link.movedTo('127.0.0.1', port), discover: nobody);

  Future<String> challenge() async => jsonDecode((await http.get(
          url('/hello?device=$_device&nonce=${randomKey()}')))
      .body)['challenge'] as String;

  Map<String, String> sealed(HubLink link, String challenge,
      {String method = 'POST', String path = '/chat', String body = ''}) {
    final hash = '${sha256.convert(utf8.encode(body))}';
    return {
      deviceHeader: link.device,
      challengeHeader: challenge,
      bodyHeader: hash,
      sealHeader:
          requestSeal(link.key, method, path, link.device, challenge, hash),
    };
  }

  const chat = '{"system":"s","messages":[{"role":"user","content":"Tere"}]}';

  Future<String> raw(String request) async {
    final s = await Socket.connect(_loopback, mac.port);
    s.add(latin1.encode(request));
    try {
      return latin1.decode([
        await for (final d in s.timeout(const Duration(seconds: 5))) ...d
      ]);
    } finally {
      s.destroy();
    }
  }

  test('after pairing the key never travels again', () async {
    await mac.setOn(true);
    final link = await pair();
    final wire = await _Wire.to(() => mac.port);
    final p = phone(link, wire.port);
    await p.status();
    expect(await p.transcribe(audio.path), 'Tere, õpetaja!');
    await p.chat('sõber', const [ChatMsg('user', 'Tšau')]);
    await p.unpair();
    expect(mac.devices, isEmpty);
    final seen = [...wire.up, ...wire.down].join();
    expect(seen, contains('RIFF-sound')); // it is the whole traffic
    for (final secret in [
      link.key,
      base64.encode(utf8.encode(link.key)),
      '${sha256.convert(utf8.encode(link.key))}'
    ]) {
      expect(seen, isNot(contains(secret)));
    }
    expect(seen.toLowerCase(), isNot(contains('authorization')));
  });

  test('a recorded request does not work a second time', () async {
    await mac.setOn(true);
    final link = await pair();
    final wire = await _Wire.to(() => mac.port);
    await phone(link, wire.port).transcribe(audio.path);
    final all = wire.up.join();
    final again = all
        .substring(all.indexOf('POST /transcribe'))
        .replaceFirst('\r\n\r\n', '\r\nconnection: close\r\n\r\n');
    expect(await raw(again), startsWith('HTTP/1.1 401'));
    expect(brain.heard, hasLength(1));

    // Nor does it when the copies arrive all at once.
    final headers = sealed(link, await challenge(), body: chat);
    final codes = [
      for (final r in await Future.wait([
        for (var i = 0; i < 6; i++)
          http.post(url('/chat'), headers: headers, body: chat)
      ]))
        r.statusCode
    ];
    expect(codes.where((c) => c == 200), hasLength(1));
    expect(codes.where((c) => c == 401), hasLength(5));
  });

  test('a kept-back request expires, also when the Mac restarts', () async {
    await mac.setOn(true);
    final link = await pair();
    final late = sealed(link, await challenge(), body: chat);
    uptime += challengeLifetime;
    expect((await http.post(url('/chat'), headers: late, body: chat)).statusCode,
        401);
    final before = sealed(link, await challenge(), body: chat);
    await mac.stop();
    mac = server();
    await mac.restore();
    expect(
        (await http.post(url('/chat'), headers: before, body: chat)).statusCode,
        401);
    expect(await phone(link, mac.port).chat('s', const []), 'Väga hea, s');
    // A challenge that the Mac never gave out.
    for (final c in ['', 'x', '0.1', '0.1.${'f' * 64}', '9.9.9.9']) {
      expect(
          (await http.post(url('/chat'),
                  headers: sealed(link, c, body: chat), body: chat))
              .statusCode,
          401,
          reason: c);
    }
  });

  test('many requests at once each get their own answer', () async {
    await mac.setOn(true);
    final p = phone(await pair(), mac.port);
    expect(
        await Future.wait([for (var i = 0; i < 12; i++) p.chat('$i', const [])]),
        [for (var i = 0; i < 12; i++) 'Väga hea, $i']);
  });

  test('a changed request is refused', () async {
    await mac.setOn(true);
    final link = await pair();
    Future<int> send(String method, String path, String body,
        Map<String, String> headers) async {
      final r = http.Request(method, url(path))
        ..headers.addAll(headers)
        ..body = body;
      return (await r.send()).statusCode;
    }

    Future<Map<String, String>> good() async =>
        sealed(link, await challenge(), body: chat);
    final other = chat.replaceFirst('Tere', 'Tore');
    expect(await send('POST', '/chat', other, await good()), 401);
    expect(
        await send('POST', '/chat', other, {
          ...await good(),
          bodyHeader: '${sha256.convert(utf8.encode(other))}'
        }),
        401);
    expect(await send('POST', '/transcribe', chat, await good()), 401);
    expect(await send('POST', '/unpair', chat, await good()), 401);
    expect(await send('POST', '/chat?x=1', chat, await good()), 401);
    expect(await send('GET', '/status', '', await good()), 401);
    expect(
        await send('POST', '/chat', chat,
            {...await good(), challengeHeader: await challenge()}),
        401);
    expect(
        await send(
            'POST', '/chat', chat, {...await good(), deviceHeader: 'someone'}),
        401);
    for (final h in [deviceHeader, challengeHeader, bodyHeader, sealHeader]) {
      expect(await send('POST', '/chat', chat, (await good())..remove(h)), 401,
          reason: h);
    }
    expect(brain.lastChat, isEmpty);
    expect(brain.paths, isEmpty);
    expect(mac.devices, hasLength(1));
    expect(await send('POST', '/chat', chat, await good()), 200);
  });

  test('sound changed on the way is not written down', () async {
    await mac.setOn(true);
    final link = await pair();
    final wire = await _Wire.to(() => mac.port);
    wire.changeUp = (s) => s.replaceAll('RIFF-sound', 'RIFF-noise');
    await expectLater(phone(link, wire.port).transcribe(audio.path),
        _trouble(HubTrouble.failed));
    expect(brain.paths, isEmpty);
  });

  test('passing on the proof of the real Mac gains nothing', () async {
    await mac.setOn(true);
    final link = await pair();
    final taken = <Map<String, String>>[];
    final impostor = await HttpServer.bind(_loopback, 0);
    addTearDown(() => impostor.close(force: true));
    impostor.listen((r) async {
      if (r.uri.path == '/hello') {
        r.response.write((await http.get(url('${r.uri}'))).body);
      } else {
        final h = <String, String>{};
        r.headers.forEach((k, v) => h[k] = v.join(','));
        taken.add(h);
        r.response.write('{"text":"made up"}');
      }
      await r.response.close();
    });
    await expectLater(phone(link, impostor.port).transcribe(audio.path),
        _trouble(HubTrouble.unproven));
    expect('$taken', isNot(contains(link.key)));
    expect(taken, isNotEmpty);
    // What it holds opens nothing but the very request the phone made.
    for (final h in taken) {
      final r = await http.post(url('/chat'), body: chat, headers: {
        for (final k in [deviceHeader, challengeHeader, bodyHeader, sealHeader])
          k: h[k]!
      });
      expect(r.statusCode, 401);
    }
    expect(brain.lastChat, isEmpty);
  });

  test('a forged answer is not shown to the learner', () async {
    await mac.setOn(true);
    final link = await pair();
    final wire = await _Wire.to(() => mac.port);
    final p = phone(link, wire.port);

    wire.changeDown = (s) => s.replaceAll('Tere', 'Tore');
    await expectLater(
        p.transcribe(audio.path), _trouble(HubTrouble.unproven));
    // A failure turned into a success, and the other way round.
    brain.fails = true;
    wire.changeDown = (s) => s.replaceAll('502 Bad Gateway', '200 OK');
    await expectLater(
        p.transcribe(audio.path), _trouble(HubTrouble.unproven));
    brain.fails = false;

    // A true answer, but to an earlier question.
    wire.changeDown = (s) => s;
    wire.down.clear();
    await p.transcribe(audio.path);
    final all = wire.down.join();
    final old = all.substring(all.lastIndexOf('HTTP/1.1 200'));
    expect(old, contains('Tere'));
    wire.changeDown = (s) => s.contains('"text"') ? old : s;
    await expectLater(
        p.transcribe(audio.path), _trouble(HubTrouble.unproven));
    wire.changeDown = (s) => s;
    expect(await p.transcribe(audio.path), 'Tere, õpetaja!');
  });

  test('a false "not paired" does not end the pairing', () async {
    await mac.setOn(true);
    final link = await pair();
    final wire = await _Wire.to(() => mac.port);
    final p = phone(link, wire.port);
    wire.changeDown = (s) => s.contains('"stt"')
        ? 'HTTP/1.1 401 Unauthorized\r\ncontent-length: 2\r\n\r\n{}'
        : s;
    await expectLater(p.status(), _trouble(HubTrouble.unproven));
    expect(p.link.key, link.key);
    wire.changeDown = (s) => s;
    expect((await p.status()).stt, isTrue);
  });

  test('strangers are refused before their sound is read', () async {
    await mac.setOn(true);
    await pair();
    for (final path in ['/transcribe', '/chat', '/pair', '/nothing']) {
      final answer = await raw('POST $path HTTP/1.1\r\nhost: x\r\n'
          'content-length: 50000000\r\n\r\n');
      expect(answer, matches(r'^HTTP/1.1 4(01|04|13)'), reason: path);
    }
  });

  test('a silent caller is cut off, a slow phone is not', () async {
    mac = server(patience: const Duration(milliseconds: 400));
    await mac.setOn(true);
    final link = await pair();
    mac.newCode();
    final answer = await raw('POST /pair HTTP/1.1\r\nhost: x\r\n'
        'content-length: 100\r\n\r\n{');
    expect(answer, startsWith('HTTP/1.1 408'));
    expect(mac.code, isNotNull);
    for (final start in ['GET /hello', 'POST /chat']) {
      expect(
          await raw('$start HTTP/1.1\r\nhost: x\r\n'
              'content-length: 100\r\n\r\n{'),
          startsWith('HTTP/1.1 ${start == 'GET /hello' ? 200 : 401}'));
    }

    final headers = sealed(link, await challenge(), body: chat);
    final slow = await Socket.connect(_loopback, mac.port);
    addTearDown(slow.destroy);
    slow.setOption(SocketOption.tcpNoDelay, true);
    slow.write('POST /chat HTTP/1.1\r\nhost: x\r\nconnection: close\r\n'
        'content-length: ${chat.length}\r\n'
        '${[for (final h in headers.entries) '${h.key}: ${h.value}\r\n'].join()}\r\n');
    // Longer in all than the Mac's patience, but never silent for so long.
    for (var i = 0; i < chat.length; i += 12) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      slow.write(chat.substring(i, min(i + 12, chat.length)));
    }
    expect(await utf8.decodeStream(slow), startsWith('HTTP/1.1 200'));
  });

  group('versions up to 0.10.1', () {
    const oldKey = 'an-old-key';
    final oldHash = '${sha256.convert(utf8.encode(oldKey))}';

    Future<void> oldEntry() => repo.setSetting(
        'hub_devices',
        jsonEncode([
          {
            'id': _device,
            'name': 'Rada phone',
            'hash': oldHash,
            'paired_at': '2026-12-01T10:00:00.000',
          }
        ]));

    test('old phone, new Mac: its old pairing is over, and says so', () async {
      await oldEntry();
      await mac.setOn(true);
      expect(mac.devices.single.key, isNull);
      final hello = await http
          .get(url('/hello?device=$_device&nonce=${randomKey()}'));
      // No proof is what makes it say "Pair again in Speech settings".
      expect(jsonDecode(hello.body)['id'], isNotEmpty);
      expect(jsonDecode(hello.body)['proof'], isNull);
      for (final key in [oldKey, oldHash]) {
        final r = await http
            .get(url('/status'), headers: {'Authorization': 'Bearer $key'});
        expect(r.statusCode, 401);
      }
    });

    test('old phone, new Mac: pairing sends no key, the Mac explains',
        () async {
      await mac.setOn(true);
      Future<http.Response> ask(String code) => http.post(url('/pair'),
          body: jsonEncode({'code': code, 'device': _device, 'name': 'x'}));
      expect((await ask('nope')).statusCode, 403);
      expect(mac.outdatedPhone, isFalse); // strangers cannot raise it
      final r = await ask(mac.code!);
      expect(r.statusCode, 410); // "Make a new one on the Mac"
      expect(r.body, isNot(contains('key')));
      expect(mac.devices, isEmpty);
      expect(mac.code, isNull);
      expect(mac.outdatedPhone, isTrue);
      mac.newCode();
      expect(mac.outdatedPhone, isFalse);
    });

    test('new phone, old pairing: nothing is sent, and it says so', () async {
      var called = 0;
      final old = await HttpServer.bind(_loopback, 0);
      addTearDown(() => old.close(force: true));
      old.listen((r) {
        called++;
        r.response.close();
      });
      final link = HubLink.decode(jsonEncode({
        'id': 'm',
        'name': 'Mac',
        'host': '127.0.0.1',
        'port': old.port,
        'device': _device,
        'key': oldKey,
      }))!;
      await expectLater(HubClient(link, discover: nobody).status(),
          _trouble(HubTrouble.oldPairing));
      expect(called, 0);
    });

    test('new phone, old Mac: no code is spent, and it says so', () async {
      final paths = <String>[];
      final old = await HttpServer.bind(_loopback, 0);
      addTearDown(() => old.close(force: true));
      old.listen((r) {
        paths.add(r.uri.path);
        r.response
          ..write('{"id":"m","name":"Mac"}')
          ..close();
      });
      await expectLater(
          pairWithHub(
              host: '127.0.0.1',
              port: old.port,
              code: '123456',
              device: _device,
              deviceName: 'x'),
          _trouble(HubTrouble.oldMac));
      expect(paths, ['/hello']);
      await expectLater(
          HubClient(HubLink(
                  id: 'm',
                  name: 'Mac',
                  host: '127.0.0.1',
                  port: old.port,
                  device: _device,
                  key: 'k'))
              .status(),
          _trouble(HubTrouble.oldMac));
    });

    test('pairing again replaces the old entry', () async {
      await oldEntry();
      await mac.setOn(true);
      final link = await pair();
      expect(mac.devices.single.key, link.key);
      final stored = (await repo.getSetting('hub_devices'))!;
      expect(jsonDecode(stored), hasLength(1));
      expect(stored, isNot(contains(oldHash)));
      expect(HubLink.decode(link.encode())!.version, hubVersion);
      expect((await phone(link, mac.port).status()).stt, isTrue);

      // Once more: the key before this one is worthless.
      mac.newCode();
      final newer = await pair();
      expect(mac.devices, hasLength(1));
      expect((await phone(newer, mac.port).status()).stt, isTrue);
      await expectLater(
          phone(link, mac.port).status(), _trouble(HubTrouble.unreachable));
    });

    test('the new messages come in both languages', () {
      for (final t in [
        HubTrouble.oldPairing,
        HubTrouble.oldMac,
        HubTrouble.unproven
      ]) {
        final e = HubException(t);
        expect(hubMessage(e, const L10n('en')), '$e');
        expect(hubMessage(e, const L10n('et')), isNot('$e'));
        expect(hubMessage(e, const L10n('both')), startsWith('$e · '));
      }
      expect(hubMessage('else', const L10n('et')), 'else');
    });
  });
}
