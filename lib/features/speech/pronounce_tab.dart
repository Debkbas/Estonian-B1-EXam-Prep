import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../data/repo.dart';
import '../../data/speaking_repo.dart';
import '../../domain/dates.dart';
import '../../domain/l10n.dart';
import '../../domain/speaking_drill.dart';
import '../../domain/study_clock.dart';
import '../../domain/words.dart';
import '../../services/tts_service.dart';
import '../../theme/tokens.dart';
import '../shared/study_watch.dart';
import '../shared/tap_text.dart';
import 'hub_client.dart';
import 'speech_config.dart';

/// The microphone, replaceable in tests.
class DrillRecorder {
  final _rec = AudioRecorder();
  Future<bool> allowed() => _rec.hasPermission();
  Future<void> start() async => _rec.start(speechRecording,
      path: '${(await getApplicationSupportDirectory()).path}/drill.wav');
  Future<String?> stop() => _rec.stop();
  Future<void> pause() => _rec.pause();
  Future<void> resume() => _rec.resume();
  void dispose() => _rec.dispose();
}

/// Read-aloud drill (spec §6.3) with the learner's own sentences: listen,
/// speak, see what was understood. What was not comes back.
class PronounceTab extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig config;
  final Speaker speaker;
  final SpeakingRepo? speaking;
  final DrillRecorder? recorder;
  final StudyClock? clock;

  const PronounceTab({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.config,
    required this.speaker,
    this.speaking,
    this.recorder,
    this.clock,
  });

  @override
  State<PronounceTab> createState() => _PronounceTabState();
}

class _PronounceTabState extends State<PronounceTab> {
  late final _rec = widget.recorder ?? DrillRecorder();
  late final _repo = widget.speaking ?? SpeakingRepo(widget.repo);

  /// Time in the drill, without the waiting; minutes already logged.
  late final _clock = widget.clock ?? StudyClock();
  int _logged = 0;
  static const _tab = 0;

  /// The wait is over, unless the learner has gone to another tab meanwhile.
  void _goOn() {
    if (StudyWatch.inFront(context, _tab)) _clock.touch();
  }

  List<SpeakItem> _items = const [];
  List<SpeakAttempt> _attempts = [];

  /// The first one is on screen.
  List<SpeakItem> _queue = [];
  int _due = 0;
  String? _focus;

  bool _recording = false;
  bool _busy = false;
  String? _heard;
  String? _mine;
  List<SpokenWord>? _words;
  String? _error;

  /// Its own queue: the exam tab may be preparing at the same time.
  late final _prep = VoicePrep(widget.speaker.tts);

  /// A hidden app must not go on listening.
  late final _life = AppLifecycleListener(onHide: () {
    if (_recording) _rec.pause().ignore();
  }, onShow: () {
    if (_recording) _rec.resume().ignore();
  });

  @override
  void initState() {
    super.initState();
    _life; // starts listening
    _load();
  }

  Future<void> _load() async {
    final items = await _repo.items();
    final attempts = await _repo.attempts();
    if (!mounted) return;
    setState(() {
      _items = items;
      _attempts = attempts;
      _fill();
    });
    _prepare();
  }

  void _fill() {
    final q = speakQueue(_items, _attempts, DateTime.now(), focus: _focus);
    _queue = q.queue;
    _due = q.due;
  }

  /// This sentence and the next one, so that Listen answers at once.
  void _prepare() => _prep.prepare([
        for (final i in _queue.take(2))
          (text: i.et, voice: widget.config.ttsVoice)
      ]);

  @override
  void dispose() {
    _life.dispose();
    _prep.cancel();
    _rec.dispose();
    super.dispose();
  }

