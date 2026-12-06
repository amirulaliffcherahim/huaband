import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/health_api.dart';
import 'app_colors.dart';
import 'app_typography.dart';

/// Vertical bars for discrete comparison (per day, per hour). One colour for
/// the series, the current bar accented; values labelled when they fit.
class ZenBarChart extends StatelessWidget {
  final List<({String label, int value})> bars;
  final double height;
  final Color? color;
  final List<Color>? colors;
  final int? highlightIndex;
  final bool showValues;
  final String Function(int value)? format;
  final String? emptyLabel;

  const ZenBarChart({
    super.key,
    required this.bars,
    this.height = 108,
    this.color,
    this.colors,
    this.highlightIndex,
    this.showValues = true,
    this.format,
    this.emptyLabel,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final data = [for (final b in bars) if (b.value >= 0) b];
    if (data.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(emptyLabel ?? 'No data yet',
              style: AppType.caption(p.textMuted)),
        ),
      );
    }
    final maxV = data.map((b) => b.value).reduce(math.max);
    final top = maxV <= 0 ? 1 : maxV;
    final focus = (highlightIndex ?? data.length - 1).clamp(0, data.length - 1);
    final tone = color ?? p.accent;
    final showLabels = showValues && data.length <= 8;
    final plotHeight =
        math.max(8.0, height - (showLabels ? 16 + 3 : 0) - 6 - 14);

