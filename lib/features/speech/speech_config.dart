import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';

import '../../data/repo.dart';
import '../../domain/hub.dart';
import '../../services/llm_service.dart';
import '../../services/piper_voice.dart';
import '../../services/stt_service.dart';
import '../../services/tts_service.dart';
import 'hub_client.dart';
import 'hub_server.dart';

/// Enough for speech, what Whisper expects, and small enough for Wi-Fi.
/// On Android even a notification sound interrupts a recording, and by default
/// it would then stay paused without a word.
const speechRecording = RecordConfig(
    encoder: AudioEncoder.wav,
    sampleRate: 16000,
    numChannels: 1,
    audioInterruption: AudioInterruptionMode.pauseResume);

/// Speech studio configuration (spec §6), persisted in settings_kv.
class SpeechConfig {
  String sttUrl;
  String llmMode; // 'local' | 'cloud'
  String lmstudioUrl;
  String lmstudioModel;
  String anthropicKey;
  String anthropicModel;
  String ttsVoice;

  /// The paired Mac, on a phone.
  HubClient? hub;

  SpeechConfig({
    required this.sttUrl,
    required this.llmMode,
    required this.lmstudioUrl,
    required this.lmstudioModel,
    required this.anthropicKey,
    required this.anthropicModel,
    required this.ttsVoice,
    this.hub,
  });

  static Future<SpeechConfig> load(Repo repo) async {
    final link = HubLink.decode(await repo.getSetting('hub_link'));
    return SpeechConfig(
        sttUrl: await repo.getSetting('stt_url') ?? 'http://127.0.0.1:8090',
        llmMode: await repo.getSetting('llm_mode') ?? 'cloud',
        lmstudioUrl: await repo.getSetting('lmstudio_url') ??
            'http://127.0.0.1:1234/v1',
        lmstudioModel:
            await repo.getSetting('lmstudio_model') ?? 'local-model',
        anthropicKey: await repo.getSetting('anthropic_key') ?? '',
        anthropicModel:
            currentClaude(await repo.getSetting('anthropic_model')),
        ttsVoice: await repo.getSetting('tts_voice') ?? 'mari',
        hub: link == null ? null : clientFor(repo, link),
      );
  }

  static HubClient clientFor(Repo repo, HubLink link) => HubClient(link,
      onMoved: (l) => repo.setSetting('hub_link', l.encode()));

  Future<void> setHub(Repo repo, HubLink? link) async {
    await repo.setSetting('hub_link', link?.encode() ?? '');
    hub = link == null ? null : clientFor(repo, link);
  }

  Future<void> save(Repo repo) async {
    await repo.setSetting('stt_url', sttUrl);
    await repo.setSetting('llm_mode', llmMode);
    await repo.setSetting('lmstudio_url', lmstudioUrl);
    await repo.setSetting('lmstudio_model', lmstudioModel);
    await repo.setSetting('anthropic_key', anthropicKey);
    await repo.setSetting('anthropic_model', anthropicModel);
    await repo.setSetting('tts_voice', ttsVoice);
  }

  /// An address on this very device means "not set" on a paired phone.
  static bool _here(String url) =>
      const {'127.0.0.1', 'localhost'}.contains(Uri.tryParse(url)?.host);

  bool get _sttViaMac => hub != null && _here(sttUrl);
  bool get _llmViaMac => hub != null && _here(lmstudioUrl);
  bool get _cloud => llmMode == 'cloud' && anthropicKey.isNotEmpty;

  SttService get stt => _sttViaMac ? HubStt(hub!) : WhisperServerStt(sttUrl);

  LlmService get llm => _cloud
      ? AnthropicLlm(apiKey: anthropicKey, model: anthropicModel)
      : _llmViaMac
          ? HubLlm(hub!)
          : OpenAiCompatibleLlm(baseUrl: lmstudioUrl, model: lmstudioModel);

  Future<bool> sttReady() async {
    if (!_sttViaMac) return _answers(sttUrl);
    try {
      return (await hub!.status()).stt;
    } catch (_) {
      return false;
    }
  }

  Future<bool> llmReady() async {
    if (_cloud) return true;
    if (!_llmViaMac) return _answers('$lmstudioUrl/models', needOk: true);
    try {
      return (await hub!.status()).llm;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _answers(String url, {bool needOk = false}) async {
    try {
      final r =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 3));
      return !needOk || r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}

/// Saving the settings also saved the default of that time, which must not
/// hold the app back. A model the learner typed in stays.
String currentClaude(String? saved) =>
    saved == null || saved.isEmpty || saved == 'claude-sonnet-5-5'
        ? defaultClaude
        : saved;

/// The Mac's own Whisper and LM Studio, as offered to paired phones. The
/// Mac's Claude key is not used for them.
class LocalBrain implements HubBrain {
  final SpeechConfig config;
  LocalBrain(this.config);

  static Future<LocalBrain> load(Repo repo) async =>
      LocalBrain(await SpeechConfig.load(repo)
        ..llmMode = 'local'
        ..hub = null);

  @override
  Future<bool> sttReady() => config.sttReady();
  @override
  Future<bool> llmReady() => config.llmReady();
  @override
  Future<String> transcribe(String path) => config.stt.transcribe(path);
  @override
  Future<String> chat(String system, List<ChatMsg> messages) =>
      config.llm.chat(system: system, messages: messages);
}

/// TTS synthesize + play helper with the shared disk cache.
class Speaker {
  final TtsService tts;
  AudioPlayer? _made;
  AudioPlayer get _player => _made ??= AudioPlayer();
  late final VoicePrep prep = VoicePrep(tts);

  Speaker([this.tts = const RadaTts()]);

  /// Counts requests: fetching a voice can take a minute, and by then the
  /// learner may be speaking, or gone.
  int _asked = 0;
  bool _disposed = false;

  Future<void> speak(String text, {String voice = 'mari'}) async {
    final mine = ++_asked;
    final String path;
    try {
      path = await tts.synthesize(text, voice: voice);
    } catch (_) {
      if (mine != _asked) return;
      rethrow;
    }
    if (mine == _asked) await playFile(path);
  }

  /// Completes when the sound has finished.
  Future<void> playFile(String path) async {
    if (_disposed) return;
    final mine = ++_asked;
    try {
      // A finished player still counts as playing, and play() would then
      // return at once instead of at the end of the new sound.
      await _player.pause();
      if (mine != _asked) return;
      await _player.setFilePath(path);
    } catch (_) {
      if (mine != _asked) return; // interrupted by stop() or a newer sound
      rethrow;
    }
    if (mine == _asked) await _player.play();
  }

  Future<void> stop() async {
    _asked++;
    await _made?.stop();
  }

  void dispose() {
    _disposed = true;
    _asked++;
    prep.cancel();
    _made?.dispose();
  }
}
