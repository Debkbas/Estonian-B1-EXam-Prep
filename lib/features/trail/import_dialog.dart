import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../domain/l10n.dart';
import '../../services/export_service.dart';
import '../../services/import_service.dart';

/// Shows what [text] would change and imports it after a yes. Pops with the
/// plan once it has been carried out.
class ImportDialog extends StatefulWidget {
  final RadaDb db;
  final L10n l;
  final String text;
  final DataFiles files;

  const ImportDialog(
      {super.key,
      required this.db,
      required this.l,
      required this.text,
      required this.files});

  @override
  State<ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<ImportDialog> {
  ImportPlan? _plan;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final l = widget.l;
    try {
      final plan = await planImport(widget.db, widget.text);
      if (mounted) setState(() => _plan = plan);
    } on ImportException catch (e) {
      if (!mounted) return;
      setState(() => _error = switch (e.trouble) {
            ImportTrouble.notRada => l.t('This is not a Rada export.',
                'See pole Rada ekspordifail.'),
            ImportTrouble.newerVersion => l.t(
                'This file comes from a newer Rada. Update this app first.',
                'Fail on uuemast Radast. Uuenda enne rakendust.'),
            ImportTrouble.damaged => l.t(
                'This file is damaged or incomplete. Nothing was changed.',
                'Fail on vigane. Midagi ei muudetud.'),
          });
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      // A way back, before anything changes.
      await widget.files.save(await exportJson(widget.db));
      await _plan!.apply();
      if (mounted) Navigator.pop(context, _plan);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            '${widget.l.t('Nothing was imported', 'Midagi ei imporditud')}: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final p = _plan;
    final d = p?.exportedAt;
    return AlertDialog(
      scrollable: true,
      title: Text(l.t('Import my data', 'Impordi andmed')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_error != null)
            Text(_error!)
          else if (p == null)
            const LinearProgressIndicator()
          else ...[
            Text(
                '${l.t('Export from', 'Eksporditud')} ${d!.day}.${d.month}.${d.year}',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (p.isEmpty)
              Text(l.t('You already have everything in this file.',
                  'Kõik selle faili andmed on juba olemas.'))
            else ...[
              if (p.added > 0)
                Text('${p.added} ${l.t('new entries', 'uut kirjet')}'),
              if (p.newer > 0)
                Text(
                    '${p.newer} ${l.t('newer than yours', 'uuemat kui sinu omad')}'),
              if (p.settings.isNotEmpty)
                Text(l.t('Your settings, such as the daily goal',
                    'Seaded, näiteks päevane siht')),
              const SizedBox(height: 12),
              Text(
                l.t('Nothing else is changed. A backup of this device is saved first. Keys and recordings are not in the file.',
                    'Muud ei muudeta. Enne salvestatakse varukoopia. Võtmeid ja salvestisi failis pole.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(p != null && !p.isEmpty && _error == null
              ? l.short('Cancel', 'Loobu')
              : l.short('Close', 'Sulge')),
        ),
        if (p != null && !p.isEmpty && _error == null)
          FilledButton(
            onPressed: _busy ? null : _import,
            child: Text(l.short('Import', 'Impordi')),
          ),
      ],
    );
  }
}
