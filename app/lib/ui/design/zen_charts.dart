import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/health_api.dart';
import 'app_colors.dart';
import 'app_copy.dart';
import 'app_typography.dart';
import 'zen_card.dart';

/** Painted X-label dx kept fully inside [0, width]. */
/// Cheap content signature so painters only repaint when data changes.
int objSeqSig(List<Object?>? list) {
  if (list == null) return -1;
  var h = 0x1fffffff & list.length;
  for (var i = 0; i < list.length; i += 7) {
    h = 0x1fffffff & (h * 31 + list[i].toString().hashCode);
  }
  if (list.isNotEmpty) {
    h = 0x1fffffff & (h * 31 + list.last.toString().hashCode);
  }
  return h;
}

double clampXLabel(double centre, double labelWidth, double width) {
  return (centre - labelWidth / 2)
      .clamp(2.0, math.max(2.0, width - labelWidth - 2));
}

/// Vertical bars for discrete comparison (per day, per hour, per zone).
/// Automatically scrolls left/right with a pinned Y-axis when there are many
/// bars; tap any bar (or long-press + drag) to snap a vertical crosshair and
/// read its exact value in the header.
class ZenBarChart extends StatefulWidget {
  final List<({String label, int value})> bars;
  final double height;
  final Color? color;
  final List<Color>? colors;
  final int? highlightIndex;
  final bool showValues;
  final String Function(int value)? format;
  final String? emptyLabel;
  final double barSlotWidth;

  const ZenBarChart({
    super.key,
    required this.bars,
    this.height = 140,
    this.color,
    this.colors,
    this.highlightIndex,
    this.showValues = true,
    this.format,
    this.emptyLabel,
    this.barSlotWidth = 34,
  });

  @override
  State<ZenBarChart> createState() => _ZenBarChartState();
}

class _ZenBarChartState extends State<ZenBarChart> {
  int? _selected;

