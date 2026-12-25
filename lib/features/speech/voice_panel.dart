import 'package:material_ui/material_ui.dart';

import '../../domain/l10n.dart';
import '../../services/piper_voice.dart';
import '../../theme/tokens.dart';

/// Saved under Neurokõne's names, shown under the offline voice's, whose
/// nearest speaker answers.
const studioVoices = [
  ('mari', 'Mari'),
  ('liivika', 'Vesta'),
  ('tambet', 'Albert'),
  ('kalev', 'Kalev'),
];

/// Offers the offline voice, and says what is used until then.
class VoicePanel extends StatefulWidget {
  final RadaTokens tokens;
  final L10n l;
  final PiperVoice voice;

  /// Nothing to see once the voice is there, for screens that only need it.
  final bool onlyIfMissing;
  final VoidCallback? onInstalled;

  const VoicePanel({
    super.key,
    required this.tokens,
    required this.l,
    this.voice = const PiperVoice(),
    this.onlyIfMissing = false,
    this.onInstalled,
  });

  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<VoicePanel> {
  bool? _there;
  double? _part;
  String? _error;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    final there = await widget.voice.installed();
    if (mounted) setState(() => _there = there);
  }

  Future<void> _install() async {
    setState(() {
      _part = 0;
      _error = null;
    });
    try {
      await widget.voice.install(onProgress: (p) {
        // A step a percent is enough to draw.
        if (mounted && (p - (_part ?? 0) >= .01 || p == 1)) {
          setState(() => _part = p);
        }
      });
      widget.onInstalled?.call();
    } catch (_) {
      _error = widget.l.t('The download did not finish. Try again.',
          'Allalaadimine katkes. Proovi uuesti.');
    }
    _part = null;
    await _look();
  }

  Future<void> _remove() async {
    RadaTts.release();
    await widget.voice.remove();
    await _look();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final small = TextStyle(color: widget.tokens.textSecondary, fontSize: 12);
    final there = _there;
    if (there == null || (there && widget.onlyIfMissing)) {
      return const SizedBox();
    }
    final part = _part;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (part != null) ...[
        Text(l.t('Downloading the voice… ${(part * 100).round()}%',
            'Laen häält alla… ${(part * 100).round()}%')),
        const SizedBox(height: 4),
        LinearProgressIndicator(value: part),
      ] else if (there)
        Row(children: [
          Icon(Icons.check_circle, size: 18, color: widget.tokens.success),
          const SizedBox(width: 8),
          Expanded(
              child: Text(l.t('Offline voice installed',
                  'Võrguta hääl on olemas'))),
          IconButton(
              tooltip: l.t('Remove the offline voice', 'Eemalda hääl'),
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: _remove),
        ])
      else ...[
        FilledButton.tonalIcon(
          icon: const Icon(Icons.download, size: 18),
          label: Text('${l.t('Get the offline voice', 'Lae hääl')} '
              '(${PiperVoice.megabytes} MB)'),
          onPressed: _install,
        ),
        const SizedBox(height: 4),
        Text(
            l.t('Speaks at once and without internet. Until then Rada asks the University of Tartu, which can be slow or not answer.',
                'Räägib kohe ja ilma internetita.'),
            style: small),
      ],
      if (_error != null)
        Text(_error!, style: TextStyle(color: widget.tokens.warning)),
      if (there)
        Text(
            'Piper · Speech corpus of Estonian news sentences, '
            'University of Tartu (CC BY) · eSpeak NG (GPL)',
            style: small),
    ]);
  }
}
