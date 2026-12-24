import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:rada/data/db.dart';
import 'package:rada/data/repo.dart';
import 'package:rada/domain/hub.dart';
import 'package:rada/features/speech/hub_client.dart';
import 'package:rada/features/speech/hub_server.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/services/llm_service.dart';

import 'support/fake_brain.dart';

final _loopback = InternetAddress.loopbackIPv4;

Matcher _trouble(HubTrouble t) => throwsA(
    isA<HubException>().having((e) => e.trouble, 'trouble', t));

void main() {
  late Repo repo;
  late FakeBrain brain;
  late HubServer mac;
  late DateTime now;
  late File audio;

  HubServer server(Repo r, [int port = 0]) => HubServer(r, () async => brain,
      port: port, bind: _loopback, now: () => now);

  setUp(() async {
    final db = RadaDb(NativeDatabase.memory());
    repo = Repo(db);
    brain = FakeBrain();
    now = DateTime(2026, 12, 24, 12);
    mac = server(repo);
    final dir = await Directory.systemTemp.createTemp('hub-test');
    audio = File('${dir.path}/a.wav')..writeAsBytesSync([1, 2, 3, 250]);
    addTearDown(() async {
      await mac.stop();
      await db.close();
      await dir.delete(recursive: true);
    });
  });

  Future<HubLink> pair({String? code, String device = 'phone-0123456789ab'}) =>
      pairWithHub(
          host: '127.0.0.1',
          port: mac.port,
          code: code ?? mac.code!,
          device: device,
          deviceName: 'Test phone');

  String wrong() => mac.code == '000000' ? '000001' : '000000';

  Uri url(String path) => Uri.parse('http://127.0.0.1:${mac.port}$path');

  Future<List<FoundHub>> nobody() async => const [];

  test('is off until it is switched on, and stays on after a restart',
      () async {
    await mac.restore();
    expect(mac.running, isFalse);
    await mac.setOn(true);
    final link = await pair();
    await mac.stop();

    final again = server(repo, link.port);
    addTearDown(again.stop);
    await again.restore();
    expect(again.running, isTrue);
    expect(again.code, isNull); // no open door after a relaunch
    expect(await HubClient(link, discover: nobody).status(),
        (stt: true, llm: true));
    await again.setOn(false);
    expect(again.running, isFalse);
  });

  test('speech and chat go through, and the sound is deleted', () async {
    await mac.setOn(true);
    final phone = HubClient(await pair());
    expect(await phone.transcribe(audio.path), 'Tere, õpetaja!');
    expect(brain.heard.single, [1, 2, 3, 250]);
    expect(File(brain.paths.single).parent.existsSync(), isFalse);
    expect(await phone.chat('sõber', const [ChatMsg('user', 'Tšau, äkki?')]),
        'Väga hea, sõber');
    expect(brain.lastChat.single.content, 'Tšau, äkki?');
  });

  test('the Mac keeps no key, only its hash', () async {
    await mac.setOn(true);
    final link = await pair();
    final stored = (await repo.getSetting('hub_devices'))!;
    expect(stored, isNot(contains(link.key)));
    expect(stored, contains(keyHash(link.key)));
  });

  test('a code works once, for ten minutes, with five tries', () async {
    await mac.setOn(true);
    final used = mac.code!;
    await pair();
    await expectLater(pair(code: used), _trouble(HubTrouble.noCode));

    mac.newCode();
    final old = mac.code!;
    now = now.add(codeLifetime);
    await expectLater(pair(code: old), _trouble(HubTrouble.noCode));

    mac.newCode();
    final right = mac.code!;
    for (var i = 0; i < 4; i++) {
      await expectLater(pair(code: wrong()), _trouble(HubTrouble.wrongCode));
    }
    await expectLater(pair(code: wrong()), _trouble(HubTrouble.noCode));
    await expectLater(pair(code: right), _trouble(HubTrouble.noCode));
    expect(mac.devices, hasLength(1));
  });

  test('strangers and web pages get nothing', () async {
    await mac.setOn(true);
    await pair();
    for (final (method, path) in [
      ('GET', '/status'),
      ('POST', '/transcribe'),
      ('POST', '/chat'),
      ('POST', '/unpair'),
    ]) {
      for (final key in [null, 'guess', mac.devices.single.hash]) {
        final r = http.Request(method, url(path));
        if (key != null) r.headers['Authorization'] = 'Bearer $key';
        expect((await r.send()).statusCode, 401, reason: '$path $key');
      }
    }
    expect(brain.paths, isEmpty);
    expect(mac.devices, hasLength(1));

    mac.newCode();
    final page = await http.post(url('/pair'),
        headers: {'Origin': 'https://example.com'},
        body: jsonEncode(
            {'code': mac.code, 'device': 'x' * 20, 'name': 'web'}));
    expect(page.statusCode, 403);
    expect(mac.code, isNotNull); // and it cost no try
  });

  test('odd requests are refused without harm', () async {
    await mac.setOn(true);
    for (final body in ['', '[]', 'null', '{"code":1}', '{' * 5000]) {
      final r = await http.post(url('/pair'), body: body);
      expect(r.statusCode, isIn([400, 403, 413]), reason: body);
    }
    expect((await http.get(url('/etc/passwd'))).statusCode, 404);
    expect((await http.get(url('/hello'))).statusCode, 200);
  });

  test('removing on either side ends it', () async {
    await mac.setOn(true);
    final link = await pair();
    await mac.remove(mac.devices.single);
    await expectLater(HubClient(link, discover: nobody).status(),
        _trouble(HubTrouble.notPaired));

    mac.newCode();
    await HubClient(await pair()).unpair();
    expect(mac.devices, isEmpty);
  });

  test('pairing the same phone again replaces it', () async {
    await mac.setOn(true);
    await pair();
    mac.newCode();
    await pair();
    expect(mac.devices, hasLength(1));
    mac.newCode();
    await pair(device: 'another-phone-0123');
    expect(mac.devices, hasLength(2));
  });

  test('a new address is found again and remembered', () async {
    await mac.setOn(true);
    final link = await pair();
    HubLink? saved;
    final phone = HubClient(link.movedTo('127.0.0.1', 1),
        onMoved: (l) async => saved = l,
        discover: () async =>
            [FoundHub(link.id, 'Mac', '127.0.0.1', mac.port)]);
    expect(await phone.transcribe(audio.path), 'Tere, õpetaja!');
    expect(saved!.port, mac.port);
  });

  test('a restarted Mac is found in the middle of a session', () async {
    await mac.setOn(true);
    final link = await pair();
    var port = mac.port;
    final phone = HubClient(link,
        discover: () async => [FoundHub(link.id, 'Mac', '127.0.0.1', port)]);
    await phone.status();
    await mac.stop();
    mac = server(repo);
    await mac.restore();
    port = mac.port;
    expect((await phone.status()).stt, isTrue);
  });

  test('an impostor never receives the key', () async {
    await mac.setOn(true);
    final link = await pair();
    await mac.stop();
    final seen = <String>[];
    final fake = await HttpServer.bind(_loopback, 0);
    addTearDown(() => fake.close(force: true));
    fake.listen((r) async {
      seen.add('${r.uri.path} ${r.headers.value('authorization')}');
      r.response.write(jsonEncode(
          {'id': link.id, 'name': 'Mac', 'proof': 'f' * 64, 'text': 'x'}));
      await r.response.close();
    });
    final phone = HubClient(link.movedTo('127.0.0.1', fake.port),
        discover: () async =>
            [FoundHub(link.id, 'Mac', '127.0.0.1', fake.port)]);
    await expectLater(phone.transcribe(audio.path),
        _trouble(HubTrouble.unreachable));
    expect(seen, everyElement('/hello null'));
  });

  test('a Whisper failure is reported as that, not as a lost Mac', () async {
    await mac.setOn(true);
    final phone = HubClient(await pair());
    brain.fails = true;
    await expectLater(
        phone.transcribe(audio.path),
        throwsA(isA<HubException>()
            .having((e) => '$e', 'text', contains('whisper crashed'))));
    brain.fails = false;
    expect(await phone.transcribe(audio.path), isNotEmpty);
  });

  test('the broadcast finds the Mac by name', () async {
    // A fixed free port, as broadcast and connection share the number.
    final probe = await ServerSocket.bind(_loopback, 0);
    final port = probe.port;
    await probe.close();
    mac = server(repo, port);
    await mac.setOn(true);
    expect(mac.discoveryPort, port);
    final found = await discoverHubs(
        wait: const Duration(milliseconds: 300),
        port: port,
        targets: [_loopback]);
    expect(found.single.port, mac.port);
    expect(found.single.name, HubServer.name);
    expect(found.single.id, (await pair()).id);
  });

  test('settings: a paired phone uses the Mac unless told otherwise',
      () async {
    await mac.setOn(true);
    final link = await pair();
    await (await SpeechConfig.load(repo)).setHub(repo, link);
    final c = await SpeechConfig.load(repo);
    expect(c.hub!.link.encode(), link.encode());
    expect(c.stt, isA<HubStt>());
    expect(c.llm, isA<HubLlm>());
    expect(c.llm.backendLabel, 'local');
    brain.llm = false;
    expect(await c.sttReady(), isTrue);
    expect(await c.llmReady(), isFalse);

    c
      ..sttUrl = 'http://192.168.1.9:8090'
      ..anthropicKey = 'k';
    expect(c.stt, isNot(isA<HubStt>()));
    expect(c.llm.backendLabel, 'cloud');

    // The Mac itself must never forward to another hub or use Claude.
    await repo.setSetting('anthropic_key', 'k');
    final own = (await LocalBrain.load(repo)).config;
    expect(own.hub, isNull);
    expect(own.llm.backendLabel, 'local');

    await c.setHub(repo, null);
    expect((await SpeechConfig.load(repo)).hub, isNull);
  });

  test('addresses as people type them', () {
    expect(parseHubAddress(' 192.168.1.20 '),
        (host: '192.168.1.20', port: hubPort));
    expect(parseHubAddress('http://10.0.0.5:9000/'),
        (host: '10.0.0.5', port: 9000));
    for (final bad in ['', '192.168.1.20:99999', 'a b', '1.2.3.4/x']) {
      expect(parseHubAddress(bad), isNull, reason: bad);
    }
  });
}
