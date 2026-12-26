import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/repo.dart';
import '../../domain/l10n.dart';
import '../../domain/study_clock.dart';
import '../../theme/tokens.dart';
import '../shared/study_watch.dart';

/// A sitting of questions that are answered by typing one thing.
class TypeDrill<T> extends StatefulWidget {
  final Repo repo;
  final RadaTokens tokens;
  final L10n l;
  final String title, emptyDetail;

  /// Under this name a whole sitting goes into the log, for today's plan.
  final String logged;
  final Future<List<T>> Function() load;
  final bool Function(T item, String typed) right;
  final Future<void> Function(T item, bool right) save;
  final List<Widget> Function(T item, bool checked) question;
  final List<Widget> Function(T item, String typed, bool right) answer;

  /// Called for each item as it comes up.
  final void Function(T item, List<T> next)? onShow;

  /// False while there is nothing to answer yet, e.g. before the sound.
  final bool ready;

  /// Offers to go on without an answer.
  final bool canSkip;

  /// Lets the learner say that another answer was right as well.
  final bool canOverrule;
  final StudyClock? clock;

  const TypeDrill(
      {super.key,
      required this.repo,
      required this.tokens,
      required this.l,
      required this.title,
      required this.emptyDetail,
      required this.logged,
      required this.load,
      required this.right,
      required this.save,
      required this.question,
      required this.answer,
      this.onShow,
      this.ready = true,
      this.canSkip = false,
      this.canOverrule = false,
      this.clock});

  @override
  State<TypeDrill<T>> createState() => _TypeDrillState<T>();
}

class _TypeDrillState<T> extends State<TypeDrill<T>> {
  List<T>? _items;
  final _text = TextEditingController();
  final _focus = FocusNode();
  late final _clock = widget.clock ?? StudyClock();
  int _index = 0, _answered = 0, _right = 0;
  bool _checked = false, _busy = false;

  T get _item => _items![_index];
  bool get _ok => widget.right(_item, _text.text);
  bool get _over => _index >= _items!.length;
  int get _minutes => max(1, (_clock.seconds / 60).round());

  @override
  void initState() {
    super.initState();
    widget.load().then((items) {
      if (!mounted) return;
      setState(() => _items = items);
      _show();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _show() {
    if (_over) return;
    widget.onShow?.call(_item, _items!.skip(_index).toList());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_checked) _focus.requestFocus();
    });
  }

  void _check() {
    if (_checked || !widget.ready) return;
    _clock.touch();
    _focus.unfocus();
    setState(() => _checked = true);
  }

  Future<void> _next({bool overruled = false, bool skip = false}) async {
    if (_busy || (!_checked && !skip)) return;
    _busy = true;
    final right = overruled || _ok;
    final last = _index + 1 >= _items!.length;
    try {
      if (!skip) {
        await widget.save(_item, right);
        _answered++;
        if (right) _right++;
      }
      if (last && _answered > 0) {
        await widget.repo
            .logActivity(_minutes, 'vocab', detail: {widget.logged: _answered});
      }
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    setState(() {
      _index++;
      _checked = false;
      _text.clear();
    });
    _show();
  }

  void _letter(String c) {
    final v = _text.value;
    final at = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    _text.value = TextEditingValue(
        text: v.text.replaceRange(at.start, at.end, c),
        selection: TextSelection.collapsed(offset: at.start + 1));
    _clock.touch();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return PopScope(
      // The minutes count, but only a whole sitting ticks off today's plan.
      onPopInvokedWithResult: (popped, _) {
        if (popped && _answered > 0 && !_over) {
          widget.repo.logActivity(_minutes, 'vocab');
        }
      },
      child: StudyWatch(
        clock: _clock,
        child: Scaffold(
          appBar: AppBar(
              title: Text(items == null || _over
                  ? widget.title
                  : '${_index + 1}/${items.length} · ${widget.title}')),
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
                            : _over
                                ? _summary()
                                : _exercise()),
                  ),
                ),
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
      widget.emptyDetail);

  List<Widget> _summary() => _answered == 0
      ? _message(Icons.style_outlined,
          widget.l.t('Nothing answered', 'Vastuseid ei ole'), '')
      : _message(
          Icons.check_circle,
          widget.l.t('$_right of $_answered right', 'Õigeid: $_right/$_answered'),
          widget.l.t('What was wrong comes back tomorrow, the rest later.',
              'Valed tulevad tagasi homme, ülejäänud hiljem.'));

  List<Widget> _exercise() {
    final l = widget.l;
    return [
      ...widget.question(_item, _checked),
      const SizedBox(height: 16),
      if (!_checked) ...[
        TextField(
          controller: _text,
          focusNode: _focus,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onChanged: (_) => _clock.touch(),
          onSubmitted: (_) => _check(),
          decoration: const InputDecoration(
              border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 8),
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
                      // Must not take the focus from the field.
                      child: ExcludeFocus(
                        child: TextButton(
                            style:
                                TextButton.styleFrom(padding: EdgeInsets.zero),
                            onPressed: () => _letter(c),
                            child: Text(c)),
                      ),
                    ),
                ]),
                FilledButton(
                    onPressed: widget.ready ? _check : null,
                    child: Text(l.short('Check', 'Kontrolli'))),
              ]),
        ),
        if (widget.canSkip)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
                onPressed: () => _next(skip: true),
                child: Text(l.short('Skip', 'Jäta vahele'))),
          ),
      ] else ...[
        ...widget.answer(_item, _text.text.trim(), _ok),
        const SizedBox(height: 16),
        // With the focus, so that Enter goes on.
        FilledButton(
            autofocus: true,
            onPressed: _next,
            child: Text(l.short('Next', 'Edasi'))),
        if (widget.canOverrule && !_ok && _text.text.trim().isNotEmpty)
          Center(
            child: TextButton(
                onPressed: () => _next(overruled: true),
                child: Text(l.t('Mine was right too', 'Minu oma sobib ka'))),
          ),
      ],
    ];
  }
}
