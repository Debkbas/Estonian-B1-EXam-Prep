import 'package:material_ui/material_ui.dart';

import '../../data/repo.dart';
import '../../domain/l10n.dart';
import '../../domain/reminder.dart';
import '../../services/day_status.dart';

const defaultReminder = (hour: 19, minute: 0);

/// Phone: the daily reminder. Mac: the streak in the menu bar.
class DaySettings extends StatefulWidget {
  final Repo repo;
  final L10n l;
  final Reminders? reminders;
  final StreakBar? menuBar;

  /// Puts the new choice into effect.
  final Future<void> Function() onChanged;

  const DaySettings({
    super.key,
    required this.repo,
    required this.l,
    required this.reminders,
    required this.menuBar,
    required this.onChanged,
  });

  @override
  State<DaySettings> createState() => _DaySettingsState();
}

class _DaySettingsState extends State<DaySettings> {
  ClockTime? _reminder;
  bool _menuBar = true;
  bool _refused = false;

  @override
  void initState() {
    super.initState();
    () async {
      final at = parseClock(await widget.repo.getSetting('reminder'));
      final bar = await widget.repo.getSetting('menu_bar') != '0';
      if (mounted) {
        setState(() {
          _reminder = at;
          _menuBar = bar;
        });
      }
    }();
  }

  Future<void> _setReminder(ClockTime? at) async {
    if (at != null && !await widget.reminders!.allowed()) {
      if (mounted) setState(() => _refused = true);
      return;
    }
    await widget.repo.setSetting('reminder', at == null ? '' : clockString(at));
    if (mounted) {
      setState(() {
        _reminder = at;
        _refused = false;
      });
    }
    await widget.onChanged();
  }

  Future<void> _pickTime() async {
    final now = _reminder!;
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: now.hour, minute: now.minute));
    if (t != null) await _setReminder((hour: t.hour, minute: t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final at = _reminder;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.reminders != null) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.t('Daily reminder', 'Igapäevane meeldetuletus')),
          subtitle: Text(l.t('Not on days when you have met your goal',
              'Mitte siis, kui siht on täis')),
          value: at != null,
          onChanged: (on) => _setReminder(on ? defaultReminder : null),
        ),
        if (at != null)
          OutlinedButton.icon(
            icon: const Icon(Icons.schedule, size: 18),
            label: Text(l.t('Around ${clockString(at)}',
                'Umbes ${clockString(at)}')),
            onPressed: _pickTime,
          ),
        if (_refused)
          Text(
              l.t('Notifications are blocked. Allow them for Rada in your phone\'s settings, then try again.',
                  'Teavitused on keelatud. Luba need telefoni seadetes.'),
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
      if (widget.menuBar != null)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.t('Streak in the menu bar', 'Seeria menüüribal')),
          subtitle: Text(l.t(
              'Rada keeps running when you close its window',
              'Rada töötab edasi, kui akna sulged')),
          value: _menuBar,
          onChanged: (on) async {
            await widget.repo.setSetting('menu_bar', on ? '1' : '0');
            if (mounted) setState(() => _menuBar = on);
            await widget.onChanged();
          },
        ),
    ]);
  }
}
