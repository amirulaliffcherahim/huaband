import 'dart:math' as math;

import 'package:flutter/material.dart';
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

/// Combined run chart: every stream on one shared x-axis so correlations are
/// visible, with a tap-to-toggle legend. Each series is normalised to its own
/// min/max for display (the readout always prints real units).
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
    if (unit == 'm') return v.round().toString();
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

    // Per-series normalisation (pace/GAP inverted so faster is up).
    final ranges = <String, (double, double)>{};
    for (final s in all) {
      final vals = pts.map(s.value).whereType<double>().toList();
      if (vals.length < 2) continue;
      var lo = vals.reduce(math.min);
      var hi = vals.reduce(math.max);
      if (hi - lo < 1e-6) {
        lo -= 1;
        hi += 1;
      }
      ranges[s.key] = (lo, hi);
    }
    double norm(_Series s, double v) {
      final r = ranges[s.key];
      if (r == null) return 0.5;
      final (lo, hi) = r;
      final f = ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
      // Invert time-based series so faster pace sits higher.
      final invert = s.key == 'pace' || s.key == 'gap' || s.key == 'gct';
      return invert ? 1 - f : f;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in all)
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
                        ranges: ranges,
                        norm: norm,
                        gridColor: p.textMuted.withValues(alpha: 0.14),
                        cursor: _cursor,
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
  final Map<String, (double, double)> ranges;
  final double Function(_Series, double) norm;
  final Color gridColor;
  final ValueNotifier<int?> cursor;

  _MultiPainter({
    required this.points,
    required this.series,
    required this.ranges,
    required this.norm,
    required this.gridColor,
    required this.cursor,
  }) : super(repaint: cursor);

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    if (n < 2) return;
    final w = size.width;
    final h = size.height;
    const pad = 6.0;

    final gp = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final frac in const [0.25, 0.5, 0.75]) {
      canvas.drawLine(Offset(0, h * frac), Offset(w, h * frac), gp);
    }

    double xOf(int i) => (i / (n - 1)) * w;
    double yOf(double frac) => pad + (1 - frac) * (h - pad * 2);

    for (final s in series) {
      final path = Path();
      var started = false;
      for (var i = 0; i < n; i++) {
        final v = s.value(points[i]);
        if (v == null || (v <= 0 && s.key != 'pace' && s.key != 'gap')) {
          started = false;
          continue;
        }
        final pt = Offset(xOf(i), yOf(norm(s, v)));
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
          ..color = s.color
          ..strokeWidth = 1.8
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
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
      for (final s in series) {
        final v = s.value(points[idx]);
        if (v == null) continue;
        canvas.drawCircle(
          Offset(x, yOf(norm(s, v))),
          3.2,
          Paint()..color = s.color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MultiPainter old) =>
      old.points != points || old.series != series;
}
