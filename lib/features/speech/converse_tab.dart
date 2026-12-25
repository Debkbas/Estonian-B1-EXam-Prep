import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../data/mistake_repo.dart';
import '../../data/repo.dart';
import '../../data/vocab_repo.dart';
import '../../domain/corrections.dart';
import '../../domain/l10n.dart';
import '../../domain/study_clock.dart';
import '../../services/llm_service.dart';
import '../../theme/tokens.dart';
import '../shared/study_watch.dart';
import '../shared/tap_text.dart';
import 'correction_list.dart';
import 'hub_client.dart';
import 'speech_config.dart';

const tutorSystem = '''
You are an Estonian language tutor for a B1-exam candidate (English native).
Rules:
- Reply in simple, natural Estonian at A2–B1 level, 1-3 sentences, then keep
  the conversation going with a question.
- If the student's Estonian contains errors, append a line "---" and after it
  list corrections, one per line, exactly like this:
  original → corrected (short reason in English)
  If there were no errors, append "--- ✓".
- Stay on everyday exam topics: home, work, shopping, health, travel, plans.
''';

/// Conversation practice (spec §6.4): speak or type → tutor replies in
/// Estonian (spoken via TTS) + English corrections.
class ConverseTab extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig config;
  final Speaker speaker;

  /// A rehearsal brings its own role, first line and hint.
  final String system;
  final String opening;
  final String? hint;

  /// Where a mistake was made, for the mistake profile.
  final String source;

  /// Hears how many times the learner has spoken.
  final ValueChanged<int>? onReply;
  final StudyClock? clock;

  const ConverseTab({
    super.key,
    required this.repo,
    required this.tokens,
    required this.l,
    required this.config,
    required this.speaker,
    this.system = tutorSystem,
    this.opening = '',
    this.hint,
    this.source = 'talk',
    this.onReply,
    this.clock,
  });

  @override
  State<ConverseTab> createState() => _ConverseTabState();
}

