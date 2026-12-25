import 'package:material_ui/material_ui.dart';

import '../../data/mistake_repo.dart';
import '../../domain/dates.dart';
import '../../domain/l10n.dart';
import '../../domain/mistakes.dart';
import '../../theme/tokens.dart';
import 'drill_screen.dart';

({String title, String rule}) aboutKind(MistakeKind k, L10n l) => switch (k) {
      MistakeKind.number => (
          title: l.t('After a number', 'Arvsõna järel'),
          rule: l.t(
              'From two on, the noun is in the singular partitive: kaks raamatut, viis eurot, mitu inimest.',
              'Alates kahest on nimisõna ainsuse osastavas: kaks raamatut, viis eurot.'),
        ),
      MistakeKind.ending => (
          title: l.t('Case ending', 'Käändelõpp'),
          rule: l.t(
              'The ending shows the role: Tallinnas (in), Tallinnasse (to), Tallinnast (from), sõbraga (with).',
              'Lõpp näitab rolli: Tallinnas, Tallinnasse, Tallinnast, sõbraga.'),
        ),
      MistakeKind.verb => (
          title: l.t('Verb form', 'Tegusõna vorm'),
          rule: l.t(
              'The verb follows the person and the time: ma lähen, ta läheb, nad lähevad; eile ma läksin.',
              'Tegusõna sõltub isikust ja ajast: ma lähen, ta läheb, nad lähevad; eile ma läksin.'),
        ),
      MistakeKind.infinitive => (
          title: l.t('-ma or -da', '-ma või -da'),
          rule: l.t(
              '-ma after pean, hakkan, lähen: ma pean minema. -da after tahan, saan, võin, oskan: ma tahan minna.',
              '-ma: pean, hakkan, lähen (pean minema). -da: tahan, saan, võin, oskan (tahan minna).'),
        ),
      MistakeKind.negation => (
          title: l.t('With “ei”', 'Eitus'),
          rule: l.t(
              'After ei the verb has no personal ending: ma ei lähe. What is not there is in the partitive: mul ei ole aega.',
              'Pärast sõna „ei“ ei ole pöördelõppu: ma ei lähe. Mul ei ole aega.'),
        ),
      MistakeKind.order => (
          title: l.t('Word order', 'Sõnajärg'),
          rule: l.t(
              'The verb usually comes second, also when the sentence starts with a time or place: Homme lähen ma tööle.',
              'Tegusõna on tavaliselt teisel kohal: Homme lähen ma tööle.'),
        ),
      MistakeKind.word => (
          title: l.t('Another word', 'Sõnavalik'),
          rule: l.t('The form was fine, but another word fits here.',
              'Siia sobib teine sõna.'),
        ),
      MistakeKind.missing => (
          title: l.t('Missing or extra word', 'Puuduv või üleliigne sõna'),
          rule: l.t(
              'Often a small word: ja, et, on, ka. Et always has a comma before it.',
              'Sageli väike sõna: ja, et, on, ka. Sõna „et“ ees on koma.'),
        ),
      MistakeKind.spelling => (
          title: l.t('Spelling', 'Õigekiri'),
          rule: l.t(
              'Double letters and õ, ä, ö, ü change words: kool (school), koll (monster); öö (night), õu (yard).',
              'Topelttähed ja õ, ä, ö, ü muudavad sõna: kool, koll; öö, õu.'),
        ),
    };

/// Which mistakes keep coming back, and today's drills.
class MistakesScreen extends StatefulWidget {
  final MistakeRepo repo;
  final RadaTokens tokens;
  final L10n l;
  const MistakesScreen(
      {super.key, required this.repo, required this.tokens, required this.l});

  @override
  State<MistakesScreen> createState() => _MistakesScreenState();
}