    return Semantics(
      label: data.map((b) => '${b.label} ${b.value}').join(', '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!showLabels)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Max ${format?.call(maxV) ?? '$maxV'}',
                style: AppType.numeric(p.textMuted, size: 10.5, weight: 560),
              ),
            ),
          SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < data.length; i++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: data.length > 10 ? 1.5 : 3),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (showLabels)
                            Text(
                              format?.call(data[i].value) ?? '${data[i].value}',
                              maxLines: 1,
                              style: AppType.numeric(
                                i == focus ? p.textPrimary : p.textMuted,
                                size: 10,
                                weight: i == focus ? 650 : 540,
                              ),
                            ),
                          const SizedBox(height: 3),
                          Container(
                            height: data[i].value == 0
                                ? 0
                                : plotHeight *
                                    (data[i].value / top).clamp(0.02, 1.0),
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: () {
                                final base =
                                    colors != null && i < colors!.length
                                        ? colors![i]
                                        : tone;
                                return i == focus
                                    ? base
                                    : base.withValues(
                                        alpha: p.isDark ? 0.35 : 0.28);
                              }(),
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            data[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: AppType.numeric(p.textMuted,
                                size: data.length > 10 ? 8.5 : 10, weight: 540),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Sleep depth over time. Directly labelled rows instead of a legend: the
/// reader sees where deep and REM actually sat, not just their totals.
class ZenStageChart extends StatelessWidget {
  final List<({int timestampSec, String stage})> samples;

  static const _order = ['awake', 'rem', 'light', 'deep'];
  static const _labels = {
    'awake': 'Awake',
    'rem': 'REM',
    'light': 'Light',
    'deep': 'Deep',
  };
  static const _tones = {
    'awake': Brand.awake,
    'rem': Brand.sleepRem,
    'light': Brand.sleepLight,
    'deep': Brand.sleepDeep,
  };

  const ZenStageChart({super.key, required this.samples});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (samples.isEmpty) {
      return SizedBox(
        height: 96,
        child: Center(
          child: Text('No sleep stages yet',
              style: AppType.caption(p.textMuted)),
        ),
      );
    }
    final start = samples.first.timestampSec;
    final end = samples.last.timestampSec;
    final span = math.max(1, end - start);

    String clock(int sec) {
      final dt = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
      return '${dt.hour.toString().padLeft(2, '0')}:'
          '${dt.minute.toString().padLeft(2, '0')}';
    }

    return Semantics(
      label: 'Sleep stages from ${clock(start)} to ${clock(end)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final stage in _order)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 42,
                    child: Text(
                      _labels[stage]!,
                      style: AppType.caption(p.textMuted, size: 10.5),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => SizedBox(
                        height: 10,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: p.fill,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                            for (final seg in _segments(stage, span, start))
                              Positioned(
                                left: seg.$1 * box.maxWidth,
                                width: math.max(2, seg.$2 * box.maxWidth),
                                top: 0,
                                bottom: 0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: _tones[stage],
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 42),
            child: Row(
              children: [
                Text(clock(start),
                    style: AppType.numeric(p.textMuted, size: 10, weight: 540)),
                const Spacer(),
                Text(clock(end),
                    style: AppType.numeric(p.textMuted, size: 10, weight: 540)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Pixel-independent segments: (left fraction, width fraction) per stage.
  List<(double left, double width)> _segments(
      String stage, int span, int start) {
    final out = <(double, double)>[];
    int? runStart;
    int? runEnd;
    for (var i = 0; i <= samples.length; i++) {
      final inRun = i < samples.length && samples[i].stage == stage;
      if (inRun) {
        runStart ??= samples[i].timestampSec;
        runEnd = samples[i].timestampSec;
        continue;
      }
      if (runStart != null && runEnd != null) {
        final left = (runStart - start) / span;
        final right = ((runEnd - start) / span).clamp(0.0, 1.0);
        out.add((left.clamp(0.0, 1.0), (right - left).clamp(0.0, 1.0)));
        runStart = null;
        runEnd = null;
      }
    }
    return out;
  }
}

/// Seiler 3-Zone Training Intensity Distribution stacked bar (Z1 Easy / Z2 Mod / Z3 Hard).
class ZenTidBar extends StatelessWidget {
  final double z1Pct;
  final double z2Pct;
  final double z3Pct;

  const ZenTidBar({
    super.key,
    required this.z1Pct,
    required this.z2Pct,
    required this.z3Pct,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tot = (z1Pct + z2Pct + z3Pct).clamp(1.0, 200.0);
    final f1 = (z1Pct / tot).clamp(0.0, 1.0);
    final f2 = (z2Pct / tot).clamp(0.0, 1.0);
    final f3 = (z3Pct / tot).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                if (f1 > 0)
                  Expanded(
                    flex: (f1 * 1000).round().clamp(1, 1000),
                    child: Container(color: p.good),
                  ),
                if (f2 > 0)
                  Expanded(
                    flex: (f2 * 1000).round().clamp(1, 1000),
                    child: Container(color: p.highlight),
                  ),
                if (f3 > 0)
                  Expanded(
                    flex: (f3 * 1000).round().clamp(1, 1000),
                    child: Container(color: Brand.zoneTones[4]),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _dot(p.good, 'Easy ${z1Pct.toStringAsFixed(0)}%', p.textMuted),
            const SizedBox(width: 12),
            _dot(p.highlight, 'Mod ${z2Pct.toStringAsFixed(0)}%', p.textMuted),
            const SizedBox(width: 12),
            _dot(Brand.zoneTones[4], 'Hard ${z3Pct.toStringAsFixed(0)}%', p.textMuted),
          ],
        ),
      ],
    );
  }

  Widget _dot(Color c, String label, Color textColor) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(label, style: AppType.caption(textColor, size: 11)),
        ],
      );
}

/// Interactive multi-track run scrub chart:
/// Elevation area fill + GAP pace line + HR line + cadence-lock highlight.
class ZenRunScrubChart extends StatefulWidget {
  final List<RunScrubPoint> points;
  final double height;

  const ZenRunScrubChart({
    super.key,
    required this.points,
    this.height = 170,
  });

  @override
  State<ZenRunScrubChart> createState() => _ZenRunScrubChartState();
}

class _ZenRunScrubChartState extends State<ZenRunScrubChart> {
  int? _activeIdx;

  String _fmtPace(double? secPerKm) {
    if (secPerKm == null || secPerKm <= 0 || secPerKm > 1200) return '—';
    final s = secPerKm.round();
    return "${s ~/ 60}'${(s % 60).toString().padLeft(2, '0')}\"";
  }

  void _updateScrub(Offset local, double width) {
    if (widget.points.isEmpty || width <= 0) return;
    final frac = (local.dx / width).clamp(0.0, 1.0);
    final idx = (frac * (widget.points.length - 1)).round();
    if (idx != _activeIdx) setState(() => _activeIdx = idx);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (widget.points.length < 2) {
      return SizedBox(
        height: 60,
        child: Center(
          child: Text('No time-series stream',
              style: AppType.caption(p.textMuted, size: 12)),
        ),
      );
    }
    final active = _activeIdx != null ? widget.points[_activeIdx!] : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _legendDot(p.accent, 'GAP'),
            const SizedBox(width: 10),
            _legendDot(Brand.zoneTones[4], 'HR'),
            const SizedBox(width: 10),
            _legendDot(p.textMuted.withValues(alpha: 0.45), 'Elev'),
            const Spacer(),
            if (active != null)
              Text(
                '${(active.distM / 1000).toStringAsFixed(2)}km · '
                'GAP ${_fmtPace(active.gapSecPerKm)} · '
                '${active.hrBpm != null ? '${active.hrBpm!.round()}bpm' : '—'}',
                style: AppType.numeric(p.textPrimary, size: 11, weight: 640),
              )
            else
              Text('Drag to inspect',
                  style: AppType.caption(p.textMuted, size: 10.5)),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (ctx, box) => GestureDetector(
            onHorizontalDragStart: (d) => _updateScrub(d.localPosition, box.maxWidth),
            onHorizontalDragUpdate: (d) => _updateScrub(d.localPosition, box.maxWidth),
            onHorizontalDragEnd: (_) => setState(() => _activeIdx = null),
            onTapDown: (d) => _updateScrub(d.localPosition, box.maxWidth),
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: CustomPaint(
                painter: _RunScrubPainter(
                  points: widget.points,
                  activeIdx: _activeIdx,
                  gapColor: p.accent,
                  hrColor: Brand.zoneTones[4],
                  elevColor: p.textMuted.withValues(alpha: p.isDark ? 0.16 : 0.14),
                  suspectColor: p.highlight.withValues(alpha: 0.22),
                  gridColor: p.textMuted.withValues(alpha: 0.14),
                  cursorColor: p.textPrimary.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _legendDot(Color c, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(label, style: AppType.caption(context.palette.textMuted, size: 10.5)),
        ],
      );
}

class _RunScrubPainter extends CustomPainter {
  final List<RunScrubPoint> points;
  final int? activeIdx;
  final Color gapColor;
  final Color hrColor;
  final Color elevColor;
  final Color suspectColor;
  final Color gridColor;
  final Color cursorColor;

  _RunScrubPainter({
    required this.points,
    required this.activeIdx,
    required this.gapColor,
    required this.hrColor,
    required this.elevColor,
    required this.suspectColor,
    required this.gridColor,
    required this.cursorColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    if (n < 2) return;
    final w = size.width;
    final h = size.height;

    // Subtle horizontal gridlines
    final gp = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final frac in const [0.25, 0.5, 0.75]) {
      canvas.drawLine(Offset(0, h * frac), Offset(w, h * frac), gp);
    }

    double xOf(int i) => (i / (n - 1)) * w;

    // 1. Cadence-lock suspect highlight bands
    final sp = Paint()..color = suspectColor;
    for (var i = 0; i < n; i++) {
      if (points[i].hrSuspect) {
        final x1 = xOf(i);
        final x2 = i + 1 < n ? xOf(i + 1) : w;
        canvas.drawRect(Rect.fromLTRB(x1, 0, x2, h), sp);
      }
    }

    // 2. Elevation area fill (bottom 55% of canvas)
    final alts = points.map((p) => p.altM).whereType<double>().toList();
    if (alts.length >= 2) {
      final minA = alts.reduce(math.min);
      final maxA = alts.reduce(math.max);
      final spanA = math.max(5.0, maxA - minA);
      final path = Path()..moveTo(0, h);
      for (var i = 0; i < n; i++) {
        final a = points[i].altM;
        if (a == null) continue;
        final y = h - ((a - minA) / spanA) * (h * 0.45) - 4;
        path.lineTo(xOf(i), y);
      }
      path
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(path, Paint()..color = elevColor);
    }

    // 3. GAP pace line (faster = higher on chart -> invert sec/km)
    final gaps = points
        .map((p) => p.gapSecPerKm)
        .whereType<double>()
        .where((v) => v > 150 && v < 900)
        .toList();
    if (gaps.length >= 2) {
      final minG = gaps.reduce(math.min);
      final maxG = gaps.reduce(math.max);
      final spanG = math.max(30.0, maxG - minG);
      final path = Path();
      var started = false;
      for (var i = 0; i < n; i++) {
        final g = points[i].gapSecPerKm;
        if (g == null || g <= 150 || g >= 900) continue;
        final y = 8 + ((g - minG) / spanG) * (h - 20);
        if (!started) {
          path.moveTo(xOf(i), y);
          started = true;
        } else {
          path.lineTo(xOf(i), y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = gapColor
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    // 4. HR line
    final hrs = points
        .map((p) => p.hrBpm)
        .whereType<double>()
        .where((v) => v > 40 && v < 220)
        .toList();
    if (hrs.length >= 2) {
      final minH = math.max(60.0, hrs.reduce(math.min) - 5);
      final maxH = math.min(210.0, hrs.reduce(math.max) + 5);
      final spanH = math.max(20.0, maxH - minH);
      final path = Path();
      var started = false;
      for (var i = 0; i < n; i++) {
        final hr = points[i].hrBpm;
        if (hr == null || hr <= 40 || hr >= 220) continue;
        final y = h - 10 - ((hr - minH) / spanH) * (h - 20);
        if (!started) {
          path.moveTo(xOf(i), y);
          started = true;
        } else {
          path.lineTo(xOf(i), y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = hrColor
          ..strokeWidth = 1.8
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    // 5. Active scrub cursor
    if (activeIdx != null && activeIdx! >= 0 && activeIdx! < n) {
      final x = xOf(activeIdx!);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, h),
        Paint()
          ..color = cursorColor
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RunScrubPainter old) =>
      old.points != points || old.activeIdx != activeIdx;
}
