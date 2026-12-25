import 'package:material_ui/material_ui.dart';

import '../../data/repo.dart';
import '../../domain/hub.dart';
import '../../domain/l10n.dart';
import '../../theme/tokens.dart';
import 'hub_client.dart';
import 'hub_server.dart';
import 'speech_config.dart';

/// Mac: "Let my phone use this Mac", the pairing code and paired phones.
class HubServerPanel extends StatelessWidget {
  final HubServer hub;
  final RadaTokens tokens;
  final L10n l;
  const HubServerPanel(
      {super.key, required this.hub, required this.tokens, required this.l});

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(color: tokens.textSecondary, fontSize: 13);
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.t('Let my phone use this Mac', 'Luba telefonil kasutada')),
            subtitle: Text(
                l.t('For speech on your phone. Use it on your home Wi-Fi: the sound is not encrypted on the way.',
                    'Kõne telefonis, ainult koduses võrgus.'),
                style: small),
            value: hub.running,
            onChanged: hub.setOn,
          ),
          if (hub.error != null)
            Text(hub.error!, style: TextStyle(color: tokens.error)),
          if (hub.running) ...[
            if (hub.code case final code?) ...[
              Text(l.t('Code for your phone', 'Kood telefoni jaoks'),
                  style: small),
              SelectableText(
                  '${code.substring(0, 3)} ${code.substring(3)}',
                  style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()])),
              Text(
                  l.t('On the phone: Speech studio → settings → Pair with a Mac. Works once, for 10 minutes.',
                      'Telefonis: Kõnestuudio → seaded → Seo Maciga.'),
                  style: small),
              if (hub.addresses.isNotEmpty)
                Text(
                    '${l.t('If the phone cannot find this Mac', 'Kui telefon ei leia')}: ${hub.addresses.join(', ')}',
                    style: small),
            ] else
              OutlinedButton(
                onPressed: hub.newCode,
                child: Text(l.short('Pair a phone', 'Seo telefon')),
              ),
            if (hub.outdatedPhone)
              Text(
                  l.t('That phone has an older Rada. Update Rada on the phone, then pair it again.',
                      'Selles telefonis on vanem Rada. Uuenda Rada telefonis ja seo siis uuesti.'),
                  style: small.copyWith(color: tokens.warning)),
            for (final d in hub.devices)
              Row(children: [
                const Icon(Icons.smartphone, size: 18),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(
                        '${d.name} · ${d.pairedAt.day}.${d.pairedAt.month}.${d.pairedAt.year}${d.key == null ? ' · ${l.t('pair again', 'seo uuesti')}' : ''}')),
                IconButton(
                  tooltip: l.t('Remove', 'Eemalda'),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => hub.remove(d),
                ),
              ]),
          ],
        ],
      ),
    );
  }
}

/// Phone: pair with a Mac, or see whether the paired one can be reached.
class HubClientPanel extends StatefulWidget {
  final Repo repo;
  final SpeechConfig config;
  final RadaTokens tokens;
  final L10n l;
  final Discover discover;

  const HubClientPanel({
    super.key,
    required this.repo,
    required this.config,
    required this.tokens,
    required this.l,
    this.discover = discoverHubs,
  });

  @override
  State<HubClientPanel> createState() => _HubClientPanelState();
}

