import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';

import '../../domain/l10n.dart';

/// Minimal local-file audio player (listening tests, spec §7).
class AudioPlayerWidget extends StatefulWidget {
  final String filePath;
  final String title;
  final L10n l;

  /// Whether the file can be played, once known.
  final void Function(bool ok)? onLoaded;
  const AudioPlayerWidget(
      {super.key,
      required this.filePath,
      required this.title,
      required this.l,
      this.onLoaded});

  @override
  State<AudioPlayerWidget> createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends State<AudioPlayerWidget> {
  final _player = AudioPlayer();
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      await _player.setFilePath(widget.filePath);
      if (!mounted) return;
      setState(() => _ready = true);
      widget.onLoaded?.call(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
      widget.onLoaded?.call(false);
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  String _fmt(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    if (_error != null) {
      return Text('${l.t('No sound', 'Heli ei mängi')}: $_error');
    }
    if (!_ready) return const LinearProgressIndicator();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.titleSmall),
        Row(
          children: [
            StreamBuilder<PlayerState>(
              stream: _player.playerStateStream,
              builder: (_, snap) {
                // A finished player still counts as playing.
                final ended =
                    snap.data?.processingState == ProcessingState.completed;
                final playing = !ended && (snap.data?.playing ?? false);
                return IconButton(
                  iconSize: 36,
                  tooltip: playing ? l.t('Pause', 'Paus') : l.t('Play', 'Mängi'),
                  icon: Icon(playing
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill),
                  onPressed: () async {
                    if (playing) return _player.pause();
                    if (ended) {
                      await _player.pause();
                      await _player.seek(Duration.zero);
                    }
                    await _player.play();
                  },
                );
              },
            ),
            Expanded(
              child: StreamBuilder<Duration>(
                stream: _player.positionStream,
                builder: (_, snap) {
                  final pos = snap.data ?? Duration.zero;
                  final total = _player.duration ?? Duration.zero;
                  return Row(
                    children: [
                      Text(_fmt(pos)),
                      Expanded(
                        child: Slider(
                          semanticFormatterCallback: (_) => _fmt(pos),
                          value: total.inMilliseconds == 0
                              ? 0
                              : (pos.inMilliseconds / total.inMilliseconds)
                                  .clamp(0.0, 1.0),
                          onChanged: (v) => _player.seek(Duration(
                              milliseconds:
                                  (total.inMilliseconds * v).round())),
                        ),
                      ),
                      Text(_fmt(total)),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
