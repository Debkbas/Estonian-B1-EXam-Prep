import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../domain/full_mock.dart';
import '../../domain/l10n.dart';
import '../../domain/mock_time.dart';
import '../../domain/writing_tasks.dart';
import '../../theme/tokens.dart';

typedef WritingResult = ({
  List<({String task, String text})> texts,
  int seconds
});

/// The writing part of a full mock: a message and a letter in 35 minutes, no
/// help. Checking comes afterwards.
class WritingMockScreen extends StatefulWidget {
  final RadaTokens tokens;
  final L10n l;
  final Random? random;
  const WritingMockScreen(
      {super.key, required this.tokens, required this.l, this.random});

  @override
  State<WritingMockScreen> createState() => _WritingMockScreenState();
}

class _WritingMockScreenState extends State<WritingMockScreen> {
  late final _random = widget.random ?? Random();
  late final _tasks = [
    messageTasks[_random.nextInt(messageTasks.length)],
    letterTasks[_random.nextInt(letterTasks.length)],
  ];
  final _texts = [TextEditingController(), TextEditingController()];
  final _watch = Stopwatch()..start();
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    for (final c in _texts) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _empty => _texts.every((c) => c.text.trim().isEmpty);

  void _hand() => Navigator.of(context).pop<WritingResult>((
        texts: [
          for (final (i, c) in _texts.indexed)
            (task: _tasks[i].$1, text: c.text.trim())
        ],
        seconds: _watch.elapsed.inSeconds,
      ));

  Future<void> _askToLeave() async {
    final l = widget.l;
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.t('Stop writing?', 'Kas lõpetad kirjutamise?')),
        content: Text(l.t('Without handing in, your texts will be lost.',
            'Kui sa ei esita, siis tekstid kaovad.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l.short('Discard', 'Kustuta'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l.short('Hand in', 'Esita'))),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    choice ? _hand() : Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final left = writingLimit.inSeconds - _watch.elapsed.inSeconds;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        _empty ? Navigator.of(context).pop() : _askToLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.t('Writing', 'Kirjutamine')),
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text(
                    left >= 0
                        ? minutesSeconds(left)
                        : '+${minutesSeconds(-left)}',
                    style: TextStyle(
                        color: left < 60 ? t.warning : t.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 18)),
              ),
            ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _task(t, l, 0, 50),
                  const SizedBox(height: 20),
                  _task(t, l, 1, 100),
                  const SizedBox(height: 16),
                  if (left < 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                          l.t('Time is up. In the real exam your paper would be collected now.',
                              'Aeg on läbi. Päris eksamil korjatakse tööd kokku.'),
                          style: TextStyle(color: t.warning)),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check),
                      label: Text(l.short('Hand in', 'Esita')),
                      onPressed: _empty ? null : _hand,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _task(RadaTokens t, L10n l, int i, int length) {
    final count = _texts[i]
        .text
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    // Estonian only: in the exam nobody translates the task.
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${i + 1}. ${_tasks[i].$1}',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      TextField(
        controller: _texts[i],
        minLines: i == 0 ? 5 : 9,
        maxLines: null,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      const SizedBox(height: 4),
      Text(l.t('$count of about $length words', '$count / umbes $length sõna'),
          style: TextStyle(
              fontSize: 13,
              color: count >= length * .8 && count <= length * 1.3
                  ? t.success
                  : t.textSecondary)),
    ]);
  }
}
