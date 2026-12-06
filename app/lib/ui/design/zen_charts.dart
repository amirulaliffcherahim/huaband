import 'dart:math' as math;

import 'package:flutter/material.dart';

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
