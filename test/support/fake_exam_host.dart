import 'dart:async';

import 'package:rada/domain/speaking_exam.dart';
import 'package:rada/features/speech/exam_io.dart';
import 'package:rada/services/llm_service.dart';

/// Exam surroundings without microphone, sound or network.
class FakeExamHost implements ExamHost {
  bool mic = true, stt = true, llm = true, sound = true;
  bool transcribeFails = false, chatFails = false, recordFails = false;
  String partnerReply = 'Hea mõte!';
  String feedbackReply = 'TASK 1: Good.\nSCORE: 18/25\n'
      'CORRECTIONS:\nMa lähen kool → Ma lähen kooli (case)';

  /// Called with each text while it "plays", e.g. to move a test clock.
  void Function(String text)? onPlay;

  /// Runs while the model "thinks".
  void Function()? onChat;

  final List<String> played = [];
  final List<String> recorded = [];
  final List<(String system, List<ChatMsg> messages)> chats = [];
  final Set<String> deleted = {};
  int pruned = 0;
  String? _recording;
  bool get recording => _recording != null;
  bool paused = false;

  /// Hold Whisper back until this completes.
  Completer<void>? whisper;

  @override
  String get backendLabel => 'cloud';
  @override
  Future<bool> micAllowed() async => mic;
  @override
  Future<bool> sttReady() async => stt;
  @override
  Future<bool> llmReady() async => llm;
  @override
  Future<String> synthesize(String text, ExamVoice who) async =>
      sound ? text : throw Exception('offline');
  @override
  Future<void> prepareVoices(List<(ExamVoice, String)> lines,
      void Function(int ready, bool gaveUp) onProgress) async {
    prepared = lines;
    sound ? onProgress(lines.toSet().length, false) : onProgress(0, true);
  }

  List<(ExamVoice, String)> prepared = [];
  @override
  void stopPreparing() {}
  @override
  Future<void> play(String path) async {
    if (recording) throw StateError('played over the microphone');
    played.add(path);
    onPlay?.call(path);
  }

  @override
  Future<void> stopPlaying() async {}
  @override
  Future<void> startRecording(String name) async {
    if (recordFails) throw Exception('no microphone');
    _recording = name;
    paused = false;
    recorded.add(name);
  }

  @override
  Future<String?> stopRecording() async {
    final r = _recording;
    _recording = null;
    return r == null ? null : '/recordings/$r';
  }

  @override
  Future<void> pauseRecording() async => paused = true;
  @override
  Future<void> resumeRecording() async => paused = false;

  @override
  Future<String> transcribe(String path) async {
    await whisper?.future;
    return transcribeFails
        ? throw Exception('whisper down')
        : 'vastus ${path.split('/').last}';
  }

  @override
  Future<String> chat(String system, List<ChatMsg> messages) async {
    chats.add((system, messages));
    onChat?.call();
    if (chatFails) throw Exception('model down');
    return system == feedbackSystem ? feedbackReply : partnerReply;
  }

  @override
  Future<String?> recordingPath(String examId, String file) async =>
      deleted.contains(examId) ? null : '/recordings/$examId/$file';
  @override
  Future<void> deleteRecordings(String examId) async => deleted.add(examId);
  @override
  Future<void> pruneRecordings() async => pruned++;
}
