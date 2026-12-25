import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/speaking_exam.dart';
import '../../services/llm_service.dart';

/// Everything the exam needs from the outside world, so its rules and clock
/// can be tested without a microphone, network or sound.
abstract class ExamIo {
  /// Returns an audio file for [text].
  Future<String> synthesize(String text, ExamVoice who);

  /// Completes when the sound has finished.
  Future<void> play(String path);
  Future<void> stopPlaying();
  /// [name] is `<attempt id>/<file name>`.
  Future<void> startRecording(String name);

  /// Returns the path of the recording, or null if there is none.
  Future<String?> stopRecording();
  Future<void> pauseRecording();
  Future<void> resumeRecording();
  /// Null when the recording is not on this device (any more).
  Future<String?> recordingPath(String examId, String file);
  Future<String> transcribe(String path);
  Future<String> chat(String system, List<ChatMsg> messages);
}

/// The lines that are known before the exam starts, so that their sound can be
/// prepared.
class ExamScript {
  final ExamPaper paper;
  ExamScript(this.paper);

  static const warmup =
      'Tere! Olete tulnud eesti keele eksamile. Palun rääkige natuke endast.';
  static const end = 'Eksam on lõppenud. Aitäh!';

  String get topic =>
      'Tänase vestluse teema on: ${paper.topic.title}. Ma esitan teile mõned küsimused.';
  String get situation =>
      'Aitäh! Nüüd annan teile ülesande. ${paper.topic.situation}';
  String ideas(bool dialogue) => dialogue
      ? 'Kaardil on mõned ideed. Palun alustage.'
      : 'Kaardil on mõned ideed. Palun rääkige, mida teie arvate.';
  String get ask =>
      'Aitäh! Järgmine ülesanne. Kujutage ette, et ${paper.askCard.call}. Küsige kaardi järgi.';
  String get answer =>
      'Nüüd vahetame osad. Kujutage ette, et ${paper.answerCard.work}. Vastake kaardi järgi.';

  /// In the order they are needed.
  List<(ExamVoice, String)> lines({required bool dialogue}) => [
        (ExamVoice.examiner, warmup),
        (ExamVoice.examiner, topic),
        for (final q in paper.questions) (ExamVoice.examiner, q),
        (ExamVoice.examiner, situation),
        (ExamVoice.examiner, ideas(dialogue)),
        (ExamVoice.examiner, ask),
        (ExamVoice.partner, paper.askCard.greeting),
        if (!dialogue)
          for (final i in paper.askCard.items) (ExamVoice.partner, i.answer),
        (ExamVoice.examiner, answer),
        for (final i in paper.answerCard.items) (ExamVoice.partner, i.question),
        (ExamVoice.examiner, end),
      ];
}

enum ExamStage { thinking, playing, yourTurn, finished }

/// Unwinds the script when the learner ends the exam early.
class _Ended implements Exception {}

/// Runs one speaking exam from the first greeting to the last question.
///
/// The clock runs while anyone speaks and while you think; it stands still
/// while the app fetches sound, transcribes or waits for the model.
class ExamController extends ChangeNotifier {
  final ExamPaper paper;
  late final _script = ExamScript(paper);
  final ExamIo io;
  final bool canTranscribe;
  final bool canChat;
  final DateTime Function() _now;
  final DateTime startedAt;

  /// Gets the exam so far after every answer, so that it can be saved: the
  /// system may close the app at any moment.
  final void Function(ExamRecord)? onAnswer;

  /// Also the folder name of this attempt's recordings.
  final String id;

  /// When this sitting began; [startedAt] may be before the app was closed.
  final DateTime _sitting;
  final Duration _spentBefore;

  ExamController({
    required this.paper,
    required this.io,
    required bool typed,
    required this.canTranscribe,
    required this.canChat,
    this.onAnswer,
    DateTime Function()? now,
  })  : _typed = typed,
        _now = now ?? DateTime.now,
        _spentBefore = Duration.zero,
        _sitting = (now ?? DateTime.now)(),
        startedAt = (now ?? DateTime.now)(),
        id = 'ps-${(now ?? DateTime.now)().microsecondsSinceEpoch}' {
    _dialogue = canChat && (typed || canTranscribe);
  }

