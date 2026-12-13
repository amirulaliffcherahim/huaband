import 'package:flutter/material.dart';
import 'dart:ui' show FontFeature;

import 'package:flutter/services.dart';

import '../../data/health_api.dart';
import 'app_colors.dart';
import 'app_typography.dart';

/// One toggleable series in the run chart.
class _Series {
  final String key;
  final String label;
  final String unit;
  final Color color;
  final double? Function(RunScrubPoint p) value;
  const _Series(this.key, this.label, this.unit, this.color, this.value);
}

/// Combined run chart: every stream shares one x-axis so correlations stay
/// visible, but each visible series gets its own auto-scaled lane with real
/// y-axis values. Adding or hiding a series re-lays the lanes, so the scale
/// always fits what is on screen.
///
/// Pace and GAP are inverted so "faster" is always up.
class ZenRunMultiChart extends StatefulWidget {
  final List<RunScrubPoint> points;
  final double height;

  const ZenRunMultiChart({
    super.key,
    required this.points,
    this.height = 230,
  });

  @override
  State<ZenRunMultiChart> createState() => _ZenRunMultiChartState();
}

class _ZenRunMultiChartState extends State<ZenRunMultiChart> {
  final ValueNotifier<int?> _cursor = ValueNotifier<int?>(null);
  final Set<String> _on = {
    'gap',
    'hr',
    'elev',
    'cadence',
  };

  @override
  void dispose() {
    _cursor.dispose();
    super.dispose();
  }

  List<_Series> _series(AppPalette p) => [
        _Series('pace', 'Pace', '/km', p.textMuted,
            (x) => x.paceSecPerKm),
        _Series('gap', 'GAP', '/km', p.chartPace, (x) => x.gapSecPerKm),
        _Series('hr', 'HR', 'bpm', p.chartHr, (x) => x.hrBpm),
        _Series('elev', 'Elev', 'm', p.chartElev, (x) => x.altM),
        _Series('cadence', 'Cadence', 'spm', p.chartGood,
            (x) => x.cadenceSpm?.toDouble()),
        _Series('stride', 'Stride', 'm', p.good,
            (x) => x.strideMm == null ? null : x.strideMm! / 1000),
        _Series('vosc', 'Vert osc', 'mm', p.highlight,
            (x) => x.vertOscMm?.toDouble()),
        _Series('gct', 'Contact', 'ms', p.chartWarn,
            (x) => x.gctMs?.toDouble()),
        _Series('fore', 'Fore %', '%', p.accent,
            (x) => x.forePct?.toDouble()),
        _Series('back', 'Back %', '%', p.textSecondary,
            (x) => x.backPct?.toDouble()),
      ];

  /// How many points of this series actually carry data.
  /// A chip is only offered when the band actually measured the series: a
  /// reported zero (stride 0, landing 0 %) means "not measured", not "zero".
  int _count(List<RunScrubPoint> pts, _Series s) => pts.where((p) {
        final v = s.value(p);
        if (v == null) return false;
        if (s.key == 'pace' || s.key == 'gap') return v > 0;
        return v > 0;
      }).length;

  String _fmt(double v, String unit) {
    if (unit == '/km') {
      final s = v.round();
      return "${s ~/ 60}'${(s % 60).toString().padLeft(2, '0')}\"";
    }
    if (unit == 'bpm' || unit == 'spm' || unit == 'ms') return v.round().toString();
    if (unit == 'm') return v >= 100 ? v.round().toString() : v.toStringAsFixed(2);
    if (unit == '%') return v.round().toString();
    return v.toStringAsFixed(1);
  }