  void _pickIdx(int i, int len, {bool toggle = false}) {
    final clamped = i.clamp(0, len - 1);
    if (toggle && _selected == clamped) {
      setState(() => _selected = null);
      return;
    }
    if (_selected != clamped) {
      HapticFeedback.selectionClick();
      setState(() => _selected = clamped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final data = [for (final b in widget.bars) if (b.value >= 0) b];
    if (data.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(widget.emptyLabel ?? 'No data yet',
              style: AppType.caption(p.textMuted)),
        ),
      );
    }
    final maxV = data.map((b) => b.value).reduce(math.max);
    final axis = computeNiceTicks(0, maxV.toDouble(), zeroBased: true);
    final top = axis.max <= 0 ? 1.0 : axis.max;
    final nonZero = [for (final b in data) if (b.value > 0) b.value];
    final avgV = nonZero.isEmpty
        ? 0
        : (nonZero.reduce((a, b) => a + b) / nonZero.length).round();
    final totalV = data.fold<int>(0, (s, b) => s + b.value);
    final sel = _selected != null ? _selected!.clamp(0, data.length - 1) : null;
    final focus = sel ?? (widget.highlightIndex ?? data.length - 1).clamp(0, data.length - 1);
    final tone = widget.color ?? p.accent;
    final fmt = widget.format ?? (int v) => '$v';

    return Semantics(
      label: data.map((b) => '${b.label} ${b.value}').join(', '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (sel != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
                ),
                Text(data[sel].label,
                    style: AppType.caption(p.textPrimary, size: 11.5)),
                const SizedBox(width: 8),
                Text(fmt(data[sel].value),
                    style: AppType.numeric(p.textPrimary, size: 13.5, weight: 700)),
              ] else ...[
                Text('Total ${fmt(totalV)}',
                    style: AppType.numeric(p.textPrimary, size: 12, weight: 650)),
              ],
              const Spacer(),
              Text(
                'Active avg ${fmt(avgV)} · Max ${fmt(maxV)}',
                style: AppType.numeric(p.textMuted, size: 10.5, weight: 560),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              const yAxisW = 36.0;
              final availW = math.max(80.0, box.maxWidth - yAxisW);
              final scrollable = data.length > 8 &&
                  data.length * widget.barSlotWidth > availW;
              final slotW = scrollable
                  ? widget.barSlotWidth
                  : availW / data.length;
              final canvasW = scrollable ? data.length * slotW : availW;
              // Strict bar width bounds: never stretch into giant slabs on 2-3 bars.
              final barW = (slotW * 0.56).clamp(10.0, 28.0);
              final showBarLabels = widget.showValues && slotW >= 32;
              final plotHeight = math.max(20.0, widget.height - 22);

              void pickAtDx(double dx, {bool toggle = false}) {
                final i = (dx / slotW).floor().clamp(0, data.length - 1);
                _pickIdx(i, data.length, toggle: toggle);
              }

              final barsRow = SizedBox(
                width: canvasW,
                height: widget.height,
                child: Stack(
                  children: [
                    Positioned.fill(
                      bottom: 22,
                      child: CustomPaint(
                        painter: _SimpleGridPainter(
                          gridColor: p.isDark
                              ? const Color(0x0FFFFFFF)
                              : p.cardBorder,
                          crosshairX: sel != null ? (sel + 0.5) * slotW : null,
                          crosshairColor: p.textPrimary.withValues(alpha: 0.45),
                          tickFracs: [
                            for (final t in axis.ticks)
                              (1.0 - (t / top)).clamp(0.0, 1.0),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < data.length; i++)
                          SizedBox(
                            width: slotW,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                SizedBox(
                                  height: plotHeight,
                                  child: Stack(
                                    alignment: Alignment.bottomCenter,
                                    children: [
                                      // Ghost track slot behind every bar
                                      Container(
                                        width: barW,
                                        height: plotHeight,
                                        decoration: BoxDecoration(
                                          color: p.isDark
                                              ? const Color(0x0AFFFFFF)
                                              : p.fill.withValues(alpha: 0.6),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                      ),
                                      if (data[i].value > 0)
                                        Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          children: [
                                            if (showBarLabels)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                    bottom: 4),
                                                child: Text(
                                                  fmt(data[i].value),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.clip,
                                                  style: AppType.numeric(
                                                    i == focus
                                                        ? p.textPrimary
                                                        : p.textMuted,
                                                    size: 9.5,
                                                    weight: i == focus
                                                        ? 700
                                                        : 540,
                                                  ),
                                                ),
                                              ),
                                            Container(
                                              height: ((plotHeight -
                                                          (showBarLabels
                                                              ? 18
                                                              : 0)) *
                                                      (data[i].value / top))
                                                  .clamp(4.0, plotHeight),
                                              width: barW,
                                              decoration: BoxDecoration(
                                                gradient: () {
                                                  final base =
                                                      widget.colors != null &&
                                                              i <
                                                                  widget.colors!
                                                                      .length
                                                          ? widget.colors![i]
                                                          : tone;
                                                  final dimmed =
                                                      sel != null && sel != i;
                                                  final topAlpha = dimmed
                                                      ? 0.35
                                                      : (i == focus
                                                          ? 1.0
                                                          : 0.85);
                                                  final botAlpha = dimmed
                                                      ? 0.14
                                                      : (i == focus
                                                          ? 0.42
                                                          : 0.32);
                                                  return LinearGradient(
                                                    begin: Alignment.topCenter,
                                                    end: Alignment.bottomCenter,
                                                    colors: [
                                                      base.withValues(
                                                          alpha: topAlpha),
                                                      base.withValues(
                                                          alpha: botAlpha),
                                                    ],
                                                  );
                                                }(),
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                        top: Radius.circular(6)),
                                              ),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  data[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: AppType.numeric(
                                    i == sel ? p.textPrimary : p.textMuted,
                                    size: 10,
                                    weight: i == sel ? 700 : 540,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );

              final interactive = scrollable
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => pickAtDx(d.localPosition.dx, toggle: true),
                      onLongPressStart: (d) => pickAtDx(d.localPosition.dx),
                      onLongPressMoveUpdate: (d) => pickAtDx(d.localPosition.dx),
                      child: barsRow,
                    )
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => pickAtDx(d.localPosition.dx, toggle: true),
                      onHorizontalDragStart: (d) => pickAtDx(d.localPosition.dx),
                      onHorizontalDragUpdate: (d) => pickAtDx(d.localPosition.dx),
                      child: barsRow,
                    );

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: yAxisW,
                    height: widget.height - 22,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6, top: 2),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final t in axis.ticks.reversed)
                            Text(
                              fmt(t.round()),
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: AppType.numeric(p.textMuted,
                                  size: 10, weight: 540),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: scrollable
                        ? ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Colors.transparent,
                                Colors.white,
                                Colors.white,
                              ],
                              stops: [0.0, 0.04, 1.0],
                            ).createShader(bounds),
                            blendMode: BlendMode.dstIn,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              reverse: true,
                              padding: const EdgeInsets.only(left: 8),
                              child: interactive,
                            ),
                          )
                        : interactive,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SimpleGridPainter extends CustomPainter {
  final Color gridColor;
  final double? crosshairX;
  final Color crosshairColor;
  final List<double>? tickFracs;

  _SimpleGridPainter({
    required this.gridColor,
    required this.crosshairX,
    required this.crosshairColor,
    this.tickFracs,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gp = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final fracs = tickFracs ?? const [0.0, 0.5, 1.0];
    for (final frac in fracs) {
      final y = frac * size.height;
      for (var x = 0.0; x < size.width; x += 7) {
        canvas.drawLine(
            Offset(x, y), Offset(math.min(x + 3.5, size.width), y), gp);
      }
    }
    if (crosshairX != null) {
      canvas.drawLine(
        Offset(crosshairX!, 0),
        Offset(crosshairX!, size.height),
        Paint()
          ..color = crosshairColor
          ..strokeWidth = 1.3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SimpleGridPainter old) =>
      old.crosshairX != crosshairX || old.gridColor != gridColor;
}

/// Apple Health / Oura style Min–Max Range Capsule Chart with Avg marker dot.
/// Built for heart rate & SpO2 where an average alone hides real lows & peaks.
/// Horizontally scrollable left/right with a pinned Y-axis; tap or long-press
/// + drag to inspect each bucket's exact Min · Avg · Max breakdown.
class ZenRangeBarChart extends StatefulWidget {
  final List<({String label, String detail, int min, int avg, int max})> buckets;
  final double height;
  final Color? color;
  final String unit;
  final int? referenceValue;
  final String? referenceLabel;
  final double slotWidth;
  final String? emptyLabel;

  const ZenRangeBarChart({
    super.key,
    required this.buckets,
    this.height = 190,
    this.color,
    this.unit = '',
    this.referenceValue,
    this.referenceLabel,
    this.slotWidth = 34,
    this.emptyLabel,
  });

  @override
  State<ZenRangeBarChart> createState() => _ZenRangeBarChartState();
}

class _ZenRangeBarChartState extends State<ZenRangeBarChart> {
  int? _selected;

  void _pick(double dx, double slotW, int len, {bool toggle = false}) {
    if (len == 0 || slotW <= 0) return;
    final i = (dx / slotW).floor().clamp(0, len - 1);
    if (toggle && _selected == i) {
      setState(() => _selected = null);
      return;
    }
    if (_selected != i) {
      HapticFeedback.selectionClick();
      setState(() => _selected = i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tone = widget.color ?? p.accent;
    final nonEmpty = [for (final b in widget.buckets) if (b.max > 0) b];
    if (nonEmpty.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(widget.emptyLabel ?? 'No range readings yet',
              style: AppType.caption(p.textMuted)),
        ),
      );
    }
    final data = widget.buckets;
    final allMin = nonEmpty.map((b) => b.min).reduce(math.min);
    final allMax = nonEmpty.map((b) => b.max).reduce(math.max);
    final allAvg =
        (nonEmpty.map((b) => b.avg).reduce((a, b) => a + b) / nonEmpty.length)
            .round();

    var rawMin = allMin.toDouble();
    var rawMax = allMax.toDouble();
    if (widget.referenceValue != null) {
      rawMin = math.min(rawMin, widget.referenceValue!.toDouble());
      rawMax = math.max(rawMax, widget.referenceValue!.toDouble());
    }
    final clampMax = widget.unit == '%'
        ? 100.0
        : widget.unit == 'bpm'
            ? (allMax / 10).ceil() * 10.0
            : null;
    final axis = computeNiceTicks(rawMin, rawMax, clampMax: clampMax);

    final sel = _selected != null ? _selected!.clamp(0, data.length - 1) : null;
    final u = widget.unit.isEmpty ? '' : ' ${widget.unit}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (sel != null && data[sel].max > 0) ...[
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
              ),
              Text(data[sel].detail,
                  style: AppType.caption(p.textPrimary, size: 11.5)),
              const SizedBox(width: 8),
              Text(
                '${data[sel].min}–${data[sel].max}$u',
                style: AppType.numeric(p.textPrimary, size: 13.5, weight: 700),
              ),
              const SizedBox(width: 6),
              Text(
                'avg ${data[sel].avg}',
                style: AppType.numeric(p.textMuted, size: 11.5, weight: 600),
              ),
            ] else ...[
              Text(
                'Range $allMin–$allMax$u',
                style: AppType.numeric(p.textPrimary, size: 13, weight: 700),
              ),
              const SizedBox(width: 8),
              Text(
                'Avg $allAvg$u',
                style: AppType.numeric(p.textMuted, size: 11.5, weight: 580),
              ),
            ],
            const Spacer(),
            if (widget.referenceLabel != null)
              Text(widget.referenceLabel!,
                  style: AppType.numeric(p.textMuted, size: 10.5, weight: 560)),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            const yAxisW = 36.0;
            final availW = math.max(80.0, box.maxWidth - yAxisW);
            final scrollable = data.length * widget.slotWidth > availW;
            final canvasW = scrollable
                ? math.min(4096.0, data.length * widget.slotWidth)
                : availW;
            final slotW = canvasW / data.length;

            final plot = SizedBox(
              width: canvasW,
              height: widget.height,
              child: CustomPaint(
                painter: _RangeCapsulePainter(
                  buckets: data,
                  minAxis: axis.min,
                  maxAxis: axis.max,
                  ticks: axis.ticks,
                  slotW: slotW,
                  selectedIdx: sel,
                  color: tone,
                  dotFill: p.card,
                  ghostColor: p.isDark
                      ? const Color(0x0AFFFFFF)
                      : p.fill.withValues(alpha: 0.6),
                  gridColor:
                      p.isDark ? const Color(0x0FFFFFFF) : p.cardBorder,
                  crosshairColor: p.textPrimary.withValues(alpha: 0.5),
                  labelColor: p.textMuted,
                  selectedLabelColor: p.textPrimary,
                  referenceValue: widget.referenceValue,
                  referenceColor: p.textMuted.withValues(alpha: 0.55),
                  dangerBelow: widget.unit == '%' ? widget.referenceValue : null,
                ),
              ),
            );

            final interactive = scrollable
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) =>
                        _pick(d.localPosition.dx, slotW, data.length, toggle: true),
                    onLongPressStart: (d) =>
                        _pick(d.localPosition.dx, slotW, data.length),
                    onLongPressMoveUpdate: (d) =>
                        _pick(d.localPosition.dx, slotW, data.length),
                    child: plot,
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) =>
                        _pick(d.localPosition.dx, slotW, data.length, toggle: true),
                    onHorizontalDragStart: (d) =>
                        _pick(d.localPosition.dx, slotW, data.length),
                    onHorizontalDragUpdate: (d) =>
                        _pick(d.localPosition.dx, slotW, data.length),
                    child: plot,
                  );

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: yAxisW,
                  height: widget.height - 20,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6, top: 4, bottom: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final t in axis.ticks.reversed)
                          Text('${t.round()}',
                              style: AppType.numeric(p.textMuted,
                                  size: 10, weight: 540)),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: scrollable
                      ? ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                            ],
                            stops: [0.0, 0.04, 1.0],
                          ).createShader(bounds),
                          blendMode: BlendMode.dstIn,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            padding: const EdgeInsets.only(left: 8),
                            child: interactive,
                          ),
                        )
                      : interactive,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RangeCapsulePainter extends CustomPainter {
  final List<({String label, String detail, int min, int avg, int max})> buckets;
  final double minAxis;
  final double maxAxis;
  final List<double> ticks;
  final double slotW;
  final int? selectedIdx;
  final Color color;
  final Color dotFill;
  final Color ghostColor;
  final Color gridColor;
  final Color crosshairColor;
  final Color labelColor;
  final Color selectedLabelColor;
  final int? referenceValue;
  final Color referenceColor;
  final int? dangerBelow;

  _RangeCapsulePainter({
    required this.buckets,
    required this.minAxis,
    required this.maxAxis,
    required this.ticks,
    required this.slotW,
    required this.selectedIdx,
    required this.color,
    required this.dotFill,
    required this.ghostColor,
    required this.gridColor,
    required this.crosshairColor,
    required this.labelColor,
    required this.selectedLabelColor,
    required this.referenceValue,
    required this.referenceColor,
    this.dangerBelow,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final plotH = size.height - 20;
    const pad = 8.0;
    final span = math.max(1.0, maxAxis - minAxis);
    double yFor(num v) =>
        (plotH - ((v - minAxis) / span) * (plotH - pad * 2) - pad)
            .clamp(pad, plotH - pad);

    // Subtle dashed horizontal gridlines at nice ticks
    final gp = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final tv in ticks) {
      final y = yFor(tv);
      for (var x = 0.0; x < size.width; x += 7) {
        canvas.drawLine(
            Offset(x, y), Offset(math.min(x + 3.5, size.width), y), gp);
      }
    }

    if (dangerBelow != null && dangerBelow! > minAxis) {
      final dy = yFor(dangerBelow!);
      canvas.drawRect(
        Rect.fromLTRB(0, dy, size.width, plotH - pad),
        Paint()..color = const Color(0x14F59E0B),
      );
    }

    if (referenceValue != null &&
        referenceValue! >= minAxis &&
        referenceValue! <= maxAxis) {
      final ry = yFor(referenceValue!);
      final dp = Paint()
        ..color = referenceColor
        ..strokeWidth = 1.1;
      for (var x = 0.0; x < size.width; x += 6) {
        canvas.drawLine(Offset(x, ry), Offset(math.min(x + 3, size.width), ry), dp);
      }
    }

    if (selectedIdx != null) {
      final cx = (selectedIdx! + 0.5) * slotW;
      canvas.drawLine(
        Offset(cx, 0),
        Offset(cx, plotH),
        Paint()
          ..color = crosshairColor
          ..strokeWidth = 1.3,
      );
    }

    const capW = 11.0;
    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final cx = (i + 0.5) * slotW;
      final isSel = selectedIdx == i;
      final dimmed = selectedIdx != null && !isSel;

      // Full-height rounded ghost track slot behind every bucket
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - capW / 2, pad, capW, plotH - pad * 2),
          const Radius.circular(capW / 2),
        ),
        Paint()..color = ghostColor,
      );

      if (b.max > 0) {
        final yTop = yFor(b.max);
        final yBot = yFor(b.min);
        final yAvg = yFor(b.avg);
        final capH = math.max(capW, yBot - yTop);
        final topAdjusted = (yBot - yTop) < capW ? yAvg - capW / 2 : yTop;

        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - capW / 2, topAdjusted, capW, capH),
          const Radius.circular(capW / 2),
        );
        canvas.drawRRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: dimmed ? 0.35 : 0.95),
                color.withValues(alpha: dimmed ? 0.18 : 0.55),
              ],
            ).createShader(rect.outerRect),
        );

        // Unmistakable ringed average dot: white fill with a 2dp stroke in the
        // capsule's own accent, so it reads in light mode too.
        if (!dimmed) {
          canvas.drawCircle(
            Offset(cx, yAvg),
            3.5,
            Paint()..color = Colors.white,
          );
          canvas.drawCircle(
            Offset(cx, yAvg),
            3.5,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }
      }

      // X-axis label
      final tp = TextPainter(
        text: TextSpan(
          text: b.label,
          style: AppType.numeric(
            isSel ? selectedLabelColor : labelColor,
            size: 10,
            weight: isSel ? 700 : 540,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: slotW);
      // Keep the first/last label inside the canvas: an unclamped centre put
      // half of "00h" off the left edge and cut "23h" on the right.
      final dx = clampXLabel(cx, tp.width, size.width);
      tp.paint(canvas, Offset(dx, plotH + 5));
    }
  }

  @override
  bool shouldRepaint(covariant _RangeCapsulePainter old) =>
      objSeqSig(old.buckets) != objSeqSig(buckets) ||
      old.selectedIdx != selectedIdx ||
      old.color != color;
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
/// Tap to lock crosshair, drag to scrub live (shows Distance · GAP · HR · Elev).
class ZenRunScrubChart extends StatefulWidget {
  final List<RunScrubPoint> points;
  final double height;

