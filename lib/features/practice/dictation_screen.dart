import 'package:material_ui/material_ui.dart';

import '../../data/dictation_repo.dart';
import '../../domain/dictation.dart';
import '../../domain/l10n.dart';
import '../../domain/study_clock.dart';
import '../../theme/tokens.dart';
import '../speech/speech_config.dart';
import '../speech/voice_panel.dart';
import 'type_drill.dart';

/// Rada says a word or a short sentence from the deck, the learner types it.
class DictationScreen extends StatefulWidget {
  final DictationRepo repo;
  final RadaTokens tokens;
  final L10n l;
  final Speaker? speaker;
  final StudyClock? clock;
  const DictationScreen(
      {super.key,
      required this.repo,
      required this.tokens,
      required this.l,
      this.speaker,
      this.clock});

  @override
  State<DictationScreen> createState() => _DictationScreenState();
}

class _DictationScreenState extends State<DictationScreen> {
  late final Speaker _speaker = widget.speaker ?? Speaker();
  late final StudyClock _clock = widget.clock ?? StudyClock();
  String? _voice;
  String? _text;

  /// Goes up with every sound asked for, so that an older one stays quiet.
  int _run = 0;
  bool _loading = false, _heard = false, _failed = false, _meaning = false;

  @override
  void dispose() {
    _run++;
    if (widget.speaker == null) {
      _speaker.dispose();
    } else {
      _speaker.prep.cancel();
      _speaker.stop().ignore();
    }
    super.dispose();
  }

  Future<void> _show(DictationItem item, List<DictationItem> next) async {
    _run++; // whatever is still being fetched belongs to the last item
    _speaker.stop().ignore();
    setState(() {
      _text = item.text;
      _heard = _failed = _meaning = false;
    });
    await _play();
    if (!mounted || _text != item.text || _failed) return;
    _speaker.prep.prepare([
      for (final x in next.skip(1).take(3)) (text: x.text, voice: _voice!)
    ]).ignore();
  }

  Future<void> _play({bool slow = false}) async {
    final run = ++_run, text = _text!;
    _clock.touch(sound: true);
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final voice = _voice ??=
          await widget.repo.repo.getSetting('tts_voice') ?? 'mari';
      final path = await _speaker.tts
          .synthesize(text, voice: voice, speed: slow ? .75 : 1);
      if (!mounted || run != _run) return;
      setState(() {
        _loading = false;
        _heard = true;
      });
      await _speaker.playFile(path);
    } catch (_) {
      if (!mounted || run != _run) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    return TypeDrill<DictationItem>(
      repo: widget.repo.repo,
      tokens: t,
      l: l,
      clock: _clock,
      title: l.one('Type what you hear', 'Etteütlus'),
      emptyDetail: l.t('Words come here once you have met them in your deck.',
          'Siia tulevad sõnad, mida oled juba kaartidega õppinud.'),
      logged: 'dictation',
      load: widget.repo.today,
      right: (x, typed) => checkDictation(x.text, typed).right,
      save: widget.repo.answer,
      onShow: _show,
      ready: _heard,
      canSkip: _failed,
      question: (x, checked) => [
        VoicePanel(tokens: t, l: l, onlyIfMissing: true),
        const SizedBox(height: 8),
        Text(
            x.sentence
                ? l.t('Write the sentence', 'Kirjuta lause')
                : l.t('Write the word', 'Kirjuta sõna'),
            style: small),
        const SizedBox(height: 8),
        Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.volume_up),
                label: Text(l.short('Listen', 'Kuula')),
                onPressed: _loading ? null : _play,
              ),
              OutlinedButton(
                onPressed: _loading ? null : () => _play(slow: true),
                child: Text(l.short('Slower', 'Aeglasemalt')),
              ),
              if (!_meaning && !checked)
                TextButton(
                  onPressed: () => setState(() => _meaning = true),
                  child: Text(l.t('Show the meaning', 'Näita tähendust')),
                ),
            ]),
        if (_loading)
          const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator()),
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                l.t('No sound: the voice did not answer. Try again, or get the offline voice.',
                    'Heli puudub. Proovi uuesti või lae hääl alla.'),
                style: TextStyle(color: t.warning, fontSize: 13)),
          ),
        if (_meaning && !checked)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(x.english, style: TextStyle(color: t.textPrimary)),
          ),
      ],
      answer: (x, typed, ok) {
        final result = checkDictation(x.text, typed);
        return [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Icon(ok ? Icons.check_circle : Icons.cancel,
                  semanticLabel:
                      ok ? l.one('right', 'õige') : l.one('wrong', 'vale'),
                  color: ok ? t.success : t.warning),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                  TextSpan(children: [
                    if (ok)
                      TextSpan(text: x.text)
                    else
                      for (final p in result.pieces)
                        TextSpan(
                            text: p.text,
                            style: p.ok
                                ? null
                                : TextStyle(
                                    color: t.warning,
                                    fontWeight: FontWeight.w700,
                                    decoration: TextDecoration.underline)),
                  ]),
                  semanticsLabel: x.text,
                  style: TextStyle(fontSize: 21, color: t.textPrimary)),
            ),
          ]),
          if (!ok && typed.isNotEmpty)
            Text(l.t('You wrote: $typed', 'Sina kirjutasid: $typed'),
                style: small),
          if (!ok && result.tip(l) != null) ...[
            const SizedBox(height: 8),
            Text(result.tip(l)!, style: TextStyle(color: t.accent)),
          ],
          const SizedBox(height: 8),
          Text(x.english, style: TextStyle(color: t.textSecondary)),
        ];
      },
    );
  }
}
