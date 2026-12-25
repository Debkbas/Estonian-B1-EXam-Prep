import 'package:material_ui/material_ui.dart';

import '../../domain/study_clock.dart';

/// Tells [clock] about taps, scrolling, and the app going out of sight.
/// Typing has to be reported by the text field.
class StudyWatch extends StatefulWidget {
  final StudyClock clock;
  final Widget child;
  const StudyWatch({super.key, required this.clock, required this.child});

  @override
  State<StudyWatch> createState() => _StudyWatchState();
}

class _StudyWatchState extends State<StudyWatch> {
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    widget.clock.touch();
    _life = AppLifecycleListener(
        onHide: () => widget.clock.hide(), onShow: () => widget.clock.show());
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => widget.clock.touch(),
        onPointerSignal: (_) => widget.clock.touch(),
        child: widget.child,
      );
}