  /// Goes on with [cut] after its last answer: what was said later is said
  /// again, and the clock has the time that was left then.
  ExamController.resume(
    ExamRecord cut, {
    required this.paper,
    required this.io,
    required this.canTranscribe,
    required this.canChat,
    this.onAnswer,
    DateTime Function()? now,
  })  : _typed = cut.typed,
        _now = now ?? DateTime.now,
        _spentBefore = Duration(seconds: cut.rest!.spentSeconds),
        _sitting = (now ?? DateTime.now)(),
        startedAt = cut.startedAt,
        id = cut.id {
    _dialogue = canChat && (_typed || canTranscribe);
    _hadDialogue = cut.dialogue;
    _discussed = cut.rest!.discussed;
    _task1Seconds = cut.task1Seconds;
    _task2Seconds = cut.task2Seconds;
    turns.addAll(cut.turns.take(
        cut.turns.lastIndexWhere((t) => t.who == ExamVoice.you) + 1));
    part = turns.last.part;
    for (final t in turns) {
      final n = int.tryParse(t.audio?.split('.').first ?? '') ?? 0;
      if (n > _files) _files = n;
    }
  }

  final List<ExamTurn> turns = [];
  ExamPart part = ExamPart.warmup;
  ExamStage stage = ExamStage.thinking;

  /// What was said to you since your last answer.
  List<String> prompt = [];
  ExamVoice promptBy = ExamVoice.examiner;

  /// Shown when a voice could not be played: the text is all there is.
  bool soundFailed = false;
  bool transcriptFailed = false;
  bool partnerFailed = false;

  /// The card line to ask about or answer now; null when you choose freely.
  int? activeItem;

  /// The microphone failed during the exam, so answers are typed instead.
  bool micFailed = false;
  bool _typed;
  bool get typed => _typed;

  /// The other candidate can hear you and react.
  bool _dialogue = false;
  bool get dialogue => _dialogue;
  bool _hadDialogue = false;

  Completer<void>? _answer;
  late DateTime _answerSince;
  String _typedText = '';
  bool _lastWord = false;
  bool _discussed = false;

  /// The exam may still be continued later.
  bool _open = true;
  bool _ended = false;
  bool _discarded = false;
  bool get discarded => _discarded;
  bool _disposed = false;
  DateTime? _asleepSince;
  Duration _slept = Duration.zero;
  bool get _asleep => _asleepSince != null;
  bool _recording = false;
  bool _replaying = false;
  bool get replaying => _replaying;
  int _files = 0;
  final List<Future<void>> _transcripts = [];
  Timer? _ticker;

  /// Completes when the learner ends the exam, whatever it is waiting for.
  final _over = Completer<void>();

  /// Set while only the last transcripts are awaited; completing it stops that.
  Completer<void>? _writing;

  // ---- clock -----------------------------------------------------------------

  Duration? limit;
  Duration _banked = Duration.zero;
  DateTime? _runningSince;
  int _task1Seconds = 0, _task2Seconds = 0;

  Duration get elapsed =>
      _banked +
      (_runningSince == null
          ? Duration.zero
          : _now().difference(_runningSince!));
  Duration get left => limit == null ? Duration.zero : limit! - elapsed;
  bool get timeUp => limit != null && left <= Duration.zero;
  bool get clockRunning => _runningSince != null;

  void _pauseClock() {
    _banked = elapsed;
    _runningSince = null;
  }

  void _resumeClock() {
    if (!_asleep) _runningSince ??= _now();
  }

  void _startClock(Duration? newLimit, [int seconds = 0]) {
    _banked = Duration(seconds: seconds);
    _runningSince = null;
    limit = newLimit;
  }

  /// Now, less the time the app was hidden.
  DateTime get _awake =>
      (_asleepSince ?? _now()).subtract(_slept);

  /// How long the learner has been at it.
  Duration get spent => _spentBefore + _awake.difference(_sitting);

  /// A phone call or another app in front must not eat exam time, nor be
  /// recorded.
  void setAsleep(bool asleep) {
    if (_asleep == asleep || stage == ExamStage.finished) return;
    if (asleep) {
      _pauseClock();
      _asleepSince = _now();
      if (_recording) io.pauseRecording().ignore();
    } else {
      _slept += _now().difference(_asleepSince!);
      _asleepSince = null;
      if (stage != ExamStage.thinking) _resumeClock();
      if (_recording) io.resumeRecording().ignore();
    }
    _notify();
  }

  @visibleForTesting
  void tick() {
    if (stage == ExamStage.yourTurn &&
        !_replaying &&
        limit != null &&
        left <= -graceTime) {
      finishAnswer(_typedText);
    }
    _notify();
  }

  // ---- script ----------------------------------------------------------------

