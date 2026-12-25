import '../../data/repo.dart';

/// Study time on word cards. Minutes are saved as they build up, so closing
/// the app mid-session loses less than one.
class CardTime {
  final Repo repo;
  CardTime(this.repo);

  /// A card left open longer than this was a break, not study.
  static const _maxSecondsPerCard = 60;

  DateTime _shownAt = DateTime.now();
  int _seconds = 0;

  void shown() => _shownAt = DateTime.now();

  Future<void> answered() async {
    final seconds = DateTime.now().difference(_shownAt).inSeconds;
    _seconds += seconds.clamp(0, _maxSecondsPerCard);
    if (_seconds >= 60) {
      final minutes = _seconds ~/ 60;
      _seconds %= 60;
      await repo.logActivity(minutes, 'vocab');
    }
  }

  Future<void> leave() async {
    if (_seconds < 30) return;
    _seconds = 0;
    await repo.logActivity(1, 'vocab');
  }
}
