import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/forms_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/study_clock.dart';
import '../../domain/word_forms.dart';
import '../../theme/tokens.dart';
import '../shared/study_watch.dart';

/// Write the forms of a few words from the deck.
class FormsScreen extends StatefulWidget {
  final FormsRepo repo;
  final RadaTokens tokens;
  final L10n l;
  final StudyClock? clock;
  const FormsScreen(
      {super.key, required this.repo, required this.tokens, required this.l, this.clock});

  @override
  State<FormsScreen> createState() => _FormsScreenState();
}

class _FormsScreenState extends State<FormsScreen> {
  List<FormsItem>? _items;
  final _fields = List.generate(3, (_) => TextEditingController());
  final _focus = List.generate(3, (_) => FocusNode());
  late final _clock = widget.clock ?? StudyClock();
  int _index = 0, _right = 0;
  bool _checked = false, _busy = false;

  FormsItem get _item => _items![_index];
  bool _ok(int i) => formRight(_fields[i].text, _item.forms.forms[i]);

  @override
  void initState() {
    super.initState();
    widget.repo.today().then((items) {
      if (!mounted) return;
      setState(() => _items = items);
      _focusFirst();
    });
  }

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  void _focusFirst() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _items!.isNotEmpty) _focus[0].requestFocus();
      });

  void _submit(int i) {
    if (i + 1 < _item.forms.forms.length) {
      _focus[i + 1].requestFocus();
    } else {
      _check();
    }
  }

  void _check() {
    FocusScope.of(context).unfocus();
    setState(() => _checked = true);
  }

  int get _minutes => max(1, (_clock.seconds / 60).round());

  Future<void> _next() async {
    if (_busy || !_checked) return;
    _busy = true;
    final right =
        [for (var i = 0; i < _item.forms.forms.length; i++) _ok(i)]
            .every((ok) => ok);
    final last = _index + 1 >= _items!.length;
    try {
      await widget.repo.answer(_item, right);
      if (last) {
        await widget.repo.repo
            .logActivity(_minutes, 'vocab', detail: {'forms': _items!.length});
      }
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    setState(() {
      if (right) _right++;
      _index++;
      _checked = false;
      for (final c in _fields) {
        c.clear();
      }
    });
    if (!last) _focusFirst();
  }

  void _letter(String c) {
    final i = _focus.indexWhere((f) => f.hasFocus);
    if (i < 0) return;
    final v = _fields[i].value;
    final at = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    _fields[i].value = TextEditingValue(
        text: v.text.replaceRange(at.start, at.end, c),
        selection: TextSelection.collapsed(offset: at.start + 1));
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final items = _items;
    final title = l.t('Word forms', 'Sõnavormid');
    return PopScope(
      // The minutes count, but only a whole sitting ticks off today's plan.
      onPopInvokedWithResult: (popped, _) {
        if (popped && _index > 0 && _index < _items!.length) {
          widget.repo.repo.logActivity(_minutes, 'vocab');
        }
      },
      child: StudyWatch(clock: _clock, child: _page(title, items)),
    );
  }

  Widget _page(String title, List<FormsItem>? items) {
    return Scaffold(
      appBar: AppBar(
          title: Text(items == null || _index >= items.length
              ? title
              : '${_index + 1}/${items.length} · $title')),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: items.isEmpty
                        ? _empty()
                        : _index >= items.length
                            ? _summary()
                            : _exercise()),
              ),
            ),
    );
  }

  List<Widget> _message(IconData icon, String title, String detail) => [
        const SizedBox(height: 24),
        Icon(icon, size: 48, color: widget.tokens.success),
        const SizedBox(height: 12),
        Text(title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(detail,
            textAlign: TextAlign.center,
            style: TextStyle(color: widget.tokens.textSecondary)),
        const SizedBox(height: 16),
        Center(
          child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(widget.l.short('Close', 'Sulge'))),
        ),
      ];

  List<Widget> _empty() => _message(
      Icons.style_outlined,
      widget.l.t('Nothing to practise now', 'Praegu pole midagi harjutada'),
      widget.l.t('Words come here once you have met them in your deck.',
          'Siia tulevad sõnad, mida oled juba kaartidega õppinud.'));

  List<Widget> _summary() => _message(
      Icons.check_circle,
      widget.l.t('$_right of ${_items!.length} right',
          'Õigeid: $_right/${_items!.length}'),
      widget.l.t('What was wrong comes back tomorrow, the rest later.',
          'Valed tulevad tagasi homme, ülejäänud hiljem.'));

  List<Widget> _exercise() {
    final t = widget.tokens;
    final l = widget.l;
    final f = _item.forms;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    return [
      Text(f.word,
          style: Theme.of(context)
              .textTheme
              .headlineMedium
              ?.copyWith(fontWeight: FontWeight.w600)),
      Text(_item.en, style: TextStyle(color: t.textSecondary)),
      const SizedBox(height: 16),
      for (final (i, ask) in f.asks(l).indexed) ...[
        Text(ask, style: small),
        const SizedBox(height: 4),
        if (!_checked)
          TextField(
            controller: _fields[i],
            focusNode: _focus[i],
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: i + 1 < f.forms.length
                ? TextInputAction.next
                : TextInputAction.done,
            onChanged: (_) => _clock.touch(),
            onSubmitted: (_) => _submit(i),
            decoration: const InputDecoration(
                border: OutlineInputBorder(), isDense: true),
          )
        else
          Row(children: [
            Icon(_ok(i) ? Icons.check_circle : Icons.cancel,
                size: 20,
                semanticLabel:
                    _ok(i) ? l.one('right', 'õige') : l.one('wrong', 'vale'),
                color: _ok(i) ? t.success : t.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: f.forms[i].join(' / '),
                    style: const TextStyle(fontSize: 18)),
                if (!_ok(i) && _fields[i].text.trim().isNotEmpty) ...[
                  const TextSpan(text: '   '),
                  TextSpan(
                      text: _fields[i].text.trim(),
                      style: small.copyWith(
                          decoration: TextDecoration.lineThrough)),
                ],
              ])),
            ),
          ]),
        const SizedBox(height: 12),
      ],
      if (!_checked)
        SizedBox(
          width: double.infinity,
          child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
          for (final c in ['õ', 'ä', 'ö', 'ü'])
            SizedBox(
              width: 48,
              height: 48,
              // Must not take the focus from the field it types into.
              child: ExcludeFocus(
                child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => _letter(c), child: Text(c)),
              ),
            ),
          ]),
          FilledButton(
              onPressed: _check, child: Text(l.short('Check', 'Kontrolli'))),
        ]))
      else
        FilledButton(onPressed: _next, child: Text(l.short('Next', 'Edasi'))),
    ];
  }
}
