import 'dart:io';

import 'package:rada/features/speech/hub_server.dart';
import 'package:rada/services/llm_service.dart';

/// Stands in for Whisper and LM Studio on the Mac.
class FakeBrain implements HubBrain {
  bool stt = true, llm = true, fails = false;
  final List<String> paths = [];
  final List<List<int>> heard = [];
  List<ChatMsg> lastChat = [];

  @override
  Future<bool> sttReady() async => stt;
  @override
  Future<bool> llmReady() async => llm;
  @override
  Future<String> transcribe(String path) async {
    if (fails) throw Exception('whisper crashed');
    paths.add(path);
    heard.add(await File(path).readAsBytes());
    return 'Tere, õpetaja!';
  }

  @override
  Future<String> chat(String system, List<ChatMsg> messages) async {
    lastChat = messages;
    return 'Väga hea, $system';
  }
}
