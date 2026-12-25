import 'dart:async';
import 'dart:collection';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../domain/l10n.dart';
import '../../domain/study_clock.dart';

/// Tells the app when the learner does something on the page, or when a sound
/// or video plays. Exercises may sit in frames, which report through the page.
const _activityScript = '''
(function () {
  if (window.radaActivity) return;
  window.radaActivity = true;
  var last = {};
  function send(kind) {
    var now = Date.now();
    if (now - (last[kind] || 0) < 4000) return;
    last[kind] = now;
    if (window.top !== window) {
      window.top.postMessage('rada-' + kind, '*');
    } else if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
      window.flutter_inappwebview.callHandler('rada', kind);
    }
  }
  window.addEventListener('message', function (e) {
    if (window.top !== window) return;
    if (e.data === 'rada-touch') send('touch');
    if (e.data === 'rada-sound') send('sound');
  });
  ['pointerdown', 'pointermove', 'touchstart', 'keydown', 'wheel', 'scroll'].forEach(function (n) {
    document.addEventListener(n, function () { send('touch'); }, {capture: true, passive: true});
  });
  // Sounds started by script are not part of the page, so remember them.
  var media = [];
  var play = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function () {
    if (media.indexOf(this) < 0) media.push(this);
    return play.apply(this, arguments);
  };
  document.addEventListener('playing', function (e) {
    if (media.indexOf(e.target) < 0) media.push(e.target);
  }, true);
  setInterval(function () {
    media = media.filter(function (m) { return !m.paused && !m.ended; });
    if (media.length) send('sound');
  }, 5000);
})();
''';

/// Course embed (spec §5.1). Session cookies persist across restarts via the
/// platform webview store, so login survives. On exit the screen *returns*
/// the studied seconds (B7 fix) and the caller logs the activity, so the Trail
/// refreshes with the new minutes immediately.
class CourseWebviewScreen extends StatelessWidget {
  final String title;
  final String url;
  final L10n l;
  final Future<void> Function(int seconds)? save;

  const CourseWebviewScreen(
      {super.key,
      required this.title,
      required this.url,
      required this.l,
      this.save});

  @override
  Widget build(BuildContext context) => StudyTimeScreen(
        title: title,
        l: l,
        save: save,
        builder: (clock) => InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(url)),
          initialUserScripts: UnmodifiableListView([
            UserScript(
              source: _activityScript,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
              forMainFrameOnly: false,
            ),
          ]),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            mediaPlaybackRequiresUserGesture: false,
          ),
          onWebViewCreated: (c) => c.addJavaScriptHandler(
              handlerName: 'rada',
              callback: (args) =>
                  clock.touch(sound: args.firstOrNull == 'sound')),
        ),
      );
}

/// Counts the time spent on what [builder] shows, and pops with the seconds
/// that [save] has not been given.
class StudyTimeScreen extends StatefulWidget {
  final String title;
  final L10n l;
  final Widget Function(StudyClock clock) builder;
  final StudyClock? clock;

  /// Takes whole minutes when the app goes out of sight, since it may not come
  /// back.
  final Future<void> Function(int seconds)? save;

  const StudyTimeScreen(
      {super.key,
      required this.title,
      required this.l,
      required this.builder,
      this.clock,
      this.save});

  @override
  State<StudyTimeScreen> createState() => _StudyTimeScreenState();
}

class _StudyTimeScreenState extends State<StudyTimeScreen> {
  late final StudyClock _clock = (widget.clock ?? StudyClock())..touch();
  late final Widget _child = widget.builder(_clock);
  late final AppLifecycleListener _life;
  late final Timer _ticker;
  bool _paused = false;
  int _saved = 0;

  Future<void> _keep() async {
    final seconds = (_clock.seconds - _saved) ~/ 60 * 60;
    if (widget.save == null || seconds == 0) return;
    _saved += seconds;
    await widget.save!(seconds);
  }

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
        onHide: () {
          _clock.hide();
          _keep();
        },
        onShow: _clock.show,
        onExitRequested: () async {
          await _keep();
          return AppExitResponse.exit;
        });
    _ticker = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_clock.paused != _paused) setState(() => _paused = !_paused);
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    return PopScope<int>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_clock.seconds - _saved);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Column(children: [
          if (_paused)
            Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  const Icon(Icons.pause_circle_outline, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(l.t(
                        'Study time paused. It goes on when you do.',
                        'Õppeaeg on peatatud. Jätkub, kui jätkad.')),
                  ),
                ]),
              ),
            ),
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _clock.touch(),
              onPointerSignal: (_) => _clock.touch(),
              child: _child,
            ),
          ),
        ]),
      ),
    );
  }
}
