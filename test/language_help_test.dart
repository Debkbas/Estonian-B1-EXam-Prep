import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rada/domain/corrections.dart';
import 'package:rada/domain/grammar.dart';
import 'package:rada/domain/words.dart';
import 'package:rada/features/speech/speech_config.dart';
import 'package:rada/services/llm_service.dart';
import 'package:rada/services/tartu_nlp.dart';
import 'package:rada/services/tts_service.dart';

/// The real reply of api.tartunlp.ai to this text, 25 Dec 2026.
const learnerText =
    'Tere, Mari! 🙂 Ma lähen homme kool.\n\nMul on kaks koer ja ma armastan nende.';
const learnerReply =
    '{"corrections": [{"span": {"start": 29, "end": 34, "value": "kool."}, "replacements": [{"value": "kooli."}]}, {"span": {"start": 48, "end": 52, "value": "koer"}, "replacements": [{"value": "koera"}]}, {"span": {"start": 68, "end": 74, "value": "nende."}, "replacements": [{"value": "neid."}]}], "corrected_text": "x"}';

class SlowTts implements TtsService {
  final List<String> asked = [];
  int now = 0, most = 0;
  bool down = false;
  @override
  Future<String> synthesize(String text,
      {String voice = 'mari', double speed = 1}) async {
    asked.add(text);
    most = ++now > most ? now : most;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    now--;
    return down ? throw TtsException('down') : text;
  }
}

void main() {
  group('grammar', () {
    Map<String, dynamic> fix(int a, int b, String? v) => {
          'span': {'start': a, 'end': b},
          'replacements': [
            {'value': v}
          ]
        };

    test('whole sentences, and an emoji does not shift them', () async {
      final nlp = TartuNlp(() => MockClient((r) async {
            expect(jsonDecode(r.body),
                {'language': 'et', 'text': learnerText});
            return http.Response.bytes(utf8.encode(learnerReply), 200);
          }));
      expect(await nlp.grammar(learnerText), const [
        Correction('🙂 Ma lähen homme kool.', '🙂 Ma lähen homme kooli.',
            'kool. → kooli.'),
        Correction('Mul on kaks koer ja ma armastan nende.',
            'Mul on kaks koera ja ma armastan neid.',
            'koer → koera · nende. → neid.'),
      ]);
    });

    test('a word to leave out, and two sentences joined', () {
      const text = 'See on on hea. Ja ilus.';
      expect(correctionsFrom(text, parseFixes(text, [fix(7, 10, null)])),
          const [Correction('See on on hea.', 'See on hea.', 'on  → –')]);
      expect(
          correctionsFrom(text, parseFixes(text, [fix(10, 17, 'hea ja')]))
              .single
              .corrected,
          'See on on hea ja ilus.');
    });

    test('nonsense positions are ignored', () {
      expect(parseFixes('Tere', [fix(2, 99, 'x'), fix(3, 1, 'x')]), isEmpty);
      expect(parseFixes('Tere', [fix(0, 4, 'Tere!')]), hasLength(1));
    });

    test('a server error is an error, not "no mistakes"', () {
      final nlp = TartuNlp(() => MockClient((_) async => http.Response('', 503)));
      expect(nlp.grammar('Tere'), throwsException);
    });
  });

  test('a translation is fetched once', () async {
    var calls = 0;
    final nlp = TartuNlp(() => MockClient((_) async {
          calls++;
          return http.Response('{"result": "I am going. "}', 200);
        }));
    expect(await nlp.translate('Ma lähen (test).'), 'I am going.');
    expect(await nlp.translate('Ma lähen (test).'), 'I am going.');
    expect(calls, 1);
  });

  test('the word and the sentence under a finger', () {
    const text = 'Tere! Kell 15.30 lähen T-särgiga õue. Kas sa tuled?';
    expect(wordAt(text, 0), 'Tere');
    expect(wordAt(text, 4), isNull);
    expect(wordAt(text, text.indexOf('särgi')), 'T-särgiga');
    expect(wordAt(text, text.indexOf('õue')), 'õue');
    expect(wordAt(text, text.length), isNull);
    expect(sentenceAt(text, 2), 'Tere!');
    expect(sentenceAt(text, text.indexOf('lähen')),
        'Kell 15.30 lähen T-särgiga õue.');
    expect(sentenceAt(text, text.length - 1), 'Kas sa tuled?');
    expect(sentenceAt('Tere', 4), 'Tere');
  });

  group('Claude', () {
    test('the text after a thinking block', () {
      expect(
          claudeText({
            'content': [
              {'type': 'thinking', 'thinking': ''},
              {'type': 'text', 'text': 'Tere!'}
            ],
            'stop_reason': 'end_turn'
          }),
          'Tere!');
    });
    test('declined or empty is an error the learner sees', () {
      expect(() => claudeText({'content': [], 'stop_reason': 'refusal'}),
          throwsException);
      expect(() => claudeText({'content': [], 'stop_reason': 'max_tokens'}),
          throwsException);
    });
    test('an old saved default moves on, a chosen model stays', () {
      expect(currentClaude(null), 'claude-sonnet-5-6');
      expect(currentClaude('claude-sonnet-5-5'), 'claude-sonnet-5-6');
      expect(currentClaude('claude-haiku-5-5'), 'claude-haiku-5-5');
    });
  });

  group('voices ahead of time', () {
    List<VoiceLine> lines(int n) =>
        [for (var i = 0; i < n; i++) (text: '$i', voice: 'mari')];

    test('each once, two at a time, with progress', () async {
      final tts = SlowTts();
      final seen = <int>[];
      await VoicePrep(tts).prepare([...lines(6), ...lines(6)],
          onProgress: (ready, gaveUp) {
        expect(gaveUp, isFalse);
        seen.add(ready);
      });
      expect(tts.asked, hasLength(6));
      expect(tts.most, 2);
      expect(seen.last, 6);
    });

    test('stops asking when the service is down', () async {
      final tts = SlowTts()..down = true;
      bool? gaveUp;
      await VoicePrep(tts)
          .prepare(lines(20), onProgress: (_, down) => gaveUp = down);
      expect(gaveUp, isTrue);
      expect(tts.asked.length, lessThan(6));
    });

    test('a new list replaces the old one', () async {
      final tts = SlowTts();
      final prep = VoicePrep(tts);
      var old = 0;
      final first = prep.prepare(lines(20), onProgress: (_, __) => old++);
      await prep.prepare([(text: 'x', voice: 'mari')]);
      await first;
      expect(old, 0);
      expect(tts.asked, contains('x'));
      expect(tts.asked.length, lessThan(6));
    });
  });
}