  void _scrub(double dx, double width, {bool toggle = false}) {
    if (widget.points.length < 2 || width <= 0) return;
    final i = ((dx / width).clamp(0.0, 1.0) * (widget.points.length - 1)).round();
    if (toggle && _cursor.value == i) {
      _cursor.value = null;
      return;
    }
    if (_cursor.value != i) {
      HapticFeedback.selectionClick();
      _cursor.value = i;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pts = widget.points;
    if (pts.length < 2) {
      return SizedBox(
        height: 60,
        child: Center(
          child: Text('No time-series stream',
              style: AppType.caption(p.textMuted, size: 12)),
        ),
      );
    }
    final all = _series(p);
    final visible = [
      for (final s in all)
        if (_on.contains(s.key) && _count(pts, s) >= 2) s,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in all.where((s) => _count(pts, s) >= 2))
              _LegendChip(
                label: s.label,
                unit: s.unit,
                color: s.color,
                on: _on.contains(s.key),
                available: _count(pts, s) >= 2,
                onTap: () => setState(() {
                  if (_on.contains(s.key)) {
                    _on.remove(s.key);
                  } else {
                    _on.add(s.key);
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<int?>(
          valueListenable: _cursor,
          builder: (_, idx, __) {
            final point = idx != null ? pts[idx.clamp(0, pts.length - 1)] : null;
            if (point == null) {
              return Text(
                'Tap the chart to lock a crosshair · tap a chip to show/hide',
                style: AppType.caption(p.textMuted, size: 10.5),
              );
            }
            final parts = <String>[
              '${(point.distM / 1000).toStringAsFixed(2)} km',
              for (final s in visible)
                if (s.value(point) != null)
                  '${s.label} ${_fmt(s.value(point)!, s.unit)}',
            ];
            return Text(
              parts.join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.numeric(p.textPrimary, size: 11, weight: 700),
            );
          },
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, box) {
            final w = box.maxWidth;
            final h = widget.height;
            final stack = SizedBox(
              width: w,
              height: h,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _MultiPainter(
                        points: pts,
                        series: visible,
                        gridColor: p.textMuted.withValues(alpha: 0.14),
                        cursor: _cursor,
                        fmt: _fmt,
                      ),
                    ),
                  ),
                ],
              ),
            );
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _scrub(d.localPosition.dx, w, toggle: true),
              onHorizontalDragStart: (d) => _scrub(d.localPosition.dx, w),
              onHorizontalDragUpdate: (d) => _scrub(d.localPosition.dx, w),
              child: stack,
            );
          },
        ),
        if (pts.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('0 km',
                    style: AppType.caption(p.textMuted, size: 9.5)),
                Text('${(pts.last.distM / 1000).toStringAsFixed(2)} km',
                    style: AppType.caption(p.textMuted, size: 9.5)),
              ],
            ),
          ),
      ],
    );
  }
}

class _LegendChip extends StatelessWidget {
  final String label;
  final String unit;
  final Color color;
  final bool on;
  final bool available;
  final VoidCallback onTap;

  const _LegendChip({
    required this.label,
    required this.unit,
    required this.color,
    required this.on,
    required this.available,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final active = on && available;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: available ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.18) : p.fill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? color.withValues(alpha: 0.75) : p.cardBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: available ? (active ? color : p.textMuted) : p.textMuted,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              available ? label : '$label n/a',
              style: AppType.caption(
                active ? p.textPrimary : p.textMuted,
                size: 10.5,
              ),
            ),
            if (available && unit.isNotEmpty) ...[
              const SizedBox(width: 3),
              Text(unit,
                  style: AppType.caption(p.textMuted, size: 9)),
            ],
          ],
        ),
      ),
    );
  }
}

class _MultiPainter extends CustomPainter {
  final List<RunScrubPoint> points;
  final List<_Series> series;
  final Color gridColor;
  final ValueNotifier<int?> cursor;
  final String Function(double, String) fmt;

  _MultiPainter({
    required this.points,
    required this.series,
    required this.gridColor,
    required this.cursor,
    required this.fmt,
  }) : super(repaint: cursor);

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    if (n < 2 || series.isEmpty) return;

    final w = size.width;
    final h = size.height;
    const gutter = 40.0;
    const right = 42.0;
    final plotW = w - gutter - right;
    if (plotW <= 10) return;
    final laneH = h / series.length;

    double xOf(int i) => gutter + (i / (n - 1)) * plotW;

