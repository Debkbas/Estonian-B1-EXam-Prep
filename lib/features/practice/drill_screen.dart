import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/mistake_repo.dart';
import '../../domain/l10n.dart';
import '../../domain/mistakes.dart';
import '../../domain/study_clock.dart';
import '../../theme/tokens.dart';
import '../shared/study_watch.dart';
import 'mistakes_screen.dart' show aboutKind;

/// A few of the learner's own sentences, to get right this time.
class DrillScreen extends StatefulWidget {
  final MistakeRepo repo;
  final List<Mistake> drills;
  final RadaTokens tokens;
  final L10n l;
  final Random? random;
  final StudyClock? clock;
  const DrillScreen(
      {super.key,
      required this.repo,
      required this.drills,
      required this.tokens,
      required this.l,
      this.random,
      this.clock});

  @override
  State<DrillScreen> createState() => _DrillScreenState();
}

class _DrillScreenState extends State<DrillScreen> {
  late final _random = widget.random ?? Random();
  late Drill _drill = _mistake.drill(_random);
  final _text = TextEditingController();
  final _focus = FocusNode();
  final List<int> _picked = [];
  late final _clock = widget.clock ?? StudyClock();
  bool _busy = false;
  int _index = 0;
  int _right = 0;

  /// Null until answered.
  bool? _ok;

  Mistake get _mistake => widget.drills[_index];
  bool get _finished => _index >= widget.drills.length;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _given => switch (_drill) {
        OrderDrill(:final words) => [for (final i in _picked) words[i]].join(' '),
        _ => _text.text,
      };

  bool get _ready => switch (_drill) {
        OrderDrill(:final words) => _picked.length == words.length,
        _ => _text.text.trim().isNotEmpty,
      };

  void _check() {
    if (!_ready || _ok != null) return;
    final right = switch (_drill) {
      GapDrill(:final missing) => missing,
      Drill(:final answer) => answer,
    };
    setState(() => _ok = sameAnswer(_given, right));
    _focus.unfocus();
  }

  /// A second tap must not answer the next one too.
  Future<void> _once(Future<void> Function() save) async {
    if (_busy || _ok == null) return;
    _busy = true;
    try {
      await save();
    } finally {
      _busy = false;
    }
  }

  Future<void> _next({bool? as}) => _once(() async {
        final ok = as ?? _ok!;
        await widget.repo.answer(_mistake, ok);
        await _go(ok);
      });

  Future<void> _log({bool whole = false}) => widget.repo.repo.logActivity(
      max(1, (_clock.seconds / 60).round()), 'vocab',
      detail: whole ? {'mistakes': widget.drills.length} : null);

  Future<void> _go(bool ok) async {
    if (ok) _right++;
    if (_index + 1 >= widget.drills.length) {
      await _log(whole: true);
    }
    if (!mounted) return;
    setState(() {
      _index++;
      _ok = null;
      _picked.clear();
      _text.clear();
      if (!_finished) _drill = _mistake.drill(_random);
    });
  }

  Future<void> _dismiss() => _once(() async {
        await widget.repo.setDismissed(_mistake, true);
        await _go(false);
      });

  void _letter(String c) {
    final v = _text.value;
    final at = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    _text.value = TextEditingValue(
        text: v.text.replaceRange(at.start, at.end, c),
        selection: TextSelection.collapsed(offset: at.start + 1));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    return PopScope(
      // The minutes count, but only a whole sitting ticks off today's plan.
      onPopInvokedWithResult: (popped, _) {
        if (popped && !_finished && _index > 0) _log();
      },
      child: StudyWatch(clock: _clock, child: _page(t, l)),
    );
  }