  /// Runs the exam and returns what was said, or null if it was discarded
  /// or nothing was answered.
  Future<ExamRecord?> run() async {
    _ticker =
        Timer.periodic(const Duration(milliseconds: 500), (_) => tick());
    final missed = turns
        .where((t) => t.audio != null && t.text == null)
        .toList()
        .reversed;
    if (canTranscribe && missed.isNotEmpty) {
      _transcripts.add(_catchUp(missed));
    }
    try {
      await _warmup();
      await _task1();
      await _task2();
      _open = false;
    } on _Ended {
      // Ending can fall between switching the microphone on and your turn.
      try {
        await _stopRecording();
      } catch (_) {}
      if (limit == task1Limit) _task1Seconds = elapsed.inSeconds;
      if (limit == task2Limit) _task2Seconds = elapsed.inSeconds;
    }
    _pauseClock();
    limit = null;
    stage = ExamStage.thinking;
    _ticker?.cancel();
    _notify();
    if (!_discarded) {
      final writing = _writing = Completer<void>();
      await Future.any([Future.wait(_transcripts), writing.future]);
      if (canTranscribe && turns.any((t) => t.audio != null && t.text == null)) {
        transcriptFailed = true;
      }
    }
    stage = ExamStage.finished;
    _notify();
    if (_disposed || _discarded || !turns.any((t) => t.who == ExamVoice.you)) return null;
    return _record;
  }

  ExamRecord get _record => ExamRecord(
        id: id,
        startedAt: startedAt,
        taskIds: [paper.topic.id, paper.askCard.id, paper.answerCard.id],
        title: paper.topic.title,
        typed: _typed,
        dialogue: _hadDialogue,
        task1Seconds: limit == task1Limit ? elapsed.inSeconds : _task1Seconds,
        task2Seconds: limit == task2Limit ? elapsed.inSeconds : _task2Seconds,
        turns: turns,
        rest: _open
            ? ExamRest(paper.questions,
                discussed: _discussed || _lastWord,
                spentSeconds: spent.inSeconds)
            : null,
      );

  /// Your answers in [of]; more than none only after a resume.
  int _given(ExamPart of) => turns
      .where((t) => t.part == of && t.who == ExamVoice.you)
      .length;

  void _keep() {
    if (!_discarded && stage != ExamStage.finished) onAnswer?.call(_record);
  }

  /// Waits for [job], but not past the end of the exam.
  Future<T> _untilOver<T>(Future<T> job) =>
      Future.any([job, _over.future.then<T>((_) => throw _Ended())]);

  Future<void> _warmup() async {
    if (_given(ExamPart.warmup) > 0) return;
    _enter(ExamPart.warmup);
    _startClock(null);
    await _say(ExamVoice.examiner, ExamScript.warmup);
    await _listen();
  }

  Future<void> _task1() async {
    if (_discussed) return;
    final asked = _given(ExamPart.questions);
    final talked = _given(ExamPart.discussion);
    _startClock(task1Limit, asked + talked == 0 ? 0 : _task1Seconds);
    if (talked == 0) {
      _enter(ExamPart.questions);
      if (asked == 0) await _say(ExamVoice.examiner, _script.topic);
      for (final q in paper.questions.skip(asked)) {
        // Half the time belongs to the discussion.
        if (elapsed >= task1Limit * 0.5) break;
        await _say(ExamVoice.examiner, q);
        await _listen();
      }
    }

    _enter(ExamPart.discussion);
    if (talked == 0) {
      await _say(ExamVoice.examiner, _script.situation);
      await _say(ExamVoice.examiner, _script.ideas(_dialogue));
    }
    var turn = talked == 0 ? await _listen() : await _heardBefore();
    while (_dialogue && !timeUp && !_lastWord) {
      final reply = await _reply(
          discussionPrompt(paper.topic, left), ExamPart.discussion, turn);
      if (reply == null) break;
      _hadDialogue = true;
      await _say(ExamVoice.partner, reply);
      if (timeUp) break;
      turn = await _listen();
    }
    _discussed = true;
    _lastWord = false;
    _pauseClock();
    _task1Seconds = elapsed.inSeconds;
  }

