import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/progress_repo.dart';
import '../../domain/dates.dart';
import '../../domain/full_mock.dart' show shownPct;
import '../../domain/l10n.dart';
import '../../domain/progress.dart';
import '../../domain/readiness.dart';
import '../../theme/tokens.dart';
import 'trend_chart.dart';

/// "Am I getting better?" (spec §8.3): the logs over time.
class ProgressScreen extends StatefulWidget {
  final ProgressRepo repo;
  final RadaTokens tokens;
  final L10n l;
  const ProgressScreen(
      {super.key, required this.repo, required this.tokens, required this.l});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  ProgressData? _data;
  int _weeks = 12;

  /// The same week in every chart.
  int? _selected;

  RadaTokens get t => widget.tokens;
  L10n get l => widget.l;

  @override
  void initState() {
    super.initState();
    widget.repo.load().then((d) {
      if (mounted) setState(() => _data = d);
    });
  }

  void _select(int? week) {
    if (week != _selected) setState(() => _selected = week);
  }

  TextStyle get _small => TextStyle(fontSize: 12, color: t.textSecondary);

  static String _day(DateTime d) => '${d.day}.${d.month}.';

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('Progress', 'Areng'))),
      body: data == null
          ? const Center(child: CircularProgressIndicator())
          : _body(data, lastWeeks(_weeks, DateTime.now())),
    );
  }

  Widget _body(ProgressData d, List<DateTime> weeks) {
    final cards = [
      _mocks(d, weeks),
      _words(d, weeks),
      _spoken(d, weeks),
      _mistakes(d, weeks),
      _minutes(d, weeks),
    ];
    final s = _selected;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 820;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 1100 : 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                              value: 12,
                              label: Text(l.one('12 weeks', '12 nädalat'))),
                          ButtonSegment(
                              value: 52,
                              label: Text(l.one('1 year', '1 aasta'))),
                        ],
                        selected: {_weeks},
                        onSelectionChanged: (v) => setState(() {
                          _weeks = v.first;
                          _selected = null;
                        }),
                      ),
                      Text(
                          s == null
                              ? l.t('Tap a chart to see a week',
                                  'Nädala nägemiseks puuduta graafikut')
                              : l.t(
                                  'Week of ${_day(weeks[s])}',
                                  'Nädal alates ${_day(weeks[s])}'),
                          style: _small),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final side in [
                          [cards[0], cards[2], cards[3]],
                          [cards[1], cards[4]]
                        ])
                          Expanded(
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: side)),
                      ],
                    )
                  else
                    ...cards,
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  /// [value] stands large; [note] explains it or holds the chosen week.
  Widget _card(String title, String value, String note,
          {Widget? chart,
          List<DateTime>? weeks,
          double left = 0,
          String foot = ''}) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              if (value.isNotEmpty)
                Text(value,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: t.textPrimary)),
              if (note.isNotEmpty) Text(note, style: _small),
              if (chart != null) ...[const SizedBox(height: 12), chart],
              if (weeks != null)
                Padding(
                  padding: EdgeInsets.only(top: 4, left: left),
                  child: _dates(weeks),
                ),
              if (foot.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(foot, style: _small)),
            ],
          ),
        ),
      );

  /// The middle date stands under its own week.
  Widget _dates(List<DateTime> weeks) {
    final mid = weeks.length ~/ 2;
    return Stack(children: [
      Align(
          alignment: Alignment.centerLeft,
          child: Text(_day(weeks.first), style: _small)),
      Align(
          alignment: Alignment((mid + .5) / weeks.length * 2 - 1, 0),
          child: Text(_day(weeks[mid]), style: _small)),
      Align(
          alignment: Alignment.centerRight,
          child: Text(l.one('this week', 'praegu'), style: _small)),
    ]);
  }

  Widget _mocks(ProgressData d, List<DateTime> weeks) {
    final title = l.t('Mock results', 'Proovieksamid');
    final shown = [
      for (final m in d.mocks)
        if (weekOf(m.at, weeks) != null) m
    ];
    if (shown.isEmpty) {
      return _card(
          title,
          '',
          d.mocks.isEmpty
              ? l.t('No mock yet. The exam vault has listening and reading tasks.',
                  'Proove pole veel. Eksamivaramus on kuulamis- ja lugemisülesanded.')
              : l.t('None in this time', 'Sel ajal pole ühtegi'));
    }
    final violet = t.brightness == Brightness.light
        ? const Color(0xFF7A5BB5)
        : const Color(0xFF9B7FE8);
    ChartSeries series(String section, String name, Color color,
            ChartMark mark) =>
        ChartSeries(
            name,
            color,
            mark: mark,
            [
              for (final m in shown)
                if (m.section == section)
                  (x: daysBetween(weeks.first, m.at) / 7 + 1 / 14, y: m.pct)
            ]);
    final all = [
      series('kuulamine', l.short('Listening', 'Kuulamine'), t.accent,
          ChartMark.dot),
      series('lugemine', l.short('Reading', 'Lugemine'), violet,
          ChartMark.diamond),
    ];
    final s = _selected;
    String value(ChartSeries c) {
      final pts = s == null
          ? c.points
          : c.points.where((p) => p.x.floor() == s).toList();
      return pts.isEmpty ? '–' : '${shownPct(pts.last.y)}%';
    }

    return _card(
        title,
        '',
        s == null
            ? l.t('The latest result of each part',
                'Kummagi osa viimane tulemus')
            : l.t('In this week', 'Sel nädalal'),
        weeks: weeks,
        left: 30,
        foot: l.t(
            'In the exam, 60 passes. Below 45 you wait six months to try again.',
            'Eksamil on 60 läbitud. Alla 45 puhul saab uuesti proovida poole aasta pärast.'),
        chart: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 20, runSpacing: 4, children: [
                for (final c in all)
                  ChartKey(c, '${c.name}  ${value(c)}', t.textPrimary),
              ]),
              const SizedBox(height: 8),
              TrendChart(
                tokens: t,
                weeks: weeks.length,
                height: 150,
                max: 100,
                series: all,
                grid: const [0, 100],
                limits: const [
                  (y: passPct, label: '60'),
                  (y: lockoutPct, label: '45')
                ],
                selected: s,
                onSelect: _select,
                semantics:
                    '$title: ${all.map((c) => '${c.name} ${value(c)}').join(', ')}',
              ),
            ]));
  }

  static double _nice(num top) {
    if (top <= 10) return 10;
    final unit = pow(10, (log(top) / ln10).floor()).toDouble();
    return [1, 2, 2.5, 5, 10].map((m) => m * unit).firstWhere((v) => v >= top);
  }

  String _signed(int n) => n > 0 ? '+$n' : (n < 0 ? '−${-n}' : '±0');

  Widget _words(ProgressData d, List<DateTime> weeks) {
    final title = l.t('Words you know', 'Sõnad, mida tead');
    final totals = runningTotal(d.words, weeks);
    // The deck's own number: a replay may differ by a word.
    totals.last = d.wordsKnown;
    if (totals.every((n) => n == 0)) {
      return _card(
          title,
          '0',
          l.t('A word counts once you will remember it for three weeks. That takes a few reviews.',
              'Sõna loeb siis, kui see püsib meeles kolm nädalat. Selleks on vaja mõnda kordamist.'));
    }
    final s = _selected;
    final gained = totals.last -
        runningTotal(
            d.words.where((x) => x.at.isBefore(weeks.first)), weeks).first;
    return _card(
        title,
        '${totals[s ?? totals.length - 1]}',
        s == null
            ? l.t('${_signed(gained)} in ${_span()}',
                '${_signed(gained)} ${_weeks == 12 ? '12 nädalaga' : 'aastaga'}')
            : l.t('At the end of this week', 'Selle nädala lõpus'),
        weeks: weeks,
        left: 30,
        chart: TrendChart(
          tokens: t,
          weeks: weeks.length,
          max: _nice(totals.reduce(max)),
          grid: [0, _nice(totals.reduce(max))],
          series: [
            ChartSeries(title, t.accent, [
              for (final (i, n) in totals.indexed)
                (x: i + .5, y: max(n, 0).toDouble())
            ])
          ],
          selected: s,
          onSelect: _select,
          semantics: '$title: ${totals.last}',
        ));
  }

  String _span() => _weeks == 12 ? '12 weeks' : '1 year';

  Widget _spoken(ProgressData d, List<DateTime> weeks) {
    final title = l.t('Speaking clearly', 'Selge hääldus');
    final means = weeklyMean(d.spoken, weeks);
    if (means.every((m) => m == null)) {
      return _card(
          title,
          '',
          d.spoken.isEmpty
              ? l.t('Read sentences aloud in the speech studio to see this.',
                  'Loe kõnestuudios lauseid ette, siis näed seda siin.')
              : l.t('None in this time', 'Sel ajal pole ühtegi'));
    }
    final s = _selected;
    final counts = [
      for (final w in byWeek(d.spoken, (x) => x.at, weeks)) w.length
    ];
    final change = clarityChange(d.spoken, DateTime.now());
    final at = s ?? means.lastIndexWhere((m) => m != null);
    final n = counts[at];
    return _card(
        title,
        means[at] == null ? '–' : '${means[at]!.round()}%',
        s == null && change != null
            ? l.t(
                'of words understood. Last 4 weeks ${change.now.round()}%, before that ${change.before.round()}%.',
                'sõnadest arusaadavad. Viimased 4 nädalat ${change.now.round()}%, enne seda ${change.before.round()}%.')
            : l.t(
                'of words understood in $n ${n == 1 ? 'sentence' : 'sentences'} that week',
                'sõnadest arusaadavad, lauseid sel nädalal: $n'),
        weeks: weeks,
        left: 30,
        chart: TrendChart(
          tokens: t,
          weeks: weeks.length,
          max: 100,
          grid: const [0, 50, 100],
          series: [
            ChartSeries(title, t.accent, [
              for (final (i, m) in means.indexed)
                if (m != null) (x: i + .5, y: m)
            ])
          ],
          selected: s,
          onSelect: _select,
          semantics: '$title: ${means[at]?.round() ?? 0}%',
        ));
  }

  Widget _mistakes(ProgressData d, List<DateTime> weeks) {
    final title = l.t('Mistakes you fixed', 'Parandatud vead');
    if (d.mistakes == 0) {
      return _card(
          title,
          '',
          l.t('Corrections from letters and talks collect here.',
              'Siia kogunevad parandused kirjadest ja vestlustest.'));
    }
    final totals = runningTotal(
        [for (final f in d.fixed) (at: f, change: 1)], weeks);
    final s = _selected;
    final parts = [
      (d.fixed.length, t.accent, l.short('fixed', 'selged')),
      (
        d.mistakesUnderway,
        t.accent.withValues(alpha: .45),
        l.short('on the way', 'teel')
      ),
      (
        d.mistakesOpen,
        t.textSecondary.withValues(alpha: .3),
        l.short('not started', 'ootel')
      ),
    ];
    return _card(
        title,
        s == null
            ? l.one('${d.fixed.length} of ${d.mistakes}',
                '${d.fixed.length}/${d.mistakes}')
            : '${totals[s]}',
        s == null
            ? l.t('Fixed: right five times over two months',
                'Selge: viis korda õigesti kahe kuu jooksul')
            : l.t('At the end of this week', 'Selle nädala lõpus'),
        weeks: d.fixed.isEmpty ? null : weeks,
        left: 30,
        chart: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              for (final (n, color, _) in parts)
                if (n > 0)
                  Expanded(
                      flex: n,
                      child: Container(
                          height: 12,
                          margin: const EdgeInsets.only(right: 2),
                          decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(3)))),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 16, runSpacing: 4, children: [
              for (final (n, color, name) in parts)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 6),
                  Text('$n $name',
                      style: TextStyle(fontSize: 13, color: t.textPrimary)),
                ]),
            ]),
            if (d.fixed.isNotEmpty) ...[
              const SizedBox(height: 12),
              TrendChart(
                tokens: t,
                weeks: weeks.length,
                height: 90,
                max: _nice(totals.last),
                grid: [0, _nice(totals.last)],
                series: [
                  ChartSeries(title, t.accent, [
                    for (final (i, n) in totals.indexed)
                      (x: i + .5, y: n.toDouble())
                  ])
                ],
                selected: s,
                onSelect: _select,
                semantics: '$title: ${d.fixed.length} / ${d.mistakes}',
              ),
            ],
          ],
        ));
  }

  Widget _minutes(ProgressData d, List<DateTime> weeks) {
    final title = l.t('Study time', 'Õppeaeg');
    final names = {
      'course': l.short('Course', 'Kursus'),
      'vocab': l.short('Words', 'Sõnad'),
      'speech': l.short('Speaking', 'Rääkimine'),
      'exam_prep': l.short('Practice', 'Harjutused'),
      'writing': l.short('Writing', 'Kirjutamine'),
    };
    final perKind = {
      for (final k in progressKinds)
        k: [
          for (final w in byWeek(
              d.minutes.where((m) => m.kind == k), (m) => m.at, weeks))
            w.fold(0, (a, m) => a + m.minutes)
        ]
    };
    final s = _selected;
    int amount(List<int> v) =>
        s == null ? v.fold(0, (a, b) => a + b) : v[s];
    final total = perKind.values.fold(0, (a, v) => a + amount(v));
    final top = perKind.values.expand((v) => v).fold(0, max);
    if (top == 0) {
      return _card(
          title, '', l.t('Nothing logged in this time', 'Sel ajal pole midagi'));
    }
    return _card(
        title,
        duration(total),
        s == null
            ? l.t('in ${_span()}, by week. All rows have the same scale.',
                '${_weeks == 12 ? '12 nädala' : 'aasta'} jooksul, nädala kaupa. Kõigil ridadel on sama mõõtkava.')
            : l.t('in this week', 'sel nädalal'),
        weeks: weeks,
        chart: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: k, value: v) in perKind.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(names[k]!,
                              style: TextStyle(
                                  fontSize: 13, color: t.textPrimary))),
                      Text(duration(amount(v)),
                          style: TextStyle(
                              fontSize: 13,
                              color: t.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                    ]),
                    const SizedBox(height: 2),
                    TrendChart(
                      tokens: t,
                      weeks: weeks.length,
                      height: 34,
                      max: top.toDouble(),
                      columns: [for (final m in v) m.toDouble()],
                      selected: s,
                      onSelect: _select,
                      semantics: '${names[k]}: ${duration(amount(v))}',
                    ),
                  ],
                ),
              ),
          ],
        ));
  }
}