class _ConverseTabState extends State<ConverseTab>
    with AutomaticKeepAliveClientMixin {
  // Switching tabs must not throw the conversation away.
  @override
  bool get wantKeepAlive => true;

  final _rec = AudioRecorder();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<ChatMsg> _history = [];

  /// Time in the conversation, without the waiting; minutes already logged.
  late final _clock = widget.clock ?? StudyClock();
  int _logged = 0;
  static const _tab = 1;

  /// The wait is over, unless the learner has gone to another tab meanwhile.
  void _goOn() {
    if (StudyWatch.inFront(context, _tab)) _clock.touch();
  }


  /// Answers of a local model, whose corrections are unverified even if the
  /// settings have changed since.
  final Set<ChatMsg> _unverified = {};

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
    if (widget.opening.isEmpty) return;
    _history.add(ChatMsg('assistant', widget.opening));
    _say(widget.opening);
  }

  /// The conversation goes on without a voice.
  Future<void> _say(String text) async {
    try {
      await widget.speaker.speak(text, voice: widget.config.ttsVoice);
    } catch (_) {}
  }

  bool _recording = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _life.dispose();
    _rec.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty) return;
    setState(() {
      _history.add(ChatMsg('user', text.trim()));
      _busy = true;
      _error = null;
      _input.clear();
    });
    _clock.rest();
    try {
      // B11: cap context to the last 20 turns
      final window = _history.length > 20
          ? _history.sublist(_history.length - 20)
          : List.of(_history);
      final llm = widget.config.llm;
      final reply = await llm.chat(
          // The Messages API wants the learner to speak first.
          system: window.first.role == 'user'
              ? widget.system
              : '${widget.system}\nYou have already said: '
                  '"${splitTutorReply(window.first.content).reply}"',
          messages: window.first.role == 'user' ? window : window.sublist(1));
      await MistakeRepo(widget.repo).collect(
          parseCorrections(splitTutorReply(reply).notes),
          source: widget.source,
          verified: llm.backendLabel == 'cloud');
      if (!mounted) return;
      setState(() {
        final msg = ChatMsg('assistant', reply);
        _history.add(msg);
        if (llm.backendLabel != 'cloud') _unverified.add(msg);
        _busy = false;
      });
      final minutes = (_clock.seconds / 60).round() - _logged;
      _logged += minutes;
      _goOn();
      await widget.repo.logActivity(minutes, 'speech',
          always: true,
          detail: {'mode': 'converse', 'backend': llm.backendLabel});
      widget.onReply?.call(_history.where((m) => m.role == 'user').length);
      // speak only the Estonian part (before ---)
      final spoken = splitTutorReply(reply).reply;
      if (spoken.isNotEmpty && mounted && !_recording) await _say(spoken);
    } catch (e) {
      if (!mounted) return;
      _goOn();
      setState(() {
        _busy = false;
        _error = hubMessage(e, widget.l);
      });
    }
    if (_scroll.hasClients) {
      _scroll.animateTo(_scroll.position.maxScrollExtent + 200,
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      final path = await _rec.stop();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _busy = true;
      });
      _clock.rest();
      if (path == null) {
        setState(() => _busy = false);
        return;
      }
      try {
        final transcript = await widget.config.stt.transcribe(path);
        if (!mounted) return;
        setState(() => _busy = false);
        transcript.isEmpty ? _goOn() : await _send(transcript);
      } catch (e) {
        if (!mounted) return;
        _goOn();
        setState(() {
          _busy = false;
          _error = 'STT: ${hubMessage(e, widget.l)}';
        });
      }
    } else {
      try {
        if (!await _rec.hasPermission()) {
          if (!mounted) return;
          setState(() => _error = widget.l
              .t('Microphone permission denied', 'Mikrofoni luba puudub'));
          return;
        }
        // The tutor's voice must not end up in the learner's answer.
        await widget.speaker.stop();
        final dir = await getApplicationSupportDirectory();
        await _rec.start(speechRecording,
            path: '${dir.path}/converse.wav');
      } catch (e) {
        if (mounted) setState(() => _error = '$e');
        return;
      }
      if (!mounted) return;
      setState(() {
        _recording = true;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = widget.tokens;
    final l = widget.l;
    return StudyWatch(clock: _clock, tab: _tab, child: _page(t, l));
  }

  Widget _page(RadaTokens t, L10n l) {
    final isCloud = widget.config.llm.backendLabel == 'cloud';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Icon(isCloud ? Icons.cloud_outlined : Icons.computer,
                  size: 14, color: t.textSecondary),
              const SizedBox(width: 4),
              Text(
                isCloud
                    ? 'Claude'
                    : l.t('local LLM — corrections unverified',
                        'kohalik LLM — parandused kontrollimata'),
                style: TextStyle(color: t.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.all(16),
            children: [
              if (_history.every((m) => m.role != 'user'))
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    widget.hint ?? l.t(
                        'Say tere and start a conversation — speak with the mic or type below. The tutor answers in Estonian and corrects you in English. Tap a word in the answer for its meaning.',
                        'Ütle tere ja alusta vestlust!'),
                    style: TextStyle(color: t.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final m in _history) _bubble(t, m),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: LinearProgressIndicator(),
                ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                IconButton.filled(
                  icon: Icon(_recording ? Icons.stop : Icons.mic),
                  style: _recording
                      ? IconButton.styleFrom(backgroundColor: Colors.red)
                      : null,
                  onPressed: _busy ? null : _toggleRecord,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _input,
                    onChanged: (_) => _goOn(),
                    decoration: InputDecoration(
                      hintText: l.t('…or type in Estonian', '…või kirjuta'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: _busy ? null : _send,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: _busy ? null : () => _send(_input.text),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _bubble(RadaTokens t, ChatMsg m) {
    final isUser = m.role == 'user';
    final (:reply, :notes) = isUser
        ? (reply: m.content, notes: '')
        : splitTutorReply(m.content);
    final corrections = parseCorrections(notes);
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 480),
        decoration: BoxDecoration(
          color: isUser ? t.accent.withValues(alpha: 0.15) : t.surfaceAlt,
          borderRadius: BorderRadius.circular(t.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isUser)
              Text(reply)
            else
              TapText(reply, repo: widget.repo, tokens: t, l: widget.l),
            if (corrections.isNotEmpty) ...[
              const Divider(),
              CorrectionList(
                corrections: corrections,
                vocab: VocabRepo(widget.repo),
                tokens: t,
                l: widget.l,
                verified: !_unverified.contains(m),
              ),
            ] else if (notes.isNotEmpty && notes != '✓') ...[
              const Divider(),
              Text(notes,
                  style: TextStyle(color: t.textSecondary, fontSize: 13)),
            ],
            if (notes == '✓')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Icon(Icons.check_circle, size: 16, color: t.success),
              ),
          ],
        ),
      ),
    );
  }
}