  Future<void> _task2() async {
    final asked = _given(ExamPart.ask), answered = _given(ExamPart.answer);
    _startClock(task2Limit, asked + answered == 0 ? 0 : _task2Seconds);
    final ask = paper.askCard;
    if (answered == 0) _enter(ExamPart.ask);
    if (asked + answered == 0) {
      await _say(ExamVoice.examiner, _script.ask);
      await _say(ExamVoice.partner, ask.greeting);
    }
    // The last question before a cut has not been replied to yet.
    for (var i = asked == 0 ? 0 : asked - 1;
        i < ask.items.length && answered == 0;
        i++) {
      final before = i < asked;
      // The second half is for swapping roles.
      if (i > 0 && !before && elapsed >= task2Limit * 0.5) break;
      activeItem = _dialogue ? null : i;
      final turn = before ? await _heardBefore() : await _listen();
      final reply = _dialogue
          ? await _reply(employeePrompt(ask), ExamPart.ask, turn)
          : null;
      await _say(ExamVoice.partner, reply ?? ask.items[i].answer);
    }

    final answer = paper.answerCard;
    _enter(ExamPart.answer);
    if (answered == 0) await _say(ExamVoice.examiner, _script.answer);
    for (var i = answered; i < answer.items.length; i++) {
      if (timeUp) break;
      activeItem = i;
      await _say(ExamVoice.partner, answer.items[i].question);
      await _listen();
    }
    activeItem = null;
    _pauseClock();
    _task2Seconds = elapsed.inSeconds;
    await _say(ExamVoice.examiner, ExamScript.end);
  }

  // ---- steps -----------------------------------------------------------------

  void _enter(ExamPart next) {
    _check();
    part = next;
    prompt = [];
    activeItem = null;
  }

  void _check() {
    if (_ended) throw _Ended();
  }

  void _think() {
    _pauseClock();
    stage = ExamStage.thinking;
    _notify();
  }

  Future<void> _say(ExamVoice who, String text) async {
    _check();
    _think();
    final path = await _sound(text, who);
    _check();
    if (who != promptBy) prompt = [];
    promptBy = who;
    prompt = [...prompt, text];
    turns.add(ExamTurn(part, who, text: text));
    if (path != null) {
      stage = ExamStage.playing;
      _resumeClock();
      _notify();
      await _play(path, text);
    }
    _check();
  }

  Future<String?> _sound(String text, ExamVoice who) async {
    try {
      final path = await _untilOver(io
          .synthesize(text, who)
          // Once the service has failed, do not wait as long for every line.
          .timeout(Duration(seconds: soundFailed ? 5 : 20)));
      soundFailed = false;
      return path;
    } catch (_) {
      soundFailed = true;
      return null;
    }
  }

  Future<void> _play(String path, String text) async {
    try {
      // Generous limit: a player that never reports the end must not hang
      // the exam.
      await io.play(path).timeout(Duration(seconds: 8 + text.length ~/ 5));
    } catch (_) {
      soundFailed = true;
    }
  }

  Future<ExamTurn> _listen() async {
    _check();
    _typedText = '';
    _answer = Completer<void>();
    if (!_typed) await _startRecording();
    _check();
    stage = ExamStage.yourTurn;
    _resumeClock();
    _notify();
    _answerSince = _awake;
    await _answer!.future;
    final seconds = _awake.difference(_answerSince).inSeconds;
    _think();

    ExamTurn turn;
    if (_typed) {
      turn = ExamTurn(part, ExamVoice.you,
          text: _typedText.trim(), seconds: seconds);
    } else {
      String? path;
      try {
        path = await _stopRecording();
      } catch (_) {}
      if (_disposed) throw _Ended();
      if (path == null || seconds < 1) {
        turn = ExamTurn(part, ExamVoice.you, text: '');
      } else {
        turn = ExamTurn(part, ExamVoice.you,
            audio: path.split(RegExp(r'[/\\]')).last, seconds: seconds);
        // Saved before Whisper has it: the recording is there already.
        turns.add(turn);
        _keep();
        if (canTranscribe) {
          // Whisper works on while the exam continues.
          final job = _transcribe(turn, path);
          _transcripts.add(job);
          if (_dialogue &&
              (part == ExamPart.discussion || part == ExamPart.ask)) {
            try {
              await _untilOver(job);
            } on _Ended {
              // Checked below, once the prompt is gone.
            }
          }
        }
      }
    }
    // An early end with nothing said is not an answer.
    if (turn.audio == null &&
        (!_ended || (turn.text ?? '').isNotEmpty)) {
      turns.add(turn);
      _keep();
    }
    prompt = [];
    _check();
    return turn;
  }

  Future<void> _startRecording() async {
    try {
      final n = (++_files).toString().padLeft(2, '0');
      await io.startRecording('$id/$n.wav');
      _recording = true;
    } catch (_) {
      micFailed = true;
      _typed = true;
      _dialogue = canChat;
    }
    if (_recording && _asleep) io.pauseRecording().ignore();
  }

