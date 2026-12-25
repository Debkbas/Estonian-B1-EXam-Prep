import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';

enum ChartMark { dot, diamond }

/// Points at a position in weeks (0 = start of the first week).
class ChartSeries {
  final String name;
  final Color color;
  final ChartMark mark;
  final List<({double x, double y})> points;
  const ChartSeries(this.name, this.color, this.points,
      {this.mark = ChartMark.dot});
}

/// A plot over weeks. Pointing at a week or tapping it selects it; what it
/// holds is written in the card's heading, so nothing covers the plot.
class TrendChart extends StatelessWidget {
  final RadaTokens tokens;
  final int weeks;
  final double height;
  final double max;
  final List<ChartSeries> series;

  /// One per week instead of lines.
  final List<double>? columns;

  /// Thin lines with a number at the left, and dashed limits with a name.
  final List<double> grid;
  final List<({double y, String label})> limits;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final String semantics;

  const TrendChart({
    super.key,
    required this.tokens,
    required this.weeks,
    required this.max,
    required this.selected,
    required this.onSelect,
    required this.semantics,
    this.height = 120,
    this.series = const [],
    this.columns,
    this.grid = const [],
    this.limits = const [],
  });

  @override
  Widget build(BuildContext context) => Semantics(
        label: semantics,
        child: LayoutBuilder(builder: (context, box) {
          final left = grid.isEmpty && limits.isEmpty ? 0.0 : _Plot.axis;
          int at(Offset p) =>
              ((p.dx - left) / (box.maxWidth - left) * weeks)
                  .floor()
                  .clamp(0, weeks - 1);
          return MouseRegion(
            onHover: (e) => onSelect(at(e.localPosition)),
            onExit: (_) => onSelect(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final w = at(d.localPosition);
                onSelect(w == selected ? null : w);
              },
              onHorizontalDragUpdate: (d) => onSelect(at(d.localPosition)),
              child: CustomPaint(
                size: Size(box.maxWidth, height),
                painter: _Plot(this, left, DefaultTextStyle.of(context).style),
              ),
            ),
          );
        }),
      );
}

class _Plot extends CustomPainter {
  static const axis = 30.0;
  final TrendChart c;
  final double left;
  final TextStyle style;
  _Plot(this.c, this.left, this.style);

  @override
  void paint(Canvas canvas, Size size) {
    final t = c.tokens;
    final top = c.series.isEmpty ? 0.0 : 7.0;
    final bottom = size.height - (c.series.isEmpty ? 0 : 6);
    double px(double x) => left + (size.width - left) * x / c.weeks;
    double py(double y) => bottom - (bottom - top) * y / c.max;
    final band = (size.width - left) / c.weeks;

    void number(String s, double y) {
      final p = TextPainter(
          text: TextSpan(
              text: s,
              style: style.copyWith(fontSize: 11, color: t.textSecondary)),
          textDirection: TextDirection.ltr)
        ..layout();
      p.paint(canvas, Offset(left - 6 - p.width, y - p.height / 2));
    }

    final hair = Paint()
      ..color = t.textSecondary.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    if (c.selected case final w?) {
      canvas.drawRect(
          Rect.fromLTWH(px(w.toDouble()), 0, band, size.height),
          Paint()..color = t.textSecondary.withValues(alpha: 0.14));
    }
    for (final g in c.grid) {
      canvas.drawLine(Offset(left, py(g)), Offset(size.width, py(g)), hair);
      number('${g.round()}', py(g));
    }

    if (c.columns case final values?) {
      canvas.drawLine(
          Offset(left, bottom - .5), Offset(size.width, bottom - .5), hair);
      final width = min(band - 2, 24.0);
      for (final (i, v) in values.indexed) {
        if (v <= 0) continue;
        final h = max(2.0, bottom - py(v));
        canvas.drawRRect(
            RRect.fromRectAndCorners(
                Rect.fromLTWH(
                    px(i.toDouble()) + (band - width) / 2, bottom - h, width, h),
                topLeft: Radius.circular(min(4, width / 2)),
                topRight: Radius.circular(min(4, width / 2))),
            Paint()..color = t.accent);
      }
    }

    for (final l in c.limits) {
      final dash = Paint()
        ..color = t.textSecondary
        ..strokeWidth = 1.5;
      for (var x = left; x < size.width; x += 10) {
        canvas.drawLine(Offset(x, py(l.y)),
            Offset(min(x + 6, size.width), py(l.y)), dash);
      }
      number(l.label, py(l.y));
    }

    for (final s in c.series) {
      final at = [for (final p in s.points) Offset(px(p.x), py(p.y))];
      if (at.isEmpty) continue;
      canvas.drawPath(
          Path()..addPolygon(at, false),
          Paint()
            ..color = s.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round);
      // Every point where there is room, else only the last one.
      var roomy = true;
      for (var i = 1; i < at.length; i++) {
        if (at[i].dx - at[i - 1].dx < 14) roomy = false;
      }
      for (final p in roomy ? at : [at.last]) {
        drawMark(canvas, p, s.mark, 6, t.surfaceAlt);
        drawMark(canvas, p, s.mark, 4, s.color);
      }
    }
  }

  static void drawMark(
      Canvas canvas, Offset p, ChartMark mark, double r, Color color) {
    final paint = Paint()..color = color;
    if (mark == ChartMark.dot) {
      canvas.drawCircle(p, r, paint);
    } else {
      final d = r * 1.25;
      canvas.drawPath(
          Path()
            ..addPolygon([
              p.translate(0, -d),
              p.translate(d, 0),
              p.translate(0, d),
              p.translate(-d, 0)
            ], true),
          paint);
    }
  }

  @override
  bool shouldRepaint(_Plot old) => true;
}

/// The mark and name of a series.
class ChartKey extends StatelessWidget {
  final ChartSeries series;
  final String text;
  final Color ink;
  const ChartKey(this.series, this.text, this.ink, {super.key});

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: const Size(12, 12), painter: _KeyMark(series)),
        const SizedBox(width: 6),
        Flexible(
            child: Text(text, style: TextStyle(fontSize: 13, color: ink))),
      ]);
}

class _KeyMark extends CustomPainter {
  final ChartSeries s;
  _KeyMark(this.s);
  @override
  void paint(Canvas canvas, Size size) => _Plot.drawMark(
      canvas, size.center(Offset.zero), s.mark, 4, s.color);
  @override
  bool shouldRepaint(_KeyMark old) => old.s.color != s.color;
}
