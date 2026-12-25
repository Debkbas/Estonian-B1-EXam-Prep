import 'package:material_ui/material_ui.dart';

import '../../domain/l10n.dart';

/// Asks before going back throws away what is on the screen.
class LeaveGuard extends StatelessWidget {
  /// Whether there is anything to lose.
  final bool unsaved;
  final L10n l;

  /// Written text instead of answers.
  final bool text;
  final VoidCallback? onLeave;
  final Widget child;
  const LeaveGuard(
      {super.key,
      required this.unsaved,
      required this.l,
      this.text = false,
      this.onLeave,
      required this.child});

  Future<void> _ask(BuildContext context) async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(text
            ? l.t('Leave without saving?', 'Kas lahkud salvestamata?')
            : l.t('Leave without a result?', 'Kas lahkud tulemuseta?')),
        content: Text(text
            ? l.t('What you have written will be lost.',
                'Kirjutatud tekst kaob.')
            : l.t('Your answers will be lost.', 'Vastused kaovad.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l.short('Leave', 'Lahku'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.short('Keep going', 'Jätka'))),
        ],
      ),
    );
    if (leave != true || !context.mounted) return;
    onLeave?.call();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !unsaved,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _ask(context);
        },
        child: child,
      );
}
