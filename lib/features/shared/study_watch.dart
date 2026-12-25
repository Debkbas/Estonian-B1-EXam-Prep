import 'package:material_ui/material_ui.dart';

import '../../domain/study_clock.dart';

/// Tells [clock] about taps, scrolling, and the app going out of sight.
/// Typing has to be reported by the text field.
class StudyWatch extends StatefulWidget {
  final StudyClock clock;
  /// Its place among tabs, which stay alive while another one is in front.
  final int? tab;
  final Widget child;
  const StudyWatch(
      {super.key, required this.clock, this.tab, required this.child});

  static bool inFront(BuildContext context, int tab) =>
      (DefaultTabController.maybeOf(context)?.index ?? tab) == tab;

  @override
  State<StudyWatch> createState() => _StudyWatchState();
}

class _StudyWatchState extends State<StudyWatch> {
  late final AppLifecycleListener _life;
  TabController? _tabs;

  @override
  void initState() {
    super.initState();
    widget.clock.touch();
    _life = AppLifecycleListener(
        onHide: () => widget.clock.hide(),
        onShow: () {
          widget.clock.show();
          _turn();
        });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.tab == null) return;
    _tabs?.removeListener(_turn);
    _tabs = DefaultTabController.maybeOf(context)?..addListener(_turn);
    _turn();
  }

  void _turn() {
    final tabs = _tabs;
    if (tabs == null) return;
    tabs.index == widget.tab ? widget.clock.touch() : widget.clock.rest();
  }

  @override
  void dispose() {
    _tabs?.removeListener(_turn);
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