  const ZenRunScrubChart({
    super.key,
    required this.points,
    this.height = 220,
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

  void _updateScrub(double dx, double width, {bool toggleIfSame = false}) {
    if (widget.points.isEmpty || width <= 0) return;
    final frac = (dx / width).clamp(0.0, 1.0);
    final idx = (frac * (widget.points.length - 1)).round();
    if (toggleIfSame && _activeIdx.value == idx) {
      _activeIdx.value = null;
      return;
    }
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
                  return Text('Tap / drag to inspect',
                      style: AppType.caption(p.textMuted, size: 10.5));
                }
                final elevStr = active.altM != null
                    ? ' · ${active.altM!.round()}m'
                    : '';
                final cadStr = active.cadenceSpm != null && active.cadenceSpm! > 0
                    ? ' · ${active.cadenceSpm}spm'
                    : '';
                return Text(
                  '${(active.distM / 1000).toStringAsFixed(2)}km · '
                  'GAP ${_fmtPace(active.gapSecPerKm)} · '
                  '${active.hrBpm != null ? '${active.hrBpm!.round()}bpm' : '—'}$elevStr$cadStr',
                  style: AppType.numeric(p.textPrimary, size: 11, weight: 700),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (ctx, box) {
            final scrollable = widget.points.length > 160 &&
                widget.points.length * 3.5 > box.maxWidth;
            final canvasW = scrollable
                ? math.min(4096.0, widget.points.length * 3.5)
                : box.maxWidth;

            final stack = SizedBox(
              height: widget.height,
              width: canvasW,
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
                      color: p.textPrimary.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
            );

            if (scrollable) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _updateScrub(d.localPosition.dx, canvasW,
                      toggleIfSame: true),
                  onLongPressStart: (d) =>
                      _updateScrub(d.localPosition.dx, canvasW),
                  onLongPressMoveUpdate: (d) =>
                      _updateScrub(d.localPosition.dx, canvasW),
                  child: stack,
                ),
              );
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) =>
                  _updateScrub(d.localPosition.dx, canvasW, toggleIfSame: true),
              onHorizontalDragStart: (d) =>
                  _updateScrub(d.localPosition.dx, canvasW),
              onHorizontalDragUpdate: (d) =>
                  _updateScrub(d.localPosition.dx, canvasW),
              child: stack,
            );
          },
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
      objSeqSig(old.points) != objSeqSig(points) ||
      old.activeIdx != activeIdx;
}

