/// Time limits for practising one part of the exam at a time.
///
/// Harno publishes times per section only (harno.ee/eesti-keele-tasemeeksamid,
/// read 24 Dec 2026): reading 50 min for 33 questions, listening 30–35 min for
/// 30, writing 35 min for two tasks. Sharing them out by question is ours.
library;

Duration mockLimit(String section, int questions) {
  final perQuestion = section == 'kuulamine' ? 35 / 30 : 50 / 33;
  final minutes = (perQuestion * questions).round();
  return Duration(minutes: minutes < 3 ? 3 : minutes);
}

/// The letter is worth 12 of the 20 writing points: about 20 of 35 minutes.
const letterLimit = Duration(minutes: 20);

/// What is left of the 35 minutes.
const messageLimit = Duration(minutes: 15);

String minutesSeconds(int seconds) =>
    '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
    '${(seconds % 60).toString().padLeft(2, '0')}';