class _MistakesScreenState extends State<MistakesScreen> {
  List<Mistake>? _all;
  MistakeKind? _open;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.repo.all();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _practise(List<Mistake> drills) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => DrillScreen(
            repo: widget.repo,
            drills: drills,
            tokens: widget.tokens,
            l: widget.l)));
    await _load();
  }

  Future<void> _dismiss(Mistake m) async {
    final bar = ScaffoldMessenger.of(context);
    await widget.repo.setDismissed(m, true);
    await _load();
    bar
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(widget.l.t('Removed', 'Eemaldatud')),
        action: SnackBarAction(
          label: widget.l.short('Undo', 'Võta tagasi'),
          onPressed: () async {
            await widget.repo.setDismissed(m, false);
            await _load();
          },
        ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final l = widget.l;
    final all = _all;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('My mistakes', 'Minu vead'))),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: all.isEmpty ? [_empty(t, l)] : _body(t, l, all)),
              ),
            ),
    );
  }

  Widget _empty(RadaTokens t, L10n l) => Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          l.t('Nothing here yet. Every correction in your letters, conversations and speaking exams is collected here and becomes a short drill.',
              'Siia kogunevad parandused sinu kirjadest, vestlustest ja eksamitest.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: t.textSecondary),
        ),
      );

  List<Widget> _body(RadaTokens t, L10n l, List<Mistake> all) {
    final now = DateTime.now();
    final since = addDays(dayOf(now), -30);
    final drills = todaysDrills(all, now);
    final byKind = <MistakeKind, List<Mistake>>{};
    for (final m in all) {
      (byKind[m.kind] ??= []).add(m);
    }
    int recent(MistakeKind k) =>
        byKind[k]!.where((m) => !m.madeAt.isBefore(since)).length;
    final kinds = byKind.keys.toList()
      ..sort((a, b) {
        final by = recent(b).compareTo(recent(a));
        return by != 0
            ? by
            : byKind[b]!.length.compareTo(byKind[a]!.length);
      });
    final most = kinds.map(recent).fold(1, (a, b) => a > b ? a : b);
    final learned = all.where((m) => m.learned).length;
    final small = TextStyle(color: t.textSecondary, fontSize: 13);

    return [
      Row(children: [
        Expanded(
          child: Text(drills.isEmpty
              ? l.t('Nothing to practise today', 'Täna pole midagi harjutada')
              : l.t('${drills.length} to practise today',
                  'Täna harjutada: ${drills.length}')),
        ),
        if (drills.isNotEmpty)
          FilledButton(
            onPressed: () => _practise(drills),
            child: Text(l.short('Practise', 'Harjuta')),
          ),
      ]),
      const SizedBox(height: 4),
      Text(
          l.t('$learned of ${all.length} learned. The numbers below are the last 30 days.',
              'Selgeks saanud: $learned/${all.length}. Allpool viimased 30 päeva.'),
          style: small),
      const SizedBox(height: 12),
      for (final k in kinds)
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            InkWell(
              onTap: () => setState(() => _open = _open == k ? null : k),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aboutKind(k, l).title),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: recent(k) / most,
                            minHeight: 6,
                            color: t.accent,
                            backgroundColor: t.surfaceAlt,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ]),
                  ),
                  const SizedBox(width: 12),
                  Text('${recent(k)}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Icon(_open == k ? Icons.expand_less : Icons.expand_more,
                      color: t.textSecondary),
                ]),
              ),
            ),
            if (_open == k)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8, bottom: 8),
                        child: Text(aboutKind(k, l).rule, style: small),
                      ),
                      for (final m in byKind[k]!) _mistake(t, l, m),
                    ]),
              ),
          ]),
        ),
    ];
  }

  Widget _mistake(RadaTokens t, L10n l, Mistake m) {
    final c = m.correction;
    return Row(children: [
      Expanded(
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: c.original,
                style: const TextStyle(decoration: TextDecoration.lineThrough)),
            const TextSpan(text: '  →  '),
            TextSpan(
                text: c.corrected,
                style: TextStyle(
                    color: t.textPrimary, fontWeight: FontWeight.w600)),
            if (c.reason.isNotEmpty && !c.reason.contains('→'))
              TextSpan(text: '\n${c.reason}'),
            if (!m.verified)
              TextSpan(
                  text: '\n${l.t('Automatic, not verified', 'Automaatne, kontrollimata')}',
                  style: const TextStyle(fontSize: 12)),
          ]),
          style: TextStyle(color: t.textSecondary, fontSize: 14),
        ),
      ),
      if (m.learned)
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Icon(Icons.check_circle, size: 18, color: t.success),
        )
      else if (m.inDeck)
        Tooltip(
          message: l.t('In your words', 'Sinu sõnades'),
          child: Icon(Icons.style_outlined, size: 18, color: t.textSecondary),
        ),
      IconButton(
        tooltip: l.t('Not a mistake: remove', 'See polnud viga: eemalda'),
        icon: Icon(Icons.close, size: 18, color: t.textSecondary),
        onPressed: () => _dismiss(m),
      ),
    ]);
  }
}