    for (var li = 0; li < series.length; li++) {
      final s = series[li];
      final top = li * laneH;
      const inner = 10.0;

      // Scale from the real values this lane carries, every build: a newly
      // added stream or a removed one re-fits the lane immediately.
      final vals = <double>[];
      for (final pt in points) {
        final v = s.value(pt);
        if (v == null) continue;
        if (s.key == 'pace' || s.key == 'gap') {
          // Slower than 1200 s/km is a stop, not a pace sample: it would drag
          // the lane to 25'00" and flatten everything real.
          if (v <= 0 || v > 1200) continue;
        } else if (v <= 0) {
          continue;
        }
        vals.add(v);
      }
      if (vals.isEmpty) continue;
      vals.sort();
      var lo = vals.first;
      var hi = vals.last;
      if (s.key == 'pace' || s.key == 'gap') {
        // Keep the y-axis on p2..p98 so one traffic light cannot own the lane.
        final a = vals[(vals.length * 0.02).floor().clamp(0, vals.length - 1)];
        final b = vals[(vals.length * 0.98).ceil().clamp(0, vals.length - 1)];
        lo = a;
        hi = b;
      }
      if (!lo.isFinite || !hi.isFinite) continue;
      if (hi - lo < 1e-6) {
        lo -= 1;
        hi += 1;
      }
      final invert = s.key == 'pace' || s.key == 'gap' || s.key == 'gct';

      double yOf(double v) {
        final f = ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
        final g = invert ? 1 - f : f;
        return top + inner + (1 - g) * (laneH - inner * 2);
      }

      final frame = Paint()
        ..color = gridColor
        ..strokeWidth = 1;
      for (final frac in const [0.0, 0.5, 1.0]) {
        final y = top + inner + frac * (laneH - inner * 2);
        canvas.drawLine(Offset(gutter, y), Offset(w - right, y), frame);
      }

      // Real y-axis numbers: top of lane is the max (or fastest pace).
      final paint = Paint()..color = s.color;
      final topV = invert ? lo : hi;
      final botV = invert ? hi : lo;
      _textRight(canvas, fmt(topV, s.unit), gutter - 4, top + inner - 9,
          s.color.withValues(alpha: 0.85), 9);
      _textRight(canvas, fmt(botV, s.unit), gutter - 4,
          top + laneH - inner - 3, s.color.withValues(alpha: 0.85), 9);
      _text(canvas, s.label, Offset(w - right + 4, top + laneH / 2 - 5),
          s.color.withValues(alpha: 0.9), 9);

      final path = Path();
      var started = false;
      for (var i = 0; i < n; i++) {
        final v = s.value(points[i]);
        final stopped = v != null &&
            ((s.key == 'pace' || s.key == 'gap') ? v > 1200 : v <= 0);
        if (v == null || stopped) {
          started = false;
          continue;
        }
        final pt = Offset(xOf(i), yOf(v));
        if (!started) {
          path.moveTo(pt.dx, pt.dy);
          started = true;
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = paint.color
          ..strokeWidth = 1.7
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );

      final idx = cursor.value;
      if (idx != null && idx >= 0 && idx < n) {
        final cv = s.value(points[idx]);
        if (cv != null) {
          canvas.drawCircle(Offset(xOf(idx), yOf(cv)), 3.0,
              Paint()..color = paint.color);
        }
      }
    }

    final idx = cursor.value;
    if (idx != null && idx >= 0 && idx < n) {
      final x = xOf(idx);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, h),
        Paint()
          ..color = gridColor.withValues(alpha: 0.9)
          ..strokeWidth = 1.2,
      );
    }
  }

  /// Right-aligned label inside the gutter so it cannot paint over the line.
  void _textRight(
      Canvas canvas, String t, double rightX, double y, Color color, double size) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(rightX - tp.width, y));
  }

  void _text(Canvas canvas, String t, Offset at, Color color, double size) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(covariant _MultiPainter old) {
    if (old.points != points) return true;
    if (old.series.length != series.length) return true;
    for (var i = 0; i < series.length; i++) {
      if (old.series[i].key != series[i].key) return true;
    }
    return false;
  }
}
