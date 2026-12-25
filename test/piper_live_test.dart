import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rada/services/piper_voice.dart';

/// Speaks for real. Needs RADA_PIPER_MODEL (the downloaded .onnx) and
/// RADA_SHERPA (the folder with sherpa's library); skipped without them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final model = Platform.environment['RADA_PIPER_MODEL'];
  final library = Platform.environment['RADA_SHERPA'];

  test('installs the voice and speaks with all four speakers', () async {
    final dir = await Directory.systemTemp.createTemp('rada_voice');
    addTearDown(() => dir.delete(recursive: true));
    final voice = PiperVoice(
        () async => dir,
        () => MockClient.streaming((_, __) async =>
            http.StreamedResponse(File(model!).openRead(), 200)));
    expect(await voice.installed(), isFalse);
    var part = 0.0;
    await voice.install(onProgress: (p) => part = p);
    expect(part, greaterThan(.99));
    expect(await voice.installed(), isTrue);

    final tts = PiperTts(voice: voice, library: library);
    addTearDown(tts.close);
    final clock = Stopwatch()..start();
    final files = await Future.wait([
      for (final v in ['mari', 'vesta', 'albert', 'kalev'])
        tts.synthesize('Tere! Kas teil on homme kell pool kuus vaba aega?',
            voice: v)
    ]);
    printOnFailure('${clock.elapsedMilliseconds} ms');
    expect(files.toSet(), hasLength(4));
    final keep = Platform.environment['RADA_KEEP'];
    for (final (i, f) in files.indexed) {
      final size = await File(f).length();
      // Two to six seconds of 16-bit sound at 22 050 Hz.
      expect(size, inInclusiveRange(88200, 264600));
      if (keep != null) await File(f).copy('$keep/voice$i.wav');
    }
    // Again, from the cache; and after the model has been let go.
    tts.close();
    expect(await tts.synthesize('Aitäh!'), endsWith('.wav'));
    // ignore: avoid_print
    print('four sentences in ${clock.elapsedMilliseconds} ms');
  }, skip: model == null || library == null);

  test('sentences are told apart, dates are not', () {
    expect(PiperTts.sentences('Tere! Eksam on 7. märtsil. Kas sa tuled?'),
        ['Tere!', 'Eksam on 7. märtsil.', 'Kas sa tuled?']);
    expect(PiperTts.sentences('Kell 9.30 algab, nt. kursus…\nJah'),
        ['Kell 9.30 algab, nt. kursus…', 'Jah']);
  });

  test('a damaged download is refused and leaves nothing behind', () async {
    final dir = await Directory.systemTemp.createTemp('rada_voice');
    addTearDown(() => dir.delete(recursive: true));
    final voice = PiperVoice(() async => dir,
        () => MockClient((_) async => http.Response('not a voice', 200)));
    await expectLater(voice.install(), throwsException);
    expect(await voice.installed(), isFalse);
    expect(File('${dir.path}/piper_et_1/voice.part').existsSync(), isFalse);
  });
}