  Future<void> _play(Future<void> Function() sound) async {
    setState(() => _error = null);
    try {
      await sound();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _clear() {
    _heard = null;
    _words = null;
    _mine = null;
    _error = null;
  }

  Future<void> _toggleRecord() async {
    if (!_recording) {
      try {
        if (!await _rec.allowed()) {
          if (!mounted) return;
          setState(() => _error = widget.l
              .t('Microphone permission denied', 'Mikrofoni luba puudub'));
          return;
        }
        await widget.speaker.stop();
        await _rec.start();
      } catch (e) {
        if (mounted) setState(() => _error = '$e');
        return;
      }
      if (!mounted) return;
      setState(() {
        _clear();
        _recording = true;
      });
      return;
    }
    final item = _queue.first;
    setState(() {
      _recording = false;
      _busy = true;
    });
    _clock.rest();
    try {
      final path = await _rec.stop();
      if (path == null) return;
      if (mounted) setState(() => _mine = path);
      final heard = (await widget.config.stt.transcribe(path)).trim();
      // Nothing recognised is a microphone problem, not an attempt.
      final attempt =
          SpeakAttempt(DateTime.now(), item, compareSpeech(item.et, heard));
      if (heard.isNotEmpty) {
        final minutes = (_clock.seconds / 60).round() - _logged;
        _logged += minutes;
        await _repo.save(attempt, minutes: minutes);
      }
      if (!mounted) return;
      setState(() {
        _heard = heard;
        if (heard.isEmpty) return;
        _words = attempt.words;
        _attempts.add(attempt);
      });
    } catch (e) {
      if (mounted) setState(() => _error = hubMessage(e, widget.l));
    } finally {
      if (mounted) {
        _goOn();
        setState(() => _busy = false);
      }
    }
  }

  void _next() {
    setState(() {
      final item = _queue.removeAt(0);
      final words = _words;
      if (words != null && _due > 0) _due--;
      if (words != null && words.any((w) => !w.ok)) {
        // Once more in a moment, while it is fresh.
        _queue.insert(_queue.length < 3 ? _queue.length : 3, item);
      } else {
        _queue.add(item);
      }
      _clear();
    });
    _prepare();
  }

  void _setFocus(String? sound) {
    setState(() {
      _focus = sound;
      _clear();
      _fill();
    });
    _prepare();
  }

  void _translate(SpeakItem item, String? word) => showTranslation(context,
      sentence: item.et,
      english: item.en,
      word: word,
      repo: widget.repo,
      tokens: widget.tokens,
      l: widget.l);

  String _source(SpeakSource s) => switch (s) {
        SpeakSource.mistake =>
          widget.l.t('From your mistakes', 'Sinu vigadest'),
        SpeakSource.mission =>
          widget.l.t('Mission phrase', 'Missiooni lause'),
        SpeakSource.listening =>
          widget.l.t('From a listening text', 'Kuulamistekstist'),
        SpeakSource.basics =>
          widget.l.t('Everyday sentence', 'Igapäevane lause'),
      };

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    return StudyWatch(clock: _clock, tab: _tab, child: _page(t, l));
  }

  Widget _page(RadaTokens t, L10n l) {
    final small = TextStyle(color: t.textSecondary, fontSize: 12);
    if (_queue.isEmpty) {
      return _items.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(l.t('No sentence has this sound yet.',
                  'Selle häälikuga lauset veel pole.')),
              _focusChip(l),
            ]);
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_focus != null) _focusChip(l),
            _card(_queue.first, t, l, small),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child:
                    Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            _soundsCard(t, l, small),
            const SizedBox(height: 8),
            Text(
                l.t(
                    'Needs Whisper (see speech settings). It shows whether a good Estonian recogniser understands you. It can mishear, and it is not a teacher.',
                    'Vajab Whisperit (vt kõne seadeid). See näitab, kas hea eesti keele tuvastus sind mõistab. Ta võib valesti kuulda ega asenda õpetajat.'),
                style: small),
          ],
        ),
      ),
    );
  }

  Widget _focusChip(L10n l) => Align(
        alignment: Alignment.centerLeft,
        child: InputChip(
          label: Text(l.t('Only “$_focus”', 'Ainult „$_focus“')),
          // Another sentence now would be compared with this recording.
          onDeleted: _recording || _busy ? null : () => _setFocus(null),
        ),
      );

  Widget _card(SpeakItem item, RadaTokens t, L10n l, TextStyle small) {
    final words = _words;
    var at = 0;
    final shown = [
      for (final w in item.et.split(RegExp(r'\s+')))
        () {
          final from = at;
          at += speechTokens(w).length;
          return (
            text: w,
            ok: words == null || words.sublist(from, at).every((x) => x.ok)
          );
        }()
    ];
    final missed = [
      for (final w in words ?? const <SpokenWord>[])
        if (!w.ok) w
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(spacing: 12, children: [
              Text(_source(item.source), style: small.copyWith(color: t.accent)),
              if (_due > 0)
                Text(l.t('$_due to repeat', 'korrata: $_due'), style: small),
            ]),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final w in shown)
                  GestureDetector(
                    onTap: () => _translate(
                        item,
                        wordAt(
                            w.text,
                            w.text.indexOf(
                                RegExp(r'[\p{L}\d]', unicode: true)))),
                    child: Text(
                      w.text,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: words == null
                            ? t.textPrimary
                            : (w.ok ? t.success : t.warning),
                        // Not by colour alone.
                        decoration: w.ok ? null : TextDecoration.underline,
                        decorationColor: t.warning,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
                item.en ??
                    l.t('Tap a word to translate', 'Tõlkimiseks puuduta sõna'),
                style: TextStyle(color: t.textSecondary)),
            if (!item.verified)
              Text(
                  l.t('This correction was automatic and may be wrong.',
                      'See parandus on automaatne ja võib olla vale.'),
                  style: small.copyWith(color: t.warning)),
            const SizedBox(height: 12),
            Row(children: [
              IconButton.outlined(
                tooltip: l.t('Listen', 'Kuula'),
                icon: const Icon(Icons.volume_up_outlined),
                onPressed: _recording
                    ? null
                    : () => _play(() => widget.speaker
                        .speak(item.et, voice: widget.config.ttsVoice)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  icon: Icon(_recording ? Icons.stop : Icons.mic),
                  label: Text(_recording
                      ? l.short('Stop', 'Stopp')
                      : l.short('Speak', 'Räägi')),
                  style: _recording
                      ? FilledButton.styleFrom(backgroundColor: Colors.red)
                      : null,
                  onPressed: _busy ? null : _toggleRecord,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: l.t('Hear yourself', 'Kuula end'),
                icon: const Icon(Icons.replay),
                onPressed: _mine == null || _recording
                    ? null
                    : () => _play(() => widget.speaker.playFile(_mine!)),
              ),
            ]),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                  onPressed: _busy || _recording ? null : _next,
                  child: Text(l.short('Next', 'Järgmine'))),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (_heard != null) ...[
              const Divider(height: 16),
              if (_heard!.isEmpty)
                Text(l.t('Nothing was recognised. Try again, closer to the microphone.',
                    'Midagi ei tuvastatud. Proovi uuesti, mikrofonile lähemal.'))
              else if (missed.isEmpty)
                Row(children: [
                  Icon(Icons.check_circle, color: t.success, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(l.t('Every word was understood',
                          'Iga sõna oli arusaadav'))),
                ])
              else ...[
                Text(l.t('Heard instead', 'Kuuldi hoopis'), style: small),
                for (final w in missed)
                  Text('${w.word} → '
                      '${w.heard ?? l.one('(nothing)', '(mitte midagi)')}'),
                const SizedBox(height: 4),
                Text(l.t('This sentence will come back.', 'See lause tuleb tagasi.'),
                    style: small),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _soundsCard(RadaTokens t, L10n l, TextStyle small) {
    final since = addDays(DateTime.now(), -60);
    final sounds = misheardSounds(_attempts.where((a) => a.at.isAfter(since)))
        .take(5)
        .toList();
    if (sounds.isEmpty) return const SizedBox();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('Often misheard', 'Sageli valesti kuuldud'),
                style: Theme.of(context).textTheme.titleMedium),
            Text(
                l.t('What the recogniser wrote, last 60 days',
                    'Mida tuvastus kirjutas, viimased 60 päeva'),
                style: small),
            for (final s in sounds)
              Row(children: [
                SizedBox(
                    width: 72,
                    child: Text('${s.sound} → ${s.heard}',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: t.textPrimary))),
                Expanded(
                  child: Text(
                      '${l.one('in ${s.times} of ${s.of} words', '${s.times}/${s.of} sõnas')}\n${s.words.join(', ')}',
                      style: small),
                ),
                TextButton(
                    onPressed: _recording || _busy || _focus == s.sound
                        ? null
                        : () => _setFocus(s.sound),
                    child: Text(l.short('Practise', 'Harjuta'))),
              ]),
          ],
        ),
      ),
    );
  }
}
