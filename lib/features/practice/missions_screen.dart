import 'package:material_ui/material_ui.dart';

import '../../data/practice_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/missions.dart';
import '../../theme/tokens.dart';
import '../speech/speech_config.dart';
import 'mission_screen.dart';

IconData missionIcon(Mission m) => switch (m.icon) {
      'cafe' => Icons.local_cafe_outlined,
      'shop' => Icons.storefront,
      'pharmacy' => Icons.local_pharmacy_outlined,
      'phone' => Icons.call_outlined,
      'people' => Icons.waving_hand_outlined,
      'cut' => Icons.content_cut,
      'parcel' => Icons.inventory_2_outlined,
      'repair' => Icons.build_outlined,
      'directions' => Icons.signpost_outlined,
      'work' => Icons.work_outline,
      _ => Icons.edit_location_alt_outlined,
    };

/// Things to do in Estonian outside the app.
class MissionsScreen extends StatefulWidget {
  final PracticeRepo repo;
  final RadaTokens tokens;
  final L10n l;
  final SpeechConfig? config;
  final Speaker? speaker;
  const MissionsScreen(
      {super.key,
      required this.repo,
      required this.tokens,
      required this.l,
      this.config,
      this.speaker});

  @override
  State<MissionsScreen> createState() => _MissionsScreenState();
}

class _MissionsScreenState extends State<MissionsScreen> {
  final _own = TextEditingController();
  List<MissionState>? _all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final all = await widget.repo.missions();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _open(Mission m) async {
    final deleted = await Navigator.of(context).push(MaterialPageRoute<bool>(
        builder: (_) => MissionScreen(
            repo: widget.repo,
            mission: m,
            tokens: widget.tokens,
            l: widget.l,
            config: widget.config,
            speaker: widget.speaker)));
    await _load();
    if (deleted != true || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(widget.l.t('Removed “${m.title}”', 'Eemaldatud: ${m.title}')),
        action: SnackBarAction(
          label: widget.l.short('Undo', 'Tagasi'),
          onPressed: () async {
            await widget.repo.deleteOwnMission(m, undo: true);
            await _load();
          },
        ),
      ));
  }

  Future<void> _addOwn() async {
    final text = _own.text.trim();
    if (text.isEmpty) return;
    final m = await widget.repo.addOwnMission(text);
    _own.clear();
    if (mounted) await _open(m);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final all = _all;
    final next = all == null ? null : nextMission(all);
    return Scaffold(
      appBar: AppBar(title: Text(l.t('Missions', 'Missioonid'))),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  Text(
                      l.t('Rehearse here, do it for real, and tell Rada how it went.',
                          'Harjuta siin, tee päriselt ja räägi, kuidas läks.'),
                      style: TextStyle(color: t.textSecondary)),
                  const SizedBox(height: 12),
                  for (final s in all)
                    Card(
                      child: ListTile(
                        leading: Icon(missionIcon(s.mission), color: t.accent),
                        title: Text(missionTitle(s.mission, l)),
                        subtitle: s.done
                            ? Text(l.t('Done for real: ${s.reports.length}×',
                                'Päriselt tehtud: ${s.reports.length}×'))
                            : s.rehearsed
                                ? Text(l.t('Rehearsed. Now for real!',
                                    'Harjutatud. Nüüd päriselt!'))
                                : s == next
                                    ? Text(l.t('Next', 'Järgmine'))
                                    : null,
                        trailing: s.done
                            ? Icon(Icons.check_circle, color: t.success)
                            : const Icon(Icons.chevron_right),
                        onTap: () => _open(s.mission),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(l.t('Your own situation', 'Sinu enda olukord')),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _own,
                        maxLength: 120,
                        onSubmitted: (_) => _addOwn(),
                        decoration: InputDecoration(
                            hintText: l.t('e.g. parents’ evening on Thursday',
                                'nt lastevanemate koosolek'),
                            counterText: '',
                            border: const OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                        tooltip: l.t('Add', 'Lisa'),
                        icon: const Icon(Icons.add),
                        onPressed: _addOwn),
                  ]),
                ]),
              ),
            ),
    );
  }
}
