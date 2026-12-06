import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
                    child: Container(color: p.chartGood),
                  ),
                if (f2 > 0)
                  Expanded(
                    flex: (f2 * 1000).round().clamp(1, 1000),
                    child: Container(color: p.chartWarn),
                  ),
                if (f3 > 0)
                  Expanded(
                    flex: (f3 * 1000).round().clamp(1, 1000),
                    child: Container(color: p.chartHr),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _dot(p.chartGood, 'Easy ${z1Pct.toStringAsFixed(0)}%', p.textMuted),
            const SizedBox(width: 12),
            _dot(p.chartWarn, 'Mod ${z2Pct.toStringAsFixed(0)}%', p.textMuted),
            const SizedBox(width: 12),
            _dot(p.chartHr, 'Hard ${z3Pct.toStringAsFixed(0)}%', p.textMuted),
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
  final ValueNotifier<int?> _activeIdx = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _activeIdx.dispose();
    super.dispose();
  }

  String _fmtPace(double? secPerKm) {
    if (secPerKm == null || secPerKm <= 0 || secPerKm > 1200) return '—';
    final s = secPerKm.round();
    return "${s ~/ 60}'${(s % 60).toString().padLeft(2, '0')}\"";
  }

  void _updateScrub(Offset local, double width) {
    if (widget.points.isEmpty || width <= 0) return;
    final frac = (local.dx / width).clamp(0.0, 1.0);
    final idx = (frac * (widget.points.length - 1)).round();
    if (idx != _activeIdx.value) {
      HapticFeedback.selectionClick();
      _activeIdx.value = idx;
    }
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

    final hasHr = widget.points
        .any((pt) => pt.hrBpm != null && pt.hrBpm! > 40 && pt.hrBpm! < 220);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _legendDot(p.chartPace, 'GAP'),
            if (hasHr) ...[
              const SizedBox(width: 10),
              _legendDot(p.chartHr, 'HR'),
            ],
            const SizedBox(width: 10),
            _legendDot(p.chartElev.withValues(alpha: 0.65), 'Elev'),
            const Spacer(),
            ValueListenableBuilder<int?>(
              valueListenable: _activeIdx,
              builder: (_, idx, __) {
                final active = idx != null ? widget.points[idx] : null;
                if (active == null) {
                  return Text('Drag to inspect',
                      style: AppType.caption(p.textMuted, size: 10.5));
                }
                return Text(
                  '${(active.distM / 1000).toStringAsFixed(2)}km · '
                  'GAP ${_fmtPace(active.gapSecPerKm)} · '
                  '${active.hrBpm != null ? '${active.hrBpm!.round()}bpm' : '—'}',
                  style: AppType.numeric(p.textPrimary, size: 11, weight: 640),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (ctx, box) => GestureDetector(
            onHorizontalDragStart: (d) => _updateScrub(d.localPosition, box.maxWidth),
            onHorizontalDragUpdate: (d) => _updateScrub(d.localPosition, box.maxWidth),
            onHorizontalDragEnd: (_) => _activeIdx.value = null,
            onTapDown: (d) => _updateScrub(d.localPosition, box.maxWidth),
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      willChange: false,
                      painter: _RunScrubPainter(
                        points: widget.points,
                        activeIdx: null,
                        gapColor: p.chartPace,
                        hrColor: p.chartHr,
                        elevColor:
                            p.chartElev.withValues(alpha: p.isDark ? 0.22 : 0.18),
                        suspectColor: p.chartWarn.withValues(alpha: 0.22),
                        gridColor: p.textMuted.withValues(alpha: 0.14),
                        cursorColor: p.textPrimary.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: _HairlineCursorPainter(
                      activeIdx: _activeIdx,
                      count: widget.points.length,
                      color: p.textPrimary.withValues(alpha: 0.55),
                    ),
                  ),
                ],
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

    // 3. GAP pace line (faster = higher on chart -> invert sec/km),
    // clamped to [3'00"/km, 12'00"/km] with 3-point moving average for clean display
    final rawGap = <double?>[
      for (final pt in points)
        (pt.gapSecPerKm != null && pt.gapSecPerKm! > 120)
            ? pt.gapSecPerKm!.clamp(180.0, 720.0)
            : null,
    ];
    final smoothGap = <double?>[
      for (var i = 0; i < n; i++)
        () {
          final vals = <double>[];
          for (var j = math.max(0, i - 1); j <= math.min(n - 1, i + 1); j++) {
            if (rawGap[j] != null) vals.add(rawGap[j]!);
          }
          if (vals.isEmpty) return null;
          return vals.reduce((a, b) => a + b) / vals.length;
        }(),
    ];
    final gaps = smoothGap.whereType<double>().toList();
    if (gaps.length >= 2) {
      final minG = gaps.reduce(math.min);
      final maxG = gaps.reduce(math.max);
      final spanG = math.max(30.0, maxG - minG);
      final path = Path();
      var started = false;
      for (var i = 0; i < n; i++) {
        final g = smoothGap[i];
        if (g == null) continue;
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

/// Performance Management Chart (CTL Fitness, ATL Fatigue, TSB shaded Form).
class ZenPmcChart extends StatefulWidget {
  final List<Map<String, dynamic>> series;
  final double height;

  const ZenPmcChart({
    super.key,
    required this.series,
    this.height = 165,
  });

  @override
  State<ZenPmcChart> createState() => _ZenPmcChartState();
}

class _ZenPmcChartState extends State<ZenPmcChart> {
  final ValueNotifier<int?> _activeIdx = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _activeIdx.dispose();
    super.dispose();
  }

  void _scrub(Offset pos, double w) {
    if (widget.series.isEmpty || w <= 0) return;
    final i = ((pos.dx / w).clamp(0.0, 1.0) * (widget.series.length - 1)).round();
    if (i != _activeIdx.value) {
      HapticFeedback.selectionClick();
      _activeIdx.value = i;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (widget.series.length < 2) {
      return SizedBox(
        height: 60,
        child: Center(
          child: Text('Not enough training days for PMC yet',
              style: AppType.caption(p.textMuted, size: 12)),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _dot(p.chartPace, 'CTL'),
            const SizedBox(width: 10),
            _dot(p.chartHr, 'ATL'),
            const SizedBox(width: 10),
            _dot(p.chartGood, 'TSB'),
            const Spacer(),
            ValueListenableBuilder<int?>(
              valueListenable: _activeIdx,
              builder: (_, idx, __) {
                final sel = idx != null ? widget.series[idx] : null;
                final selPmc = (sel?['pmc'] as Map?)?.cast<String, dynamic>();
                if (sel == null || selPmc == null) {
                  return Text('Drag to inspect',
                      style: AppType.caption(p.textMuted, size: 10.5));
                }
                return Text(
                  '${sel['date']} · CTL ${(selPmc['run_ctl'] as num?)?.toStringAsFixed(1) ?? '—'} · '
                  'ATL ${(selPmc['run_atl'] as num?)?.toStringAsFixed(1) ?? '—'} · '
                  'TSB ${(selPmc['run_tsb'] as num?)?.toStringAsFixed(1) ?? '—'}',
                  style: AppType.numeric(p.textPrimary, size: 10.5, weight: 640),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, box) => GestureDetector(
            onHorizontalDragStart: (d) => _scrub(d.localPosition, box.maxWidth),
            onHorizontalDragUpdate: (d) => _scrub(d.localPosition, box.maxWidth),
            onHorizontalDragEnd: (_) => _activeIdx.value = null,
            onTapDown: (d) => _scrub(d.localPosition, box.maxWidth),
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      willChange: false,
                      painter: _PmcPainter(
                        series: widget.series,
                        activeIdx: null,
                        ctlColor: p.chartPace,
                        atlColor: p.chartHr,
                        freshColor: p.chartGood.withValues(alpha: 0.22),
                        fatigueColor: p.chartWarn.withValues(alpha: 0.22),
                        gridColor: p.textMuted.withValues(alpha: 0.14),
                        cursorColor: p.textPrimary.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: _HairlineCursorPainter(
                      activeIdx: _activeIdx,
                      count: widget.series.length,
                      color: p.textPrimary.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _dot(Color c, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(label,
              style: AppType.caption(context.palette.textMuted, size: 10.5)),
        ],
      );
}

class _PmcPainter extends CustomPainter {
  final List<Map<String, dynamic>> series;
  final int? activeIdx;
  final Color ctlColor;
  final Color atlColor;
  final Color freshColor;
  final Color fatigueColor;
  final Color gridColor;
  final Color cursorColor;

  _PmcPainter({
    required this.series,
    required this.activeIdx,
    required this.ctlColor,
    required this.atlColor,
    required this.freshColor,
    required this.fatigueColor,
    required this.gridColor,
    required this.cursorColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = series.length;
    if (n < 2) return;
    final w = size.width;
    final h = size.height;

    final ctls = <double>[];
    final atls = <double>[];
    final tsbs = <double>[];
    for (final d in series) {
      final p = (d['pmc'] as Map?) ?? const {};
      ctls.add((p['run_ctl'] as num?)?.toDouble() ?? 0);
      atls.add((p['run_atl'] as num?)?.toDouble() ?? 0);
      tsbs.add((p['run_tsb'] as num?)?.toDouble() ?? 0);
    }

    final allVals = [...ctls, ...atls, ...tsbs, 0.0];
    final minV = allVals.reduce(math.min) - 3;
    final maxV = allVals.reduce(math.max) + 3;
    final span = math.max(10.0, maxV - minV);
    double xOf(int i) => (i / (n - 1)) * w;
    double yOf(double v) => h - 8 - ((v - minV) / span) * (h - 16);

    // Zero baseline
    final y0 = yOf(0);
    canvas.drawLine(
      Offset(0, y0),
      Offset(w, y0),
      Paint()
        ..color = gridColor
        ..strokeWidth = 1.2,
    );

    // TSB shaded area around zero
    for (var i = 0; i < n - 1; i++) {
      final t = tsbs[i];
      final t2 = tsbs[i + 1];
      final poly = Path()
        ..moveTo(xOf(i), y0)
        ..lineTo(xOf(i), yOf(t))
        ..lineTo(xOf(i + 1), yOf(t2))
        ..lineTo(xOf(i + 1), y0)
        ..close();
      canvas.drawPath(poly, Paint()..color = (t + t2) >= 0 ? freshColor : fatigueColor);
    }

    void drawLine(List<double> vals, Color color, double stroke) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final pt = Offset(xOf(i), yOf(vals[i]));
        if (i == 0) path.moveTo(pt.dx, pt.dy);
        else path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = stroke
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    drawLine(atls, atlColor, 1.8);
    drawLine(ctls, ctlColor, 2.2);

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
  bool shouldRepaint(covariant _PmcPainter old) =>
      old.series != series || old.activeIdx != activeIdx;
}

/// 60-day Nocturnal RHR dots inside a translucent ±0.5 SD SWC corridor.
class ZenCorridorChart extends StatelessWidget {
  final List<Map<String, dynamic>> series;
  final double height;

  const ZenCorridorChart({
    super.key,
    required this.series,
    this.height = 110,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final slice = series.length > 60 ? series.sublist(series.length - 60) : series;
    final pts = <({int idx, double rhr, double? mean, double? sd})>[];
    for (var i = 0; i < slice.length; i++) {
      final rec = (slice[i]['recovery'] as Map?) ?? const {};
      final r = (rec['nocturnal_rhr_bpm'] as num?)?.toDouble();
      if (r != null) {
        pts.add((
          idx: i,
          rhr: r,
          mean: (rec['rhr_60d_mean'] as num?)?.toDouble(),
          sd: (rec['rhr_60d_sd'] as num?)?.toDouble(),
        ));
      }
    }
    if (pts.length < 3) {
      return SizedBox(
        height: 46,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Building 60-day nocturnal RHR SWC baseline (${pts.length}/3 nights worn).',
            style: AppType.caption(p.textMuted, size: 12),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _CorridorPainter(
          totalDays: slice.length,
          points: pts,
          corridorColor: p.good.withValues(alpha: 0.16),
          dotColor: p.accent,
          meanColor: p.good,
        ),
      ),
    );
  }
}

class _CorridorPainter extends CustomPainter {
  final int totalDays;
  final List<({int idx, double rhr, double? mean, double? sd})> points;
  final Color corridorColor;
  final Color dotColor;
  final Color meanColor;

  _CorridorPainter({
    required this.totalDays,
    required this.points,
    required this.corridorColor,
    required this.dotColor,
    required this.meanColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final hrs = points.map((p) => p.rhr).toList();
    final minV = hrs.reduce(math.min) - 3;
    final maxV = hrs.reduce(math.max) + 3;
    final span = math.max(8.0, maxV - minV);
    double xOf(int idx) => totalDays <= 1 ? w / 2 : (idx / (totalDays - 1)) * w;
    double yOf(double v) => h - 8 - ((v - minV) / span) * (h - 16);

    final last = points.last;
    if (last.mean != null) {
      final sd = math.max(1.0, last.sd ?? 1.5);
      final top = yOf(last.mean! + 0.5 * sd);
      final bot = yOf(last.mean! - 0.5 * sd);
      canvas.drawRect(Rect.fromLTRB(0, top, w, bot), Paint()..color = corridorColor);
      final ym = yOf(last.mean!);
      canvas.drawLine(
        Offset(0, ym),
        Offset(w, ym),
        Paint()
          ..color = meanColor.withValues(alpha: 0.6)
          ..strokeWidth = 1.2,
      );
    }

    final line = Path();
    for (var i = 0; i < points.length; i++) {
      final pt = Offset(xOf(points[i].idx), yOf(points[i].rhr));
      if (i == 0) line.moveTo(pt.dx, pt.dy);
      else line.lineTo(pt.dx, pt.dy);
      canvas.drawCircle(pt, 3.2, Paint()..color = dotColor);
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = dotColor.withValues(alpha: 0.65)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _CorridorPainter old) => old.points != points;
}

/// Sleep hypnogram with overnight HR curve overlaid across the same timeline.
class ZenSleepHrChart extends StatelessWidget {
  final List<({int timestampSec, String stage})> sleepSamples;
  final List<({int timestampSec, int hr})> hrSamples;

  const ZenSleepHrChart({
    super.key,
    required this.sleepSamples,
    required this.hrSamples,
  });

  @override
  Widget build(BuildContext context) {
    if (sleepSamples.isEmpty) return const SizedBox.shrink();
    final start = sleepSamples.first.timestampSec;
    final end = sleepSamples.last.timestampSec;
    final span = math.max(1, end - start);
    final overnightHr = hrSamples
        .where((s) => s.timestampSec >= start && s.timestampSec <= end && s.hr > 35)
        .toList();

    return Stack(
      children: [
        ZenStageChart(samples: sleepSamples),
        if (overnightHr.length >= 3)
          Positioned.fill(
            left: 42,
            bottom: 18,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _OvernightHrPainter(
                  samples: overnightHr,
                  start: start,
                  span: span,
                  color: Brand.zoneTones[4].withValues(alpha: 0.85),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OvernightHrPainter extends CustomPainter {
  final List<({int timestampSec, int hr})> samples;
  final int start;
  final int span;
  final Color color;

  _OvernightHrPainter({
    required this.samples,
    required this.start,
    required this.span,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final hrs = samples.map((s) => s.hr.toDouble()).toList();
    final minH = hrs.reduce(math.min) - 3;
    final maxH = hrs.reduce(math.max) + 3;
    final hSpan = math.max(10.0, maxH - minH);
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = ((samples[i].timestampSec - start) / span).clamp(0.0, 1.0) * size.width;
      final y = size.height - 6 - ((samples[i].hr - minH) / hSpan) * (size.height - 12);
      if (i == 0) path.moveTo(x, y);
      else path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _OvernightHrPainter old) => old.samples != samples;
}

/// Horizontally scrollable bar chart with a PINNED left Y-axis so scale labels
/// never disappear while scrolling through 52 weeks / 12 months / years.
class ZenScrollableBarChart extends StatelessWidget {
  final List<({String label, double value})> bars;
  final double height;
  final Color color;
  final String unit;
  final double barSlotWidth;

  const ZenScrollableBarChart({
    super.key,
    required this.bars,
    required this.color,
    this.height = 128,
    this.unit = 'km',
    this.barSlotWidth = 38,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (bars.isEmpty) {
      return SizedBox(
        height: 48,
        child: Center(
          child: Text('No data in range',
              style: AppType.caption(p.textMuted, size: 12)),
        ),
      );
    }
    final maxV = math.max(
        1.0, bars.map((b) => b.value).reduce((a, b) => a > b ? a : b));
    final midV = maxV / 2;

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Pinned left Y-axis
          SizedBox(
            width: 36,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 20, top: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${maxV.round()}$unit',
                      style: AppType.numeric(p.textMuted, size: 9.5, weight: 560)),
                  Text('${midV.round()}',
                      style: AppType.numeric(p.textMuted, size: 9.5, weight: 520)),
                  Text('0',
                      style: AppType.numeric(p.textMuted, size: 9.5, weight: 520)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Colors.transparent, Colors.white, Colors.white],
                stops: [0.0, 0.04, 1.0],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true, // opens at the newest bar, scrolls smoothly left
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < bars.length; i++)
                    SizedBox(
                      width: barSlotWidth,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (bars[i].value > 0)
                            Text(
                              bars[i].value >= 10
                                  ? '${bars[i].value.round()}'
                                  : bars[i].value.toStringAsFixed(1),
                              style: AppType.numeric(p.textMuted,
                                  size: 9.5, weight: 600),
                            )
                          else
                            const SizedBox(height: 12),
                          const SizedBox(height: 3),
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor:
                                    (bars[i].value / maxV).clamp(0.03, 1.0),
                                child: Container(
                                  width: 22,
                                  decoration: BoxDecoration(
                                    color: i == bars.length - 1
                                        ? color
                                        : color.withValues(alpha: 0.45),
                                    borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(6)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            bars[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: AppType.caption(p.textMuted, size: 9.5),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Strava-style Day-of-Period (Day 1..N) Cumulative Volume Comparison Chart.
/// Previous period renders full dashed line; current period caps at today (Day k)
/// with exact delta computed at Day k.
class ZenCumulativeChart extends StatelessWidget {
  final CumulativeCurve curve;
  final List<({String label, double value})> weeklyTotals;
  final double height;

  const ZenCumulativeChart({
    super.key,
    required this.curve,
    this.weeklyTotals = const [],
    this.height = 120,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ahead = curve.deltaKm >= 0;
    final nonZeroWeeks = weeklyTotals.where((w) => w.value > 0).toList();
    final peakWeek = nonZeroWeeks.isEmpty
        ? null
        : nonZeroWeeks.reduce((a, b) => a.value >= b.value ? a : b);
    final totalWeeklyKm =
        weeklyTotals.fold<double>(0, (sum, w) => sum + w.value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Cumulative (${curve.currentLabel} vs ${curve.previousLabel})',
              style: AppType.label(p.textMuted, size: 11.5),
            ),
            const Spacer(),
            Text(
              '${ahead ? '+' : ''}${curve.deltaKm.toStringAsFixed(1)} km',
              style: AppType.numeric(
                ahead ? p.good : p.highlight,
                size: 12,
                weight: 700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _CumulativePainter(
              currentKm: curve.currentKm,
              previousKm: curve.previousKm,
              curColor: p.accent,
              fillColor: p.accent.withValues(alpha: p.isDark ? 0.18 : 0.12),
              prevColor: p.textMuted.withValues(alpha: 0.55),
              gridColor: p.textMuted.withValues(alpha: 0.14),
            ),
          ),
        ),
        if (weeklyTotals.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                'Weekly total (${weeklyTotals.length}w)',
                style: AppType.label(p.textMuted, size: 11.5),
              ),
              const Spacer(),
              Text(
                '${totalWeeklyKm.toStringAsFixed(1)} km'
                '${peakWeek != null ? ' · peak ${peakWeek.value.toStringAsFixed(1)} km' : ''}',
                style: AppType.numeric(p.chartPace, size: 11.5, weight: 650),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 54,
            width: double.infinity,
            child: CustomPaint(
              painter: _WeeklyTotalMiniPainter(
                bars: weeklyTotals,
                barColor: p.chartPace,
                latestColor: p.accent,
                gridColor: p.textMuted.withValues(alpha: 0.14),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _WeeklyTotalMiniPainter extends CustomPainter {
  final List<({String label, double value})> bars;
  final Color barColor;
  final Color latestColor;
  final Color gridColor;

  _WeeklyTotalMiniPainter({
    required this.bars,
    required this.barColor,
    required this.latestColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final n = bars.length;
    final maxV = math.max(1.0, bars.map((b) => b.value).reduce(math.max));
    final gp = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height - 1),
        Offset(size.width, size.height - 1), gp);

    const gap = 3.0;
    final bw = math.max(2.0, (size.width - (n - 1) * gap) / n);
    final pBase = Paint()..color = barColor.withValues(alpha: 0.72);
    final pLast = Paint()..color = latestColor;
    for (var i = 0; i < n; i++) {
      final frac = (bars[i].value / maxV).clamp(0.04, 1.0);
      final bh = frac * (size.height - 4);
      final x = i * (bw + gap);
      final y = size.height - bh - 1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, bw, bh), const Radius.circular(3)),
        i == n - 1 ? pLast : pBase,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyTotalMiniPainter old) =>
      old.bars != bars ||
      old.barColor != barColor ||
      old.latestColor != latestColor;
}

class _CumulativePainter extends CustomPainter {
  final List<double> currentKm;
  final List<double> previousKm;
  final Color curColor;
  final Color fillColor;
  final Color prevColor;
  final Color gridColor;

  _CumulativePainter({
    required this.currentKm,
    required this.previousKm,
    required this.curColor,
    required this.fillColor,
    required this.prevColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final totalPts = math.max(currentKm.length, previousKm.length);
    if (totalPts < 2) return;
    final w = size.width;
    final h = size.height;
    final maxV = math.max(
      5.0,
      [...currentKm, ...previousKm].fold<double>(0, math.max),
    );
    double xOf(int i) => (i / (totalPts - 1)) * w;
    double yOf(double v) => h - 6 - (v / maxV) * (h - 14);

    // Gridlines
    final gp = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, yOf(maxV / 2)), Offset(w, yOf(maxV / 2)), gp);
    canvas.drawLine(Offset(0, h - 6), Offset(w, h - 6), gp);

    // Previous period (dashed benchmark across full period)
    if (previousKm.length >= 2) {
      final pp = Paint()
        ..color = prevColor
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      for (var i = 0; i < previousKm.length - 1; i += 2) {
        canvas.drawLine(
          Offset(xOf(i), yOf(previousKm[i])),
          Offset(xOf(i + 1), yOf(previousKm[i + 1])),
          pp,
        );
      }
    }

    // Current period (solid + fill capped at today Day k)
    if (currentKm.isNotEmpty) {
      final line = Path();
      final fill = Path()..moveTo(0, h - 6);
      for (var i = 0; i < currentKm.length; i++) {
        final x = xOf(i);
        final y = yOf(currentKm[i]);
        if (i == 0) line.moveTo(x, y);
        else line.lineTo(x, y);
        fill.lineTo(x, y);
      }
      fill
        ..lineTo(xOf(currentKm.length - 1), h - 6)
        ..close();
      canvas.drawPath(fill, Paint()..color = fillColor);
      canvas.drawPath(
        line,
        Paint()
          ..color = curColor
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        Offset(xOf(currentKm.length - 1), yOf(currentKm.last)),
        3.5,
        Paint()..color = curColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CumulativePainter old) =>
      old.currentKm != currentKm || old.previousKm != previousKm;
}

/// Zero-rebuild crosshair overlay driven directly by `ValueNotifier<int?>`.
class _HairlineCursorPainter extends CustomPainter {
  final ValueNotifier<int?> activeIdx;
  final int count;
  final Color color;

  _HairlineCursorPainter({
    required this.activeIdx,
    required this.count,
    required this.color,
  }) : super(repaint: activeIdx);

  @override
  void paint(Canvas canvas, Size size) {
    final idx = activeIdx.value;
    if (idx == null || count < 2 || idx < 0 || idx >= count) return;
    final x = (idx / (count - 1)) * size.width;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = color
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _HairlineCursorPainter old) =>
      old.count != count || old.color != color;
}

/// Single-CustomPaint 26-week consistency heatmap (replaces 182 Container widgets).
class ZenHeatmap extends StatelessWidget {
  final List<int> levels;
  final double height;

  const ZenHeatmap({
    super.key,
    required this.levels,
    this.height = 92,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        const rows = 7;
        const gap = 3.0;
        final cols = (levels.length / rows).ceil().clamp(1, 52);
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
        final cell = ((w - (cols - 1) * gap) / cols).clamp(4.0, 28.0);
        final computedH = rows * cell + (rows - 1) * gap;
        return RepaintBoundary(
          child: SizedBox(
            height: computedH,
            width: double.infinity,
            child: CustomPaint(
              isComplex: true,
              willChange: false,
              painter: _HeatmapPainter(
                levels: levels,
                palette: [
                  p.textMuted.withValues(alpha: 0.12),
                  p.accent.withValues(alpha: 0.35),
                  p.accent.withValues(alpha: 0.60),
                  p.accent.withValues(alpha: 0.85),
                  p.good,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  final List<int> levels;
  final List<Color> palette;

  _HeatmapPainter({required this.levels, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty) return;
    const rows = 7;
    final cols = (levels.length / rows).ceil().clamp(1, 52);
    const gap = 3.0;
    final cell = (size.width - (cols - 1) * gap) / cols;
    if (cell <= 1) return;
    final paints = [for (final c in palette) Paint()..color = c];
    for (var i = 0; i < levels.length; i++) {
      final col = i ~/ rows;
      final row = i % rows;
      final lv = levels[i].clamp(0, paints.length - 1);
      final x = col * (cell + gap);
      final y = row * (cell + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, cell, cell), const Radius.circular(2.5)),
        paints[lv],
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter old) => old.levels != levels;
}
