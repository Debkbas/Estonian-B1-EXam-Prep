import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../domain/speaking_exam.dart';
import '../../services/llm_service.dart';
import 'exam_controller.dart';
import 'speech_config.dart';

/// What the exam screens need on top of the exam itself.
abstract class ExamHost implements ExamIo {
  /// 'cloud' or 'local'; local corrections count as unverified.
  String get backendLabel;
  Future<bool> micAllowed();
  Future<bool> sttReady();
  Future<bool> llmReady();

  /// Null when the recording is not on this device (any more).
  Future<String?> recordingPath(String examId, String file);
  Future<void> deleteRecordings(String examId);

  /// Deletes all but the newest [keptRecordings] attempts' recordings.
  Future<void> pruneRecordings();
}

/// About 20 MB each.
const keptRecordings = 3;

class LiveExamHost implements ExamHost {
  final SpeechConfig config;
  final Speaker speaker;
  final _rec = AudioRecorder();

  LiveExamHost(this.config, this.speaker);

  static const _voices = {
    ExamVoice.examiner: 'tambet',
    ExamVoice.partner: 'liivika',
  };

  Future<Directory> _root() async => Directory(
      '${(await getApplicationSupportDirectory()).path}/speaking_exams');

  @override
  String get backendLabel => config.llm.backendLabel;

  @override
  Future<bool> micAllowed() => _rec.hasPermission();

  static Future<bool> _answers(String url, {bool needOk = false}) async {
    try {
      final r =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 3));
      return !needOk || r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> sttReady() => _answers(config.sttUrl);

  @override
  Future<bool> llmReady() async =>
      backendLabel == 'cloud' ||
      await _answers('${config.lmstudioUrl}/models', needOk: true);

  @override
  Future<String> synthesize(String text, ExamVoice who) =>
      speaker.tts.synthesize(text, voice: _voices[who]!);

  @override
  Future<void> play(String path) => speaker.playFile(path);

  @override
  Future<void> stopPlaying() => speaker.stop();

  @override
  Future<void> startRecording(String name) async {
    final file = File('${(await _root()).path}/$name');
    await file.parent.create(recursive: true);
    // Speech quality is enough, and it is what Whisper expects.
    await _rec.start(
        const RecordConfig(
            encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1),
        path: file.path);
  }

  @override
  Future<String?> stopRecording() => _rec.stop();

  @override
  Future<String> transcribe(String path) => config.stt.transcribe(path);

  @override
  Future<String> chat(String system, List<ChatMsg> messages) =>
      config.llm.chat(system: system, messages: messages);

  @override
  Future<String?> recordingPath(String examId, String file) async {
    final f = File('${(await _root()).path}/$examId/$file');
    return await f.exists() ? f.path : null;
  }

  @override
  Future<void> deleteRecordings(String examId) async {
    final dir = Directory('${(await _root()).path}/$examId');
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  Future<void> pruneRecordings() async {
    final root = await _root();
    if (!await root.exists()) return;
    // Names hold the start time, so they sort by age.
    final dirs = (await root.list().toList()).whereType<Directory>().toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final d in dirs.skip(keptRecordings)) {
      await d.delete(recursive: true);
    }
  }
}
