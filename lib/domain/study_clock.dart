/// Counts study time honestly: walking away stops the clock.
library;

/// This long without a tap, scroll, key press or sound means nobody is there.
const idleLimit = Duration(minutes: 10);

class StudyClock {
  final DateTime Function() _now;
  StudyClock([DateTime Function()? now]) : _now = now ?? DateTime.now;

  Duration _counted = Duration.zero;
  DateTime? _from; // null while paused
  late DateTime _last;
  DateTime? _sound;
  bool _hidden = false;

  /// Something happened. While the app is hidden only sound counts.
  void touch({bool sound = false}) {
    if (_hidden && !sound) return;
    final now = _now();
    _check(now);
    _from ??= now;
    _last = now;
    if (sound) _sound = now;
  }

  /// The app went out of sight. Listening on is still studying.
  void hide() {
    final now = _now();
    _hidden = true;
    _check(now);
    final sound = _sound;
    if (sound == null || now.difference(sound) > const Duration(seconds: 15)) {
      _stop(now);
    }
  }

  void show() {
    _hidden = false;
    touch();
  }

  bool get paused {
    _check(_now());
    return _from == null;
  }

  int get seconds {
    final now = _now();
    _check(now);
    final from = _from;
    return (from == null ? _counted : _counted + _span(from, now)).inSeconds;
  }

  /// Something else is on screen, or the learner has to wait. The next touch
  /// goes on counting.
  void rest() {
    final now = _now();
    _check(now);
    _stop(now);
  }

  void reset() {
    _counted = Duration.zero;
    _from = null;
  }

  /// The quiet minutes themselves do not count.
  void _check(DateTime now) {
    if (_from != null && now.difference(_last) >= idleLimit) _stop(_last);
  }

  void _stop(DateTime at) {
    final from = _from;
    if (from != null) _counted += _span(from, at);
    _from = null;
  }

  static Duration _span(DateTime from, DateTime to) =>
      to.isBefore(from) ? Duration.zero : to.difference(from);
}