  Future<String?> _stopRecording() {
    _recording = false;
    return io.stopRecording();
  }

  Future<void> _transcribe(ExamTurn turn, String path) async {
    try {
      turn.text = (await io.transcribe(path)).trim();
      if (turns.contains(turn)) _keep();
    } catch (_) {
      transcriptFailed = true;
    }
  }

  /// Text for the answers that were cut off before Whisper had written them,
  /// the last one first: the other candidate may be waiting for it.
  Future<void> _catchUp(Iterable<ExamTurn> missed) async {
    for (final turn in missed) {
      if (_discarded || _disposed) return;
      String? path;
      try {
        path = await io.recordingPath(id, turn.audio!);
      } catch (_) {}
      if (path == null) {
        transcriptFailed = true;
      } else {
        await _transcribe(turn, path);
      }
      if (!_caughtUp.isCompleted) _caughtUp.complete();
    }
  }

  final _caughtUp = Completer<void>();

  /// The last answer before the cut, once its text is there.
  Future<ExamTurn> _heardBefore() async {
    final turn = turns.lastWhere((t) => t.who == ExamVoice.you);
    _think();
    if (_dialogue && turn.audio != null && turn.text == null) {
      await _untilOver(_caughtUp.future);
    }
    return turn;
  }

  /// The other candidate's answer, or null if none can be had. After one
  /// failure the rest of the exam is scripted instead of failing repeatedly.
  Future<String?> _reply(String system, ExamPart of, ExamTurn last) async {
    if (last.text == null) {
      // Not transcribed: the partner cannot know what was said.
      _dialogue = false;
      return null;
    }
    _think();
    try {
      final reply = await _untilOver(io.chat(system, [
        for (final t in turns)
          if (t.part == of && t.who == ExamVoice.you)
            ChatMsg('user', (t.text ?? '').isEmpty ? '(vaikus)' : t.text!)
          else if (t.part == of && t.who == ExamVoice.partner)
            if (t.text != paper.askCard.greeting)
              ChatMsg('assistant', t.text!),
      ]).timeout(const Duration(seconds: 60)));
      final clean = reply.replaceAll(RegExp(r'[*_#`]'), '').trim();
      if (clean.isNotEmpty) return clean;
    } on _Ended {
      rethrow;
    } catch (_) {}
    partnerFailed = true;
    _dialogue = false;
    return null;
  }

  // ---- what the learner can do -------------------------------------------------

  /// Keeps typed text, so it still counts when time runs out.
  void draft(String text) => _typedText = text;

  /// [lastWord] ends the discussion: an agreement has been reached.
  void finishAnswer(String text, {bool lastWord = false}) {
    final answer = _answer;
    if (stage != ExamStage.yourTurn ||
        _replaying ||
        answer == null ||
        answer.isCompleted) {
      return;
    }
    _typedText = text;
    _lastWord = lastWord;
    answer.complete();
  }

  /// "Palun korrake": plays the prompt again and starts your answer over.
  Future<void> replay() async {
    if (stage != ExamStage.yourTurn || _replaying || prompt.isEmpty) return;
    _replaying = true;
    _notify();
    if (!_typed) {
      try {
        await _stopRecording();
      } catch (_) {}
    }
    final text = prompt.join(' ');
    _pauseClock();
    final path = await _sound(text, promptBy);
    if (!_ended && path != null) {
      _resumeClock();
      await _play(path, text);
    }
    if (!_ended && !_typed) await _startRecording();
    _answerSince = _awake;
    _replaying = false;
    if (_ended) {
      if (!(_answer?.isCompleted ?? true)) _answer!.complete();
    } else {
      _resumeClock();
    }
    _notify();
  }

  /// Ends the exam now; what was said is kept unless [discard] is set. Once
  /// everything has been said, it ends the wait for the transcripts.
  void end({bool discard = false}) {
    if (stage == ExamStage.finished) return;
    // Closing the screen or the app is not a decision to stop.
    if (!_disposed) _open = false;
    if (discard) _discarded = true;
    if (_writing case final writing?) {
      if (!writing.isCompleted) writing.complete();
      return;
    }
    if (_ended) return;
    _ended = true;
    _over.complete();
    io.stopPlaying().ignore();
    if (!_replaying && !(_answer?.isCompleted ?? true)) _answer!.complete();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    end();
    super.dispose();
  }
}