  Widget _page(RadaTokens t, L10n l) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_finished
            ? l.t('Done', 'Valmis')
            : '${_index + 1}/${widget.drills.length} · ${l.t('My mistakes', 'Minu vead')}'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: _finished ? _summary(t, l) : _exercise(t, l),
          ),
        ),
      ),
    );
  }

  List<Widget> _summary(RadaTokens t, L10n l) => [
        const SizedBox(height: 24),
        Icon(Icons.check_circle, size: 48, color: t.success),
        const SizedBox(height: 12),
        Text(
            l.t('$_right of ${widget.drills.length} right',
                'Õigeid: $_right/${widget.drills.length}'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
            l.t('What was right comes back in a few days, the rest tomorrow.',
                'Õiged tulevad tagasi mõne päeva pärast, ülejäänud homme.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.textSecondary)),
        const SizedBox(height: 16),
        Center(
          child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.short('Close', 'Sulge'))),
        ),
      ];

  List<Widget> _exercise(RadaTokens t, L10n l) {
    final big = TextStyle(fontSize: 19, height: 1.5, color: t.textPrimary);
    final small = TextStyle(color: t.textSecondary, fontSize: 13);
    final kind = aboutKind(_mistake.kind, l);
    final ok = _ok;
    final reason = _mistake.correction.reason;
    return [
      Text(kind.title, style: TextStyle(color: t.accent)),
      const SizedBox(height: 12),
      ...switch (_drill) {
        GapDrill(:final before, :final after, :final wrong) => [
            Text.rich(
                TextSpan(children: [
                  TextSpan(text: before),
                  TextSpan(
                      text: '_____',
                      style: TextStyle(color: t.accent)),
                  TextSpan(text: after),
                ]),
                style: big),
            Text(
                wrong.isEmpty
                    ? l.t('You left a word out here', 'Siit jäi sõna puudu')
                    : l.t('You wrote: $wrong', 'Sina kirjutasid: $wrong'),
                style: small),
            const SizedBox(height: 12),
            ..._field(t, l),
          ],
        RewriteDrill(:final wrong) => [
            Text(l.t('Write this correctly:', 'Kirjuta õigesti:'), style: small),
            Text(wrong, style: big),
            const SizedBox(height: 12),
            ..._field(t, l),
          ],
        OrderDrill(:final words) => [
            Text(l.t('Put the words in order:', 'Pane sõnad järjekorda:'),
                style: small),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 56),
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: t.surfaceAlt,
                  borderRadius: BorderRadius.circular(t.radius)),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final i in _picked)
                  ActionChip(
                      label: Text(words[i]),
                      onPressed: ok != null
                          ? null
                          : () => setState(() => _picked.remove(i))),
              ]),
            ),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (i, w) in words.indexed)
                if (!_picked.contains(i))
                  ActionChip(
                      label: Text(w),
                      onPressed: () => setState(() => _picked.add(i))),
            ]),
          ],
      },
      const SizedBox(height: 16),
      if (ok == null)
        FilledButton(
            onPressed: _ready ? _check : null,
            child: Text(l.short('Check', 'Kontrolli')))
      else ...[
        Row(children: [
          Icon(ok ? Icons.check_circle : Icons.cancel,
              semanticLabel: ok ? l.one('right', 'õige') : l.one('wrong', 'vale'),
              color: ok ? t.success : t.warning),
          const SizedBox(width: 8),
          Expanded(child: Text(_drill.answer, style: big)),
        ]),
        const SizedBox(height: 8),
        if (reason.isNotEmpty && !reason.contains('→'))
          Text(reason, style: TextStyle(color: t.textPrimary)),
        Text(kind.rule, style: small),
        if (!_mistake.verified)
          Text(
              l.t('This correction was automatic and may be wrong.',
                  'See parandus on automaatne ja võib olla vale.'),
              style: TextStyle(color: t.warning, fontSize: 13)),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: _next, child: Text(l.short('Next', 'Edasi'))),
        Wrap(alignment: WrapAlignment.center, children: [
          if (!ok)
            TextButton(
                onPressed: () => _next(as: true),
                child: Text(l.t('Mine was right too', 'Minu oma sobib ka'))),
          TextButton(
              onPressed: _dismiss,
              child: Text(l.t('Not a mistake: remove',
                  'See polnud viga: eemalda'))),
        ]),
      ],
    ];
  }

  List<Widget> _field(RadaTokens t, L10n l) => [
        TextField(
          controller: _text,
          focusNode: _focus,
          autofocus: true,
          enabled: _ok == null,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) {
            _clock.touch();
            setState(() {});
          },
          onSubmitted: (_) => _check(),
          decoration: const InputDecoration(
              border: OutlineInputBorder(), isDense: true),
        ),
        // For keyboards without Estonian letters.
        if (_ok == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              for (final c in ['õ', 'ä', 'ö', 'ü'])
                SizedBox(
                  width: 48,
                  height: 48,
                  child: TextButton(
                      onPressed: () => _letter(c), child: Text(c)),
                ),
            ]),
          ),
      ];
}