class _HubClientPanelState extends State<HubClientPanel> {
  ({bool stt, bool llm})? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final hub = widget.config.hub;
    if (hub == null) return;
    setState(() => _status = _error = null);
    try {
      final s = await hub.status();
      if (mounted) setState(() => _status = s);
    } catch (e) {
      if (mounted) setState(() => _error = hubMessage(e, widget.l));
    }
  }

  Future<void> _pair() async {
    final link = await showDialog<HubLink>(
      context: context,
      builder: (_) => PairDialog(
          repo: widget.repo, l: widget.l, discover: widget.discover),
    );
    if (link == null) return;
    await widget.config.setHub(widget.repo, link);
    if (mounted) _check();
  }

  Future<void> _unpair() async {
    final hub = widget.config.hub!;
    await widget.config.setHub(widget.repo, null);
    if (mounted) setState(() => _status = _error = null);
    // Best effort: the Mac can also remove the phone by itself.
    hub.unpair().ignore();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final hub = widget.config.hub;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    final s = _status;

    if (hub == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            l.t('Your Mac can turn your speech into text while you are at home.',
                'Mac muudab kodus sinu kõne tekstiks.'),
            style: small),
        const SizedBox(height: 4),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.laptop_mac, size: 18),
          label: Text(l.short('Pair with a Mac', 'Seo Maciga')),
          onPressed: _pair,
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(
            _error != null
                ? Icons.cloud_off
                : s == null
                    ? Icons.hourglass_empty
                    : Icons.check_circle,
            size: 18,
            color: s != null ? t.success : t.textSecondary),
        const SizedBox(width: 8),
        Expanded(child: Text(hub.link.name)),
        IconButton(
          tooltip: l.t('Check again', 'Kontrolli uuesti'),
          icon: const Icon(Icons.refresh, size: 20),
          onPressed: s == null && _error == null ? null : _check,
        ),
      ]),
      Text(
          _error ??
              (s == null
                  ? l.t('Looking for your Mac…', 'Otsin Maci…')
                  : [
                      s.stt
                          ? l.t('Whisper is ready', 'Whisper töötab')
                          : l.t('Connected, but Whisper is not running on the Mac',
                              'Ühendatud, aga Whisper ei tööta'),
                      if (s.llm)
                        l.t('LM Studio is ready', 'LM Studio töötab'),
                    ].join('\n')),
          style: small.copyWith(
              color: _error != null || s?.stt == false ? t.warning : null)),
      Row(children: [
        TextButton(
            onPressed: _pair,
            child: Text(l.short('Pair again', 'Seo uuesti'))),
        TextButton(
            onPressed: _unpair, child: Text(l.short('Unpair', 'Eemalda'))),
      ]),
    ]);
  }
}

class PairDialog extends StatefulWidget {
  final Repo repo;
  final L10n l;
  final Discover discover;
  const PairDialog(
      {super.key,
      required this.repo,
      required this.l,
      this.discover = discoverHubs});

  @override
  State<PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<PairDialog> {
  final _code = TextEditingController();
  final _address = TextEditingController();
  List<FoundHub>? _found;
  FoundHub? _chosen;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _code.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _found = _chosen = null);
    List<FoundHub> found;
    try {
      found = await widget.discover();
    } catch (_) {
      found = const [];
    }
    if (!mounted) return;
    setState(() {
      _found = found;
      _chosen = found.firstOrNull;
    });
  }

  String get _digits => _code.text.replaceAll(RegExp(r'\D'), '');

  ({String host, int port})? get _target => _chosen != null
      ? (host: _chosen!.host, port: _chosen!.port)
      : parseHubAddress(_address.text);

  Future<void> _pair() async {
    final target = _target!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var self = await widget.repo.getSetting('hub_self') ?? '';
      if (self.isEmpty) {
        self = randomKey().substring(0, 32);
        await widget.repo.setSetting('hub_self', self);
      }
      final link = await pairWithHub(
          host: target.host,
          port: target.port,
          code: _digits,
          device: self,
          deviceName: 'Rada phone');
      if (mounted) Navigator.pop(context, link);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = hubMessage(e, widget.l);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final found = _found;
    return AlertDialog(
      scrollable: true,
      title: Text(l.t('Pair with a Mac', 'Seo Maciga')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.t(
              'On the Mac: Speech studio → settings → Let my phone use this Mac.',
              'Macis: Kõnestuudio → seaded → Luba telefonil kasutada.')),
          const SizedBox(height: 12),
          if (found == null) ...[
            Text(l.t('Looking on your Wi-Fi…', 'Otsin võrgust…')),
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ] else ...[
            for (final f in found)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_chosen == f
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked),
                title: Text(f.name),
                subtitle: Text(f.host),
                onTap: () => setState(() => _chosen = f),
              ),
            if (found.isEmpty) ...[
              Text(l.t(
                  'No Mac found. Type the address the Mac shows, or search again.',
                  'Maci ei leitud. Kirjuta aadress või otsi uuesti.')),
              const SizedBox(height: 8),
              TextField(
                controller: _address,
                keyboardType: TextInputType.url,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                    labelText: l.t('Address', 'Aadress'),
                    hintText: '192.168.1.20:$hubPort',
                    border: const OutlineInputBorder(),
                    isDense: true),
              ),
            ],
            TextButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l.short('Search again', 'Otsi uuesti')),
              onPressed: _busy ? null : _search,
            ),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: l.t('6-digit code', '6-kohaline kood'),
                border: const OutlineInputBorder(),
                isDense: true),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.short('Cancel', 'Loobu'))),
        FilledButton(
          onPressed: _busy || _digits.length != 6 || _target == null
              ? null
              : _pair,
          child: Text(l.short('Pair', 'Seo')),
        ),
      ],
    );
  }
}