/// Performance Management Chart (CTL Fitness, ATL Fatigue, TSB shaded Form).
class ZenPmcChart extends StatefulWidget {
  final List<Map<String, dynamic>> series;
  final double height;
  /// Simple mode: plain-language legend (Fitness / Fatigue / Freshness).
  final bool simple;

  const ZenPmcChart({
    super.key,
    required this.series,
    this.height = 205,
    this.simple = false,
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

  void _scrub(double dx, double w, {bool toggleIfSame = false}) {
    if (widget.series.isEmpty || w <= 0) return;
    final i = ((dx / w).clamp(0.0, 1.0) * (widget.series.length - 1)).round();
    if (toggleIfSame && _activeIdx.value == i) {
      _activeIdx.value = null;
      return;
    }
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

    final allVals = <double>[0];
    for (final d in widget.series) {
      final pmc = (d['pmc'] as Map?) ?? const {};
      allVals.add((pmc['run_ctl'] as num?)?.toDouble() ?? 0);
      allVals.add((pmc['run_atl'] as num?)?.toDouble() ?? 0);
      allVals.add((pmc['run_tsb'] as num?)?.toDouble() ?? 0);
    }
    // One nice-number domain, shared verbatim with _PmcPainter, so the pinned
    // ticks and the plotted curves cannot disagree. targetCount 5 keeps the
    // step at 10 for a ~38 max instead of jumping to 60 and squashing the curves.
    final axis = computeNiceTicks(
      allVals.reduce(math.min),
      allVals.reduce(math.max),
      targetCount: 5,
    );
    // Bind the domain to the ticks we actually draw, so no orphan tick can sit
    // outside [minY, maxY] and paint above the card title.
    final ctlTicks = axis.ticks;
    final domainMin = ctlTicks.isEmpty ? axis.min : ctlTicks.first;
    final domainMax = ctlTicks.isEmpty ? axis.max : ctlTicks.last;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _dot(p.chartPace, widget.simple ? 'Fitness' : 'CTL'),
            const SizedBox(width: 10),
            _dot(p.chartHr, widget.simple ? 'Fatigue' : 'ATL'),
            const SizedBox(width: 10),
            _dot(p.chartGood, widget.simple ? 'Freshness' : 'TSB'),
            const Spacer(),
            ValueListenableBuilder<int?>(
              valueListenable: _activeIdx,
              builder: (_, idx, __) {
                final sel = idx != null
                    ? widget.series[idx.clamp(0, widget.series.length - 1)]
                    : widget.series.last;
                final selPmc = (sel['pmc'] as Map?)?.cast<String, dynamic>();
                if (selPmc == null) {
                  return Text('Tap / drag to inspect',
                      style: AppType.caption(p.textMuted, size: 10.5));
                }
                return Text(
                  widget.simple
                      ? '${sel['date']} · Fitness ${(selPmc['run_ctl'] as num?)?.toStringAsFixed(1) ?? '—'} · '
                          'Fatigue ${(selPmc['run_atl'] as num?)?.toStringAsFixed(1) ?? '—'} · '
                          'Freshness ${(selPmc['run_tsb'] as num?)?.toStringAsFixed(1) ?? '—'}'
                      : '${sel['date']} · CTL ${(selPmc['run_ctl'] as num?)?.toStringAsFixed(1) ?? '—'} · '
                          'ATL ${(selPmc['run_atl'] as num?)?.toStringAsFixed(1) ?? '—'} · '
                          'TSB ${(selPmc['run_tsb'] as num?)?.toStringAsFixed(1) ?? '—'}',
                  style: AppType.numeric(
                    idx != null ? p.textPrimary : p.textSecondary,
                    size: 10.5,
                    weight: idx != null ? 700 : 600,
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, box) {
            const yAxisW = 30.0;
            final availW = math.max(120.0, box.maxWidth - yAxisW);
            const dayPx = 9.0;
            final scrollable = widget.series.length * dayPx > availW;
            final canvasW = scrollable
                ? math.min(4096.0, widget.series.length * dayPx)
                : availW;

            final stack = SizedBox(
              height: widget.height,
              width: canvasW,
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
                        freshColor: const Color(0x382DD4BF), // Coastal Teal @ 22%
                        fatigueColor: const Color(0x33FB7185), // Soft Coral @ 20%
                        gridColor: p.isDark
                            ? const Color(0x0FFFFFFF)
                            : p.cardBorder,
                        cursorColor: p.textPrimary.withValues(alpha: 0.5),
                        minY: domainMin,
                        maxY: domainMax,
                        ticks: ctlTicks,
                        bottomGutter: 18,
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: _HairlineCursorPainter(
                      activeIdx: _activeIdx,
                      count: widget.series.length,
                      color: p.textPrimary.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
            );

            final interactive = scrollable
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) =>
                        _scrub(d.localPosition.dx, canvasW, toggleIfSame: true),
                    onLongPressStart: (d) => _scrub(d.localPosition.dx, canvasW),
                    onLongPressMoveUpdate: (d) =>
                        _scrub(d.localPosition.dx, canvasW),
                    child: stack,
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) =>
                        _scrub(d.localPosition.dx, canvasW, toggleIfSame: true),
                    onHorizontalDragStart: (d) =>
                        _scrub(d.localPosition.dx, canvasW),
                    onHorizontalDragUpdate: (d) =>
                        _scrub(d.localPosition.dx, canvasW),
                    child: stack,
                  );

            String shortDate(int i) {
              final s = '${widget.series[i]['date'] ?? ''}';
              final parts = s.split('-');
              return parts.length == 3 ? '${parts[1]}/${parts[2]}' : s;
            }
            final tickCount = math.max(2, math.min(6, (canvasW / 85).floor()));
            final tickIndices = <int>{0, widget.series.length - 1};
            for (var t = 1; t < tickCount - 1; t++) {
              tickIndices.add(((t / (tickCount - 1)) * (widget.series.length - 1)).round());
            }
            final sortedTicks = tickIndices.toList()..sort();

            final plotWithAxis = SizedBox(
              width: canvasW,
              height: widget.height,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    width: canvasW,
                    height: widget.height,
                    child: interactive,
                  ),
                  // Dates live inside the reserved 18dp gutter, so the coral
                  // TSB shading can never draw behind them.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final ti in sortedTicks)
                            Text(
                              shortDate(ti),
                              style: AppType.numeric(p.textMuted,
                                  size: 10, weight: 540),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: yAxisW,
                  height: widget.height,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4, top: 6, bottom: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final t in ctlTicks.reversed)
                          Text('${t.round()}',
                              style: AppType.numeric(p.textMuted,
                                  size: 10, weight: 540)),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: scrollable
                      ? ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                            ],
                            stops: [0.0, 0.04, 1.0],
                          ).createShader(bounds),
                          blendMode: BlendMode.dstIn,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            padding: const EdgeInsets.only(left: 8),
                            child: plotWithAxis,
                          ),
                        )
                      : plotWithAxis,
                ),
              ],
            );
          },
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
  final double minY;
  final double maxY;
  final List<double> ticks;
  final double bottomGutter;

  _PmcPainter({
    required this.series,
    required this.activeIdx,
    required this.ctlColor,
    required this.atlColor,
    required this.freshColor,
    required this.fatigueColor,
    required this.gridColor,
    required this.cursorColor,
    required this.minY,
    required this.maxY,
    required this.ticks,
    this.bottomGutter = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = series.length;
    if (n < 2) return;
    final w = size.width;
    final h = size.height;
    // Reserve the X-axis gutter and clip, so negative TSB coral shading can
    // never draw behind the date labels or over the card title.
    final plotH = math.max(1.0, h - bottomGutter);
    canvas.clipRect(Rect.fromLTWH(0, 0, w, plotH));

    final ctls = <double>[];
    final atls = <double>[];
    final tsbs = <double>[];
    for (final d in series) {
      final p = (d['pmc'] as Map?) ?? const {};
      ctls.add((p['run_ctl'] as num?)?.toDouble() ?? 0);
      atls.add((p['run_atl'] as num?)?.toDouble() ?? 0);
      tsbs.add((p['run_tsb'] as num?)?.toDouble() ?? 0);
    }

    // Domain comes from the caller so the pinned ticks and the plotted pixels
    // share one scale; nothing is recomputed here.
    final minV = minY;
    final maxV = maxY;
    final span = math.max(1.0, maxV - minV);
    const padX = 6.0;
    final plotW = math.max(1.0, w - padX * 2);
    double xOf(int i) => padX + (n <= 1 ? plotW / 2 : (i / (n - 1)) * plotW);
    double yOf(double v) => plotH - 6 - ((v - minV) / span) * (plotH - 12);

    // Dashed gridlines on the shared ticks
    final dash = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final t in ticks) {
      if (t < minV - 0.001 || t > maxV + 0.001) continue;
      final gy = yOf(t);
      for (var x = 0.0; x < w; x += 7) {
        canvas.drawLine(Offset(x, gy), Offset(math.min(x + 3.5, w), gy), dash);
      }
    }

    // Zero baseline, exactly on the 0 tick
    final y0 = yOf(0);
    canvas.drawLine(
      Offset(0, y0),
      Offset(w, y0),
      Paint()
        ..color = cursorColor.withValues(alpha: 0.35)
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
      objSeqSig(old.series) != objSeqSig(series) ||
      old.activeIdx != activeIdx ||
      old.minY != minY ||
      old.maxY != maxY ||
      old.bottomGutter != bottomGutter;
}

/// 60-day Nocturnal RHR dots inside a translucent ±0.5 SD SWC corridor.
class ZenCorridorChart extends StatefulWidget {
  final List<Map<String, dynamic>> series;
  final double height;
  /// Simple mode: hide the SWC acronym.
  final bool simple;

  const ZenCorridorChart({
    super.key,
    required this.series,
    this.height = 148,
    this.simple = false,
  });

  @override
  State<ZenCorridorChart> createState() => _ZenCorridorChartState();
}

class _ZenCorridorChartState extends State<ZenCorridorChart> {
  int? _selectedPtIdx;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final slice = widget.series;
    final pts =
        <({int idx, String date, double rhr, double? mean, double? sd})>[];
    for (var i = 0; i < slice.length; i++) {
      final rec = (slice[i]['recovery'] as Map?) ?? const {};
      final r = (rec['nocturnal_rhr_bpm'] as num?)?.toDouble();
      if (r != null) {
        pts.add((
          idx: i,
          date: '${slice[i]['date'] ?? ''}',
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
            widget.simple
                ? 'Still learning your normal night heart rate (${pts.length}/3 nights worn).'
                : 'Building 60-day nocturnal RHR SWC baseline (${pts.length}/3 nights worn).',
            style: AppType.caption(p.textMuted, size: 12),
          ),
        ),
      );
    }
    // Few nights is not a broken chart. Size the domain to a sensible minimum
    // window (7 nights) and right-align the newest night to the last slot, the
    // way ZenBarChart / ZenRangeBarChart do, so sparse data sits at "now".
    final nightCount = pts.length;
    final domainDays = math.max(7, nightCount);
    final lastIdx = pts.last.idx;
    final offsetIdx = [
      for (final pt in pts) (domainDays - 1) - (lastIdx - pt.idx)
    ];

    // The SWC corridor (mean +/- SD) is drawn too, so it must be inside the
    // scale or its dashed bounds paint outside the box.
    final hrs = <double>[for (final pt in pts) pt.rhr];
    for (final pt in pts) {
      final mean = pt.mean;
      if (mean != null) {
        final sd = math.max(1.0, pt.sd ?? 1.5);
        hrs..add(mean + sd)..add(mean - sd);
      }
    }
    final axis = computeNiceTicks(
      hrs.reduce(math.min) - 2,
      hrs.reduce(math.max) + 2,
    );
    // Bind the domain to the drawn ticks so corridor bounds can never paint
    // outside the plot box.
    final minV = axis.ticks.isEmpty ? axis.min : axis.ticks.first;
    final maxV = axis.ticks.isEmpty ? axis.max : axis.ticks.last;
    final ticks = axis.ticks;
    final sel = _selectedPtIdx != null
        ? pts[_selectedPtIdx!.clamp(0, pts.length - 1)]
        : pts.last;

    void pick(double dx, double w, {bool toggle = false}) {
      if (w <= 0) return;
      final ratio = (dx / w).clamp(0.0, 1.0);
      final targetDayIdx = ratio * (domainDays - 1);
      var best = 0;
      var bestDist = double.infinity;
      for (var i = 0; i < offsetIdx.length; i++) {
        final d = (offsetIdx[i] - targetDayIdx).abs();
        if (d < bestDist) {
          bestDist = d;
          best = i;
        }
      }
      if (toggle && _selectedPtIdx == best) {
        setState(() => _selectedPtIdx = null);
        return;
      }
      if (_selectedPtIdx != best) {
        HapticFeedback.selectionClick();
        setState(() => _selectedPtIdx = best);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '${sel.date} · ${sel.rhr.toStringAsFixed(1)} bpm',
              style: AppType.numeric(
                _selectedPtIdx != null ? p.textPrimary : p.textSecondary,
                size: 11.5,
                weight: 680,
              ),
            ),
            const Spacer(),
            if (sel.mean != null)
              Text(
                '${widget.simple ? 'Typical' : 'SWC'} ${sel.mean!.toStringAsFixed(1)} ± ${(sel.sd ?? 1.5).toStringAsFixed(1)}',
                style: AppType.numeric(p.textMuted, size: 10.5, weight: 560),
              ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (_, box) {
            const yAxisW = 30.0;
            final availW = math.max(120.0, box.maxWidth - yAxisW);
            const dayPx = 10.0;
            final scrollable = domainDays * dayPx > availW;
            final canvasW = scrollable
                ? math.min(4096.0, domainDays * dayPx)
                : availW;

            String shortDate(String ymd) => AppCopy.shortDate(ymd);

            final xLabels = <String>[for (final pt in pts) shortDate(pt.date)];

            double xForSlot(int idx) =>
                6 + (domainDays <= 1 ? 0 : (idx / (domainDays - 1)) * (canvasW - 12));

            final plot = SizedBox(
              width: canvasW,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: widget.height,
                    width: canvasW,
                    // Nothing may paint outside the plot box: a nice tick above
                    // maxY used to draw its dashed line through the card title.
                    child: ClipRect(
                      child: CustomPaint(
                        painter: _CorridorPainter(
                          totalDays: domainDays,
                          points: [
                            for (var i = 0; i < pts.length; i++)
                              (
                                idx: offsetIdx[i],
                                rhr: pts[i].rhr,
                                mean: pts[i].mean,
                                sd: pts[i].sd
                              )
                          ],
                          selectedPtIdx: _selectedPtIdx,
                          corridorColor: p.good.withValues(alpha: 0.16),
                          dotColor: p.accent,
                          meanColor: p.good,
                          crosshairColor: p.textPrimary.withValues(alpha: 0.55),
                          ticks: ticks,
                          minY: minV,
                          maxY: maxV,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  SizedBox(
                    height: 14,
                    width: canvasW,
                    child: Stack(
                      children: [
                        for (var i = 0; i < xLabels.length; i++)
                          Positioned(
                            // Keep the first/last label inside the canvas: a
                            // 40dp box centred on the edge point clipped to
                            // "2/07" and "12/1".
                            left: (xForSlot(offsetIdx[i]) - 20)
                                .clamp(0.0, math.max(0.0, canvasW - 40)),
                            width: 40,
                            top: 0,
                            child: Text(
                              xLabels[i],
                              textAlign: TextAlign.center,
                              style: AppType.numeric(p.textMuted,
                                  size: 9.5, weight: 540),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );

            final interactive = scrollable
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => pick(d.localPosition.dx, canvasW, toggle: true),
                    onLongPressStart: (d) => pick(d.localPosition.dx, canvasW),
                    onLongPressMoveUpdate: (d) => pick(d.localPosition.dx, canvasW),
                    child: plot,
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => pick(d.localPosition.dx, canvasW, toggle: true),
                    onHorizontalDragStart: (d) => pick(d.localPosition.dx, canvasW),
                    onHorizontalDragUpdate: (d) => pick(d.localPosition.dx, canvasW),
                    child: plot,
                  );

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: yAxisW,
                  height: widget.height,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4, top: 6, bottom: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final t in ticks.reversed)
                          Text('${t.round()}',
                              style: AppType.numeric(p.textMuted,
                                  size: 10, weight: 540)),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: scrollable
                      ? SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          reverse: true,
                          child: interactive,
                        )
                      : interactive,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _CorridorPainter extends CustomPainter {
  final int totalDays;
  final List<({int idx, double rhr, double? mean, double? sd})> points;
  final int? selectedPtIdx;
  final Color corridorColor;
  final Color dotColor;
  final Color meanColor;
  final Color crosshairColor;
  final List<double> ticks;
  final double minY;
  final double maxY;

  _CorridorPainter({
    required this.totalDays,
    required this.points,
    this.selectedPtIdx,
    required this.corridorColor,
    required this.dotColor,
    required this.meanColor,
    required this.crosshairColor,
    required this.ticks,
    required this.minY,
    required this.maxY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    // Hard clip: no tick, corridor line or dot may paint outside the plot box
    // (a nice tick above maxY used to strike through the card title).
    canvas.clipRect(Offset.zero & size);
    final w = size.width;
    final h = size.height;
    // Shared domain with the pinned Y-axis; 6dp inner padding so the last dot
    // and the corridor band never clip the canvas edge.
    final minV = minY;
    final maxV = maxY;
    final span = math.max(1.0, maxV - minV);
    const padX = 6.0;
    final plotW = math.max(1.0, w - padX * 2);
    double xOf(int idx) => totalDays <= 1
        ? padX + plotW / 2
        : padX + (idx / (totalDays - 1)) * plotW;
    double yOf(double v) => h - 8 - ((v - minV) / span) * (h - 16);

    for (final t in ticks) {
      if (t < minV - 0.001 || t > maxV + 0.001) continue;
      final y = yOf(t);
      final dash = Paint()
        ..color = corridorColor.withValues(alpha: 1.0)
        ..strokeWidth = 0.8;
      for (var x = 0.0; x < w; x += 7) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 3.5, w), y), dash);
      }
    }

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
      canvas.drawCircle(pt, selectedPtIdx == i ? 5.2 : 3.2, Paint()..color = dotColor);
      if (selectedPtIdx == i) {
        canvas.drawLine(
          Offset(pt.dx, 0),
          Offset(pt.dx, h),
          Paint()
            ..color = crosshairColor
            ..strokeWidth = 1.3,
        );
        canvas.drawCircle(pt, 2.2, Paint()..color = Colors.white);
      }
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = dotColor.withValues(alpha: 0.65)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _CorridorPainter old) =>
      objSeqSig(old.points) != objSeqSig(points) ||
      old.selectedPtIdx != selectedPtIdx ||
      old.minY != minY ||
      old.maxY != maxY;
}

/// Sleep hypnogram with overnight HR curve overlaid across the same timeline
/// and interactive touch crosshair showing exact clock time, stage, and HR.
class ZenSleepHrChart extends StatefulWidget {
  final List<({int timestampSec, String stage})> sleepSamples;
  final List<({int timestampSec, int hr})> hrSamples;

  const ZenSleepHrChart({
    super.key,
    required this.sleepSamples,
    required this.hrSamples,
  });

  @override
  State<ZenSleepHrChart> createState() => _ZenSleepHrChartState();
}

class _ZenSleepHrChartState extends State<ZenSleepHrChart> {
  double? _scrubFrac;

  String _clock(int sec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (widget.sleepSamples.isEmpty) return const SizedBox.shrink();
    final start = widget.sleepSamples.first.timestampSec;
    final end = widget.sleepSamples.last.timestampSec;
    final span = math.max(1, end - start);
    final overnightHr = widget.hrSamples
        .where((s) => s.timestampSec >= start && s.timestampSec <= end && s.hr > 35)
        .toList();

    String? readout;
    if (_scrubFrac != null) {
      final ts = start + (_scrubFrac! * span).round();
      var stage = widget.sleepSamples.first.stage;
      for (final s in widget.sleepSamples) {
        if (s.timestampSec <= ts) stage = s.stage;
      }
      int? hr;
      var bestDist = 600;
      for (final h in overnightHr) {
        final d = (h.timestampSec - ts).abs();
        if (d < bestDist) {
          bestDist = d;
          hr = h.hr;
        }
      }
      final stageLabel = stage.isEmpty
          ? 'Sleep'
          : '${stage[0].toUpperCase()}${stage.substring(1)}';
      readout = '${_clock(ts)} · $stageLabel${hr != null ? ' · $hr bpm' : ''}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              readout ?? 'Tap or drag across the night to inspect',
              style: readout != null
                  ? AppType.numeric(p.textPrimary, size: 12, weight: 700)
                  : AppType.caption(p.textMuted, size: 11),
            ),
            const Spacer(),
            if (overnightHr.length >= 3)
              Text(
                'HR ${overnightHr.map((e) => e.hr).reduce(math.min)}–${overnightHr.map((e) => e.hr).reduce(math.max)} bpm',
                style: AppType.numeric(p.textMuted, size: 10.5, weight: 580),
              ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, box) {
            const leftOffset = 42.0;
            final plotW = math.max(40.0, box.maxWidth - leftOffset);
            void update(double dx, {bool toggle = false}) {
              final f = ((dx - leftOffset) / plotW).clamp(0.0, 1.0);
              if (toggle && _scrubFrac != null && (_scrubFrac! - f).abs() < 0.03) {
                setState(() => _scrubFrac = null);
                return;
              }
              setState(() => _scrubFrac = f);
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => update(d.localPosition.dx, toggle: true),
              onHorizontalDragStart: (d) => update(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => update(d.localPosition.dx),
              child: Stack(
                children: [
                  ZenStageChart(samples: widget.sleepSamples),
                  if (overnightHr.length >= 3)
                    Positioned.fill(
                      left: leftOffset,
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
                  if (_scrubFrac != null)
                    Positioned.fill(
                      left: leftOffset,
                      bottom: 18,
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _SimpleGridPainter(
                            gridColor: Colors.transparent,
                            crosshairX: _scrubFrac! * plotW,
                            crosshairColor: p.textPrimary.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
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
  bool shouldRepaint(covariant _OvernightHrPainter old) =>
      objSeqSig(old.samples) != objSeqSig(samples);
}

/// Horizontally scrollable bar chart with a PINNED left Y-axis and sticky
/// tap / long-press crosshair readout so scale labels and exact values are
/// always legible while scrolling through 52 weeks / 12 months / years.
class ZenScrollableBarChart extends StatefulWidget {
  final List<({String label, double value})> bars;
  final double height;
  final Color color;
  final String unit;
  final double barSlotWidth;

  const ZenScrollableBarChart({
    super.key,
    required this.bars,
    required this.color,
    this.height = 175,
    this.unit = 'km',
    this.barSlotWidth = 42,
  });

  @override
  State<ZenScrollableBarChart> createState() => _ZenScrollableBarChartState();
}

class _ZenScrollableBarChartState extends State<ZenScrollableBarChart> {
  int? _selected;

  void _pick(int i, {bool toggle = false}) {
    final c = i.clamp(0, widget.bars.length - 1);
    if (toggle && _selected == c) {
      setState(() => _selected = null);
      return;
    }
    if (_selected != c) {
      HapticFeedback.selectionClick();
      setState(() => _selected = c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bars = widget.bars;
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
    final axis = computeNiceTicks(0, maxV, zeroBased: true);
    final top = axis.max <= 0 ? 1.0 : axis.max;
    var peakIdx = 0;
    for (var i = 1; i < bars.length; i++) {
      if (bars[i].value > bars[peakIdx].value) peakIdx = i;
    }
    final total = bars.fold<double>(0, (s, b) => s + b.value);
    final nonZero = [for (final b in bars) if (b.value > 0) b.value];
    final avg = nonZero.isEmpty ? 0.0 : total / nonZero.length;
    final sel = _selected != null ? _selected!.clamp(0, bars.length - 1) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (sel != null) ...[
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 6),
                decoration:
                    BoxDecoration(color: widget.color, shape: BoxShape.circle),
              ),
              Text(bars[sel].label,
                  style: AppType.caption(p.textPrimary, size: 11.5)),
              const SizedBox(width: 8),
              Text(
                '${bars[sel].value.toStringAsFixed(1)} ${widget.unit}',
                style: AppType.numeric(p.textPrimary, size: 13.5, weight: 700),
              ),
            ] else ...[
              Text(
                'Total ${total.toStringAsFixed(1)} ${widget.unit}',
                style: AppType.numeric(p.textPrimary, size: 12.5, weight: 680),
              ),
            ],
            const Spacer(),
            Text(
              'Avg ${avg.toStringAsFixed(1)} · Peak ${maxV.toStringAsFixed(1)} ${widget.unit}',
              style: AppType.numeric(p.textMuted, size: 10.5, weight: 560),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: widget.height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Pinned left Y-axis with nice round ticks
              SizedBox(
                width: 38,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 22, top: 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var tIdx = axis.ticks.length - 1; tIdx >= 0; tIdx--)
                        Text(
                          tIdx == axis.ticks.length - 1
                              ? '${axis.ticks[tIdx].round()}${widget.unit}'
                              : '${axis.ticks[tIdx].round()}',
                          style: AppType.numeric(p.textMuted,
                              size: 10, weight: 540),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) {
                    final needsScroll =
                        bars.length * widget.barSlotWidth > box.maxWidth;
                    final contentW = bars.length * widget.barSlotWidth;
                    final plotH = math.max(24.0, widget.height - 22);
                    final content = GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => _pick(
                          (d.localPosition.dx / widget.barSlotWidth).floor(),
                          toggle: true),
                      onLongPressStart: (d) => _pick(
                          (d.localPosition.dx / widget.barSlotWidth).floor()),
                      onLongPressMoveUpdate: (d) => _pick(
                          (d.localPosition.dx / widget.barSlotWidth).floor()),
                      child: SizedBox(
                        width: contentW,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              bottom: 22,
                              child: CustomPaint(
                                painter: _SimpleGridPainter(
                                  gridColor: p.isDark
                                      ? const Color(0x0FFFFFFF)
                                      : p.cardBorder,
                                  crosshairX: sel != null
                                      ? (sel + 0.5) * widget.barSlotWidth
                                      : null,
                                  crosshairColor:
                                      p.textPrimary.withValues(alpha: 0.5),
                                  tickFracs: [
                                    for (final t in axis.ticks)
                                      (1.0 - (t / top)).clamp(0.0, 1.0),
                                  ],
                                ),
                              ),
                            ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                for (var i = 0; i < bars.length; i++)
                                  SizedBox(
                                    width: widget.barSlotWidth,
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        SizedBox(
                                          height: plotH,
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              // Label positioned 6dp directly above bar cap (omit < 1.0)
                                              if (bars[i].value >= 1.0)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          bottom: 5),
                                                  child: Text(
                                                    bars[i].value >= 10
                                                        ? '${bars[i].value.round()}'
                                                        : bars[i]
                                                            .value
                                                            .toStringAsFixed(1),
                                                    style: AppType.numeric(
                                                      i == sel ||
                                                              i == peakIdx ||
                                                              i ==
                                                                  bars.length - 1
                                                          ? p.textPrimary
                                                          : p.textMuted,
                                                      size: 9.5,
                                                      weight: i == sel ||
                                                              i == peakIdx
                                                          ? 700
                                                          : 560,
                                                    ),
                                                  ),
                                                ),
                                              Container(
                                                height: bars[i].value <= 0
                                                    ? 3
                                                    : ((plotH - 20) *
                                                            (bars[i].value /
                                                                top))
                                                        .clamp(4.0, plotH - 20),
                                                width: 24,
                                                decoration: BoxDecoration(
                                                  color: () {
                                                    final isHighlight =
                                                        i == sel ||
                                                            (sel == null &&
                                                                (i == peakIdx ||
                                                                    i ==
                                                                        bars.length -
                                                                            1));
                                                    final dimmed =
                                                        sel != null && sel != i;
                                                    if (isHighlight) {
                                                      return widget.color;
                                                    }
                                                    return p.isDark
                                                        ? const Color(0xFF285955)
                                                            .withValues(
                                                                alpha: dimmed
                                                                    ? 0.4
                                                                    : 0.95)
                                                        : widget.color
                                                            .withValues(
                                                                alpha: dimmed
                                                                    ? 0.25
                                                                    : 0.45);
                                                  }(),
                                                  borderRadius:
                                                      const BorderRadius.vertical(
                                                          top: Radius.circular(6)),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          bars[i].label,
                                          maxLines: 1,
                                          overflow: TextOverflow.clip,
                                          style: AppType.numeric(
                                            i == sel
                                                ? p.textPrimary
                                                : p.textMuted,
                                            size: 9.5,
                                            weight: i == sel ? 700 : 520,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                    if (!needsScroll) {
                      return Align(alignment: Alignment.bottomLeft, child: content);
                    }
                    return ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [Colors.transparent, Colors.white, Colors.white],
                        stops: [0.0, 0.04, 1.0],
                      ).createShader(bounds),
                      blendMode: BlendMode.dstIn,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        padding: const EdgeInsets.only(left: 12),
                        child: content,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Strava-style Day-of-Period (Day 1..N) Cumulative Volume Comparison Chart
/// with touch/drag crosshair + scrollable interactive Weekly Total bars.
class ZenCumulativeChart extends StatefulWidget {
  final CumulativeCurve curve;
  final List<({String label, double value})> weeklyTotals;
  final double height;

  const ZenCumulativeChart({
    super.key,
    required this.curve,
    this.weeklyTotals = const [],
    this.height = 165,
  });

  @override
  State<ZenCumulativeChart> createState() => _ZenCumulativeChartState();
}

class _ZenCumulativeChartState extends State<ZenCumulativeChart> {
  int? _dayIdx;
  int? _weekIdx;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final curve = widget.curve;
    final weeklyTotals = widget.weeklyTotals;
    final totalDays = math.max(curve.currentKm.length, curve.previousKm.length);
    final selDay = _dayIdx != null && totalDays > 0
        ? _dayIdx!.clamp(0, totalDays - 1)
        : null;
    final curVal = selDay != null && selDay < curve.currentKm.length
        ? curve.currentKm[selDay]
        : (curve.currentKm.isNotEmpty ? curve.currentKm.last : 0.0);
    final prevVal = selDay != null && selDay < curve.previousKm.length
        ? curve.previousKm[selDay]
        : (curve.previousKm.isNotEmpty ? curve.previousKm.last : 0.0);
    final deltaVal = selDay != null ? (curVal - prevVal) : curve.deltaKm;
    final ahead = deltaVal >= 0;

    final nonZeroWeeks = weeklyTotals.where((w) => w.value > 0).toList();
    final peakWeek = nonZeroWeeks.isEmpty
        ? null
        : nonZeroWeeks.reduce((a, b) => a.value >= b.value ? a : b);
    final totalWeeklyKm =
        weeklyTotals.fold<double>(0, (sum, w) => sum + w.value);
    final selWeek = _weekIdx != null && weeklyTotals.isNotEmpty
        ? _weekIdx!.clamp(0, weeklyTotals.length - 1)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                selDay != null
                    ? 'Day ${selDay + 1} · ${curVal.toStringAsFixed(1)} vs ${prevVal.toStringAsFixed(1)} km'
                    : 'Cumulative (${curve.currentLabel} vs ${curve.previousLabel})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: selDay != null
                    ? AppType.numeric(p.textPrimary, size: 12, weight: 700)
                    : AppType.label(p.textMuted, size: 11.5),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${ahead ? '+' : ''}${deltaVal.toStringAsFixed(1)} km',
              style: AppType.numeric(
                ahead ? p.good : p.highlight,
                size: 12,
                weight: 700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, box) {
            void scrub(double dx, {bool toggle = false}) {
              if (totalDays < 2 || box.maxWidth <= 0) return;
              final i =
                  ((dx / box.maxWidth).clamp(0.0, 1.0) * (totalDays - 1)).round();
              if (toggle && _dayIdx == i) {
                setState(() => _dayIdx = null);
                return;
              }
              if (_dayIdx != i) {
                HapticFeedback.selectionClick();
                setState(() => _dayIdx = i);
              }
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => scrub(d.localPosition.dx, toggle: true),
              onHorizontalDragStart: (d) => scrub(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => scrub(d.localPosition.dx),
              child: SizedBox(
                height: widget.height,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _CumulativePainter(
                        currentKm: curve.currentKm,
                        previousKm: curve.previousKm,
                        curColor: p.accent,
                        fillColor: p.accent.withValues(alpha: p.isDark ? 0.18 : 0.12),
                        prevColor: p.textMuted.withValues(alpha: 0.55),
                        gridColor: p.textMuted.withValues(alpha: 0.14),
                      ),
                    ),
                    if (selDay != null && totalDays > 1)
                      CustomPaint(
                        painter: _SimpleGridPainter(
                          gridColor: Colors.transparent,
                          crosshairX: (selDay / (totalDays - 1)) * box.maxWidth,
                          crosshairColor: p.textPrimary.withValues(alpha: 0.65),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        if (weeklyTotals.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                selWeek != null
                    ? '${weeklyTotals[selWeek].label} · ${weeklyTotals[selWeek].value.toStringAsFixed(1)} km'
                    : 'Weekly total (${weeklyTotals.length}w)',
                style: selWeek != null
                    ? AppType.numeric(p.textPrimary, size: 12, weight: 700)
                    : AppType.label(p.textMuted, size: 11.5),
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
          LayoutBuilder(
            builder: (_, box) {
              const slotW = 28.0;
              final scrollable = weeklyTotals.length * slotW > box.maxWidth;
              final w = scrollable ? weeklyTotals.length * slotW : box.maxWidth;
              final actualSlot = w / weeklyTotals.length;

              void pickW(double dx, {bool toggle = false}) {
                final i = (dx / actualSlot).floor().clamp(0, weeklyTotals.length - 1);
                if (toggle && _weekIdx == i) {
                  setState(() => _weekIdx = null);
                  return;
                }
                if (_weekIdx != i) {
                  HapticFeedback.selectionClick();
                  setState(() => _weekIdx = i);
                }
              }

              final mini = SizedBox(
                height: 76,
                width: w,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _WeeklyTotalMiniPainter(
                        bars: weeklyTotals,
                        barColor: p.chartPace,
                        latestColor: p.accent,
                        gridColor: p.textMuted.withValues(alpha: 0.14),
                      ),
                    ),
                    if (selWeek != null)
                      CustomPaint(
                        painter: _SimpleGridPainter(
                          gridColor: Colors.transparent,
                          crosshairX: (selWeek + 0.5) * actualSlot,
                          crosshairColor: p.textPrimary.withValues(alpha: 0.6),
                        ),
                      ),
                  ],
                ),
              );

              final gesture = scrollable
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => pickW(d.localPosition.dx, toggle: true),
                      onLongPressStart: (d) => pickW(d.localPosition.dx),
                      onLongPressMoveUpdate: (d) => pickW(d.localPosition.dx),
                      child: mini,
                    )
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => pickW(d.localPosition.dx, toggle: true),
                      onHorizontalDragStart: (d) => pickW(d.localPosition.dx),
                      onHorizontalDragUpdate: (d) => pickW(d.localPosition.dx),
                      child: mini,
                    );

              return scrollable
                  ? SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: gesture,
                    )
                  : gesture;
            },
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
  bool shouldRepaint(covariant _HeatmapPainter old) =>
      objSeqSig(old.levels) != objSeqSig(levels);
}
