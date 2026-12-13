import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_typography.dart';

/// Sculpted card surface: 22dp radius, subtle top-edge light sheen in dark mode
/// (white @ 9% fading to 2%), optional subtle ambient radial glow for top Hero
/// cards only.
class ZenCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool padded;
  final Color? heroGlow;

  const ZenCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.padded = true,
    this.heroGlow,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const r = 22.0;
    final radius = BorderRadius.circular(r);
    final inner = padded ? Padding(padding: padding, child: child) : child;

    // Cards hold charts and lists that repaint independently of the shell.
    Widget content = heroGlow == null
        ? RepaintBoundary(child: inner)
        : DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.75, -0.85),
                radius: 1.35,
                colors: [
                  heroGlow!.withValues(alpha: p.isDark ? 0.11 : 0.08),
                  heroGlow!.withValues(alpha: 0.0),
                ],
              ),
            ),
            child: RepaintBoundary(child: inner),
          );

    if (p.isDark) {
      // Sculpted top-edge light sheen border (white @ 9% top -> 2% bottom)
      return Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x17FFFFFF), // white @ 9%
              Color(0x05FFFFFF), // white @ 2%
            ],
          ),
        ),
        padding: const EdgeInsets.all(1),
        child: Material(
          color: p.card,
          borderRadius: BorderRadius.circular(r - 1),
          clipBehavior: Clip.antiAlias,
          child: onTap == null
              ? content
              : InkWell(onTap: onTap, child: content),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x08131A2E),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: p.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: p.cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? content
            : InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

/// Sentence-case section label. Deliberately not UPPERCASE + letter-spaced.
class ZenSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const ZenSectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.sectionHeader(p.textPrimary),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: AppType.caption(p.textMuted),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
  }
}

/// Screen-level title row. Each tab owns its header; the shell adds no app bar.
class ZenHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  const ZenHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
      child: LayoutBuilder(
        builder: (_, box) {
          final stackActions = actions.length >= 2 && box.maxWidth < 460;
          final titleBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.screenTitle(p.textPrimary),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption(p.textMuted),
                  ),
                ),
            ],
          );

          if (stackActions) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleBlock,
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      actions[i],
                    ],
                  ],
                ),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleBlock),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ],
          );
        },
      ),
    );
  }
}

/// The number a card is about.
class ZenHero extends StatelessWidget {
  final String value;
  final String? unit;
  final double size;
  final Color? color;

  const ZenHero(
    this.value, {
    super.key,
    this.unit,
    this.size = 38,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(value, style: AppType.hero(color ?? p.textPrimary, size: size)),
        if (unit != null) ...[
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(unit!, style: AppType.caption(p.textMuted, size: 12.5)),
          ),
        ],
      ],
    );
  }
}

/// Secondary figure with its unit underneath — stat strips, summary rows.
class ZenStat extends StatelessWidget {
  final String value;
  final String label;
  final Color? valueColor;
  final CrossAxisAlignment align;

  const ZenStat(
    this.value,
    this.label, {
    super.key,
    this.valueColor,
    this.align = CrossAxisAlignment.end,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      children: [
        Text(
          value,
          style: AppType.numeric(valueColor ?? p.textPrimary, size: 16, weight: 680),
        ),
        const SizedBox(height: 3),
        Text(label, style: AppType.caption(p.textMuted, size: 11.5)),
      ],
    );
  }
}

/// Small state pill. Colour is meaningful: caution, good, accent, neutral.
class ZenBadge extends StatelessWidget {
  final String text;
  final Color? color;
  final bool filled;

  const ZenBadge(
    this.text, {
    super.key,
    this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = color ?? p.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: filled ? c : c.withValues(alpha: p.isDark ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: AppType.label(filled ? Colors.white : c, size: 12),
      ),
    );
  }
}

/// iOS-style inset grouped container.
class ZenGroup extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  const ZenGroup({super.key, required this.children, this.padding});

  @override
  Widget build(BuildContext context) {
    return ZenCard(
      padding: padding ?? const EdgeInsets.symmetric(vertical: 4, horizontal: 0),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 54),
                child: Divider(height: 1, color: context.palette.cardBorder),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One row inside a [ZenGroup].
class ZenRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const ZenRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: (iconColor ?? p.accent).withValues(alpha: p.isDark ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 17, color: iconColor ?? p.accent),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppType.rowTitle(p.textPrimary)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle!,
                        style: AppType.caption(p.textSecondary, size: 12),
                      ),
                    ),
                ],
              ),
            ),
            ?trailing,
            if (onTap != null && trailing == null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 20, color: p.textMuted),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rounded share bar. Colour is only ever used where it encodes a category.
class ZenSegmentBar extends StatelessWidget {
  final List<({String label, int value, Color color})> segments;
  final double height;

  const ZenSegmentBar({
    super.key,
    required this.segments,
    this.height = 12,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final total = segments.fold<int>(0, (a, s) => a + s.value);
    final radius = BorderRadius.circular(height / 2);
    final present = [for (final s in segments) if (s.value > 0) s];
    if (total <= 0) {
      return Container(height: height, decoration: BoxDecoration(color: p.fill, borderRadius: radius));
    }
    // 2px canvas gaps separate segments in greyscale as well as in colour.
    const gap = 2.0;
    return Semantics(
      label: present.map((s) => '${s.label} ${s.value}').join(', '),
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < present.length; i++) ...[
                if (i > 0)
                  SizedBox(
                    width: gap,
                    child: ColoredBox(color: p.card),
                  ),
                Expanded(
                  flex: present[i].value,
                  child: ColoredBox(color: present[i].color),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Slim percentile meter. The track always has a height (so a Row cannot
/// collapse it) and the fill is drawn as a fraction of the measured width.
class ZenPercentileBar extends StatelessWidget {
  final double fraction;
  final double height;

  const ZenPercentileBar({super.key, required this.fraction, this.height = 6});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final f = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: p.fill)),
            if (f > 0)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: f,
                    heightFactor: 1,
                    child: ColoredBox(color: p.accent),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Legend dot + label + value.
class ZenLegend extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const ZenLegend({
    super.key,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: AppType.caption(p.textSecondary, size: 11.5)),
        const SizedBox(width: 4),
        Text(value, style: AppType.numeric(p.textPrimary, size: 11.5, weight: 620)),
      ],
    );
  }
}

/// Nice-numbers Y-axis tick calculator (3–4 clean round ticks with ~10%
/// headroom so peaks never clip against top/bottom edges).
({double min, double max, List<double> ticks}) computeNiceTicks(
  double rawMin,
  double rawMax, {
  bool zeroBased = false,
  int targetCount = 4,
  double? clampMax,
}) {
  var lo = zeroBased ? 0.0 : rawMin;
  var hi = rawMax;
  if (hi <= lo) {
    if (zeroBased) {
      hi = hi <= 0 ? 10.0 : hi * 1.2;
    } else {
      lo = lo - 2;
      hi = hi + 2;
    }
  } else {
    final pad = (hi - lo) * 0.12;
    hi = hi + pad;
    if (!zeroBased) lo = math.max(0.0, lo - pad * 0.6);
  }
  if (clampMax != null && hi > clampMax) hi = clampMax;

  final span = math.max(1.0, hi - lo);
  final roughStep = span / math.max(2, targetCount - 1);
  final mag = math.pow(10, (math.log(roughStep) / math.ln10).floor()).toDouble();
  final norm = roughStep / mag;
  // Standard 1/2/5/10 ladder with hysteresis thresholds 1.5 / 3 / 7. The old
  // 1.0/2.0 cut turned a 1.33 norm into a step of 20 and pushed the PMC top
  // tick to 60 for a 38 max, squashing the curves into the lower third.
  final niceNorm = norm <= 1.5
      ? 1.0
      : norm <= 3.0
          ? 2.0
          : norm <= 7.0
              ? 5.0
              : 10.0;
  final step = niceNorm * mag;
  final niceMin = zeroBased ? 0.0 : (lo / step).floor() * step;
  var niceMax = (hi / step).ceil() * step;
  if (clampMax != null && niceMax > clampMax) niceMax = clampMax;
  if (niceMax <= niceMin) niceMax = niceMin + step;

  final ticks = <double>[];
  for (var v = niceMin; v <= niceMax + step * 0.01; v += step) {
    if (clampMax != null && v > clampMax + 0.001) break;
    ticks.add(v);
    if (ticks.length >= 6) break;
  }
  if (clampMax != null && ticks.isNotEmpty && (clampMax - ticks.last).abs() > 0.5) {
    ticks.add(clampMax);
  }
  return (min: niceMin, max: niceMax, ticks: ticks);
}

/// Interactive line chart with nice-number pinned Y-axis, monotone cubic
/// interpolation (zero overshoot), optional zone-mapped gradient stroke,
/// optional danger-band shading (e.g. SpO2 < 95%), horizontal scrolling with
/// edge fade, and floating glass crosshair pill.
/// Cheap content signature so painters only repaint when data changes.
int _objSeqSig(List<Object?>? list) {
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

class ZenChart extends StatefulWidget {
  final List<int> values;
  final List<String>? labels;
  final double height;
  final Color? color;
  final String? emptyLabel;
  final String Function(int value)? format;
  /// Y-axis tick label, for series stored in fixed-point (e.g. VO2max ×10).
  /// Defaults to the rounded tick value.
  final String Function(double tick)? axisFormat;
  final bool zeroBased;
  final int? referenceValue;
  final String? referenceLabel;
  final bool scrollable;
  final double pointWidth;
  final bool showYAxis;

  /// Optional upper cap (e.g. 100 for SpO2) so monotone curve & axis never exceed it.
  final int? clampMax;

  /// Optional threshold below which a soft warning band is shaded (e.g. 95 for SpO2).
  final int? dangerBelow;

  /// Optional vertical zone gradient stops (value -> Color) for HR curves.
  final List<({double value, Color color})>? zoneStops;

  const ZenChart({
    super.key,
    required this.values,
    this.labels,
    this.height = 175,
    this.color,
    this.emptyLabel,
    this.format,
    this.axisFormat,
    this.zeroBased = false,
    this.referenceValue,
    this.referenceLabel,
    this.scrollable = false,
    this.pointWidth = 20,
    this.showYAxis = true,
    this.clampMax,
    this.dangerBelow,
    this.zoneStops,
  });

  @override
  State<ZenChart> createState() => _ZenChartState();
}

class _ZenChartState extends State<ZenChart> {
  final ValueNotifier<int?> _activeIdx = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _activeIdx.dispose();
    super.dispose();
  }

  void _pick(double dx, double plotWidth, int count, {bool toggleIfSame = false}) {
    if (count < 2 || plotWidth <= 0) return;
    final ratio = (dx / plotWidth).clamp(0.0, 1.0);
    final next = (ratio * (count - 1)).round();
    if (toggleIfSame && _activeIdx.value == next) {
      _activeIdx.value = null;
      return;
    }
    if (_activeIdx.value != next) {
      HapticFeedback.selectionClick();
      _activeIdx.value = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = widget.color ?? p.accent;
    final values = widget.values;
    final hasReading = values.any((v) => v != 0);
    if (values.length < 2 || !hasReading) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            widget.emptyLabel ?? 'No readings yet',
            style: AppType.caption(p.textMuted),
          ),
        ),
      );
    }

    final nonZero = [for (final v in values) if (v > 0) v];
    final low = (nonZero.isEmpty ? values : nonZero).reduce(math.min);
    final high = values.reduce(math.max);
    final avgV = nonZero.isEmpty
        ? 0
        : (nonZero.reduce((a, b) => a + b) / nonZero.length).round();

    var rawMin = (widget.zeroBased ? 0 : values.reduce(math.min)).toDouble();
    var rawMax = high.toDouble();
    if (widget.referenceValue != null) {
      rawMin = math.min(rawMin, widget.referenceValue!.toDouble());
      rawMax = math.max(rawMax, widget.referenceValue!.toDouble());
    }
    final axis = computeNiceTicks(
      rawMin,
      rawMax,
      zeroBased: widget.zeroBased,
      clampMax: widget.clampMax?.toDouble(),
    );

    return Semantics(
      label: 'Trend, ${values.length} readings. Min $low, avg $avgV, max $high, '
          'latest ${values.last}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ValueListenableBuilder<int?>(
            valueListenable: _activeIdx,
            builder: (_, sel, __) {
              final idx = (sel ?? values.length - 1).clamp(0, values.length - 1);
              final isLocked = sel != null;
              final selectedLabel = widget.labels != null && idx < widget.labels!.length
                  ? widget.labels![idx]
                  : null;
              final selectedValue =
                  widget.format?.call(values[idx]) ?? '${values[idx]}';
              return Row(
                children: [
                  if (isLocked)
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                  if (selectedLabel != null && selectedLabel.isNotEmpty) ...[
                    Text(
                      selectedLabel,
                      style: AppType.caption(
                        isLocked ? p.textPrimary : p.textMuted,
                        size: 11.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    selectedValue,
                    style: AppType.numeric(p.textPrimary, size: 13.5, weight: 700),
                  ),
                  const Spacer(),
                  Flexible(
                    child: Text(
                      widget.referenceLabel != null
                          ? '${widget.format?.call(low) ?? '$low'}–${widget.format?.call(high) ?? '$high'}'
                              ' · avg ${widget.format?.call(avgV) ?? '$avgV'} · ${widget.referenceLabel}'
                          : '${widget.format?.call(low) ?? '$low'}–${widget.format?.call(high) ?? '$high'}'
                              ' · avg ${widget.format?.call(avgV) ?? '$avgV'}',
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: AppType.numeric(p.textMuted, size: 10.5, weight: 560),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              final yAxisW = widget.showYAxis ? 34.0 : 0.0;
              final availW = math.max(80.0, box.maxWidth - yAxisW);
              final needsScroll = widget.scrollable &&
                  values.length * widget.pointWidth > availW;
              final canvasW = needsScroll
                  ? math.min(4096.0, math.max(availW, values.length * widget.pointWidth))
                  : availW;

              Widget buildPlot() {
                final plot = SizedBox(
                  height: widget.height,
                  width: canvasW,
                  child: Stack(
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          size: Size(canvasW, widget.height),
                          painter: _LinePainter(
                            values: values,
                            color: color,
                            fill: color.withValues(alpha: p.isDark ? 0.22 : 0.14),
                            markIndex: values.length - 1,
                            markColor: color,
                            grid: p.isDark
                                ? const Color(0x0FFFFFFF)
                                : p.cardBorder,
                            baseLine: p.textMuted.withValues(alpha: 0.55),
                            minAxis: axis.min,
                            maxAxis: axis.max,
                            ticks: axis.ticks,
                            zeroBased: widget.zeroBased,
                            referenceValue: widget.referenceValue,
                            dangerBelow: widget.dangerBelow,
                            zoneStops: widget.zoneStops,
                          ),
                        ),
                      ),
                      CustomPaint(
                        size: Size(canvasW, widget.height),
                        painter: _LineOverlayPainter(
                          activeIdx: _activeIdx,
                          values: values,
                          labels: widget.labels,
                          format: widget.format,
                          minAxis: axis.min,
                          maxAxis: axis.max,
                          markColor: color,
                          crosshairColor: p.textPrimary.withValues(alpha: 0.6),
                          pillBg: p.isDark
                              ? const Color(0xE617212C)
                              : const Color(0xF2FFFFFF),
                          pillBorder: p.isDark
                              ? const Color(0x24FFFFFF)
                              : p.cardBorder,
                          pillText: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                );

                final axisLabels = widget.labels != null &&
                        widget.labels!.length == values.length
                    ? _buildXAxisRow(p, widget.labels!, canvasW)
                    : const SizedBox.shrink();

                final body = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    plot,
                    if (widget.labels != null && widget.labels!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      axisLabels,
                    ],
                  ],
                );

                if (needsScroll) {
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => _pick(d.localPosition.dx, canvasW, values.length,
                        toggleIfSame: true),
                    onLongPressStart: (d) =>
                        _pick(d.localPosition.dx, canvasW, values.length),
                    onLongPressMoveUpdate: (d) =>
                        _pick(d.localPosition.dx, canvasW, values.length),
                    child: body,
                  );
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _pick(d.localPosition.dx, canvasW, values.length,
                      toggleIfSame: true),
                  onHorizontalDragStart: (d) =>
                      _pick(d.localPosition.dx, canvasW, values.length),
                  onHorizontalDragUpdate: (d) =>
                      _pick(d.localPosition.dx, canvasW, values.length),
                  child: body,
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.showYAxis)
                    SizedBox(
                      width: yAxisW,
                      height: widget.height,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6, top: 2, bottom: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final t in axis.ticks.reversed)
                              Text(
                                widget.axisFormat?.call(t) ?? '${t.round()}',
                                style: AppType.numeric(p.textMuted,
                                    size: 10.5, weight: 540),
                              ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: needsScroll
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
                              child: buildPlot(),
                            ),
                          )
                        : buildPlot(),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildXAxisRow(AppPalette p, List<String> labels, double width) {
    final tickCount = math.max(2, math.min(labels.length, (width / 76).floor()));
    final indices = <int>{0, labels.length - 1};
    for (var t = 1; t < tickCount - 1; t++) {
      indices.add(((t / (tickCount - 1)) * (labels.length - 1)).round());
    }
    final sorted = indices.toList()..sort();
    return SizedBox(
      width: width,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final i in sorted)
            Text(
              labels[i],
              style: AppType.numeric(p.textMuted, size: 10, weight: 540),
            ),
        ],
      ),
    );
  }
}

/// Fritsch–Carlson monotone cubic spline so integer SpO2/HR curves never
/// overshoot into artificial sine loops.
Path buildMonotonePath(List<Offset> pts) {
  final path = Path();
  final n = pts.length;
  if (n == 0) return path;
  path.moveTo(pts[0].dx, pts[0].dy);
  if (n == 1) return path;
  if (n == 2) {
    path.lineTo(pts[1].dx, pts[1].dy);
    return path;
  }

  final d = List<double>.filled(n - 1, 0);
  final m = List<double>.filled(n, 0);
  for (var i = 0; i < n - 1; i++) {
    final dx = pts[i + 1].dx - pts[i].dx;
    d[i] = dx == 0 ? 0 : (pts[i + 1].dy - pts[i].dy) / dx;
  }
  m[0] = d[0];
  m[n - 1] = d[n - 2];
  for (var i = 1; i < n - 1; i++) {
    if (d[i - 1] * d[i] <= 0) {
      m[i] = 0;
    } else {
      m[i] = (d[i - 1] + d[i]) / 2;
    }
  }
  for (var i = 0; i < n - 1; i++) {
    if (d[i] == 0) {
      m[i] = 0;
      m[i + 1] = 0;
    } else {
      final a = m[i] / d[i];
      final b = m[i + 1] / d[i];
      final sq = a * a + b * b;
      if (sq > 9) {
        final tau = 3 / math.sqrt(sq);
        m[i] = tau * a * d[i];
        m[i + 1] = tau * b * d[i];
      }
    }
  }

  for (var i = 0; i < n - 1; i++) {
    final dx = pts[i + 1].dx - pts[i].dx;
    final c1 = Offset(pts[i].dx + dx / 3, pts[i].dy + m[i] * dx / 3);
    final c2 = Offset(pts[i + 1].dx - dx / 3, pts[i + 1].dy - m[i + 1] * dx / 3);
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, pts[i + 1].dx, pts[i + 1].dy);
  }
  return path;
}

class _LinePainter extends CustomPainter {
  final List<int> values;
  final Color color;
  final Color fill;
  final Color grid;
  final Color baseLine;
  final int markIndex;
  final Color markColor;
  final double? minAxis;
  final double? maxAxis;
  final List<double>? ticks;
  final bool zeroBased;
  final int? referenceValue;
  final int? dangerBelow;
  final List<({double value, Color color})>? zoneStops;

  _LinePainter({
    required this.values,
    required this.color,
    required this.fill,
    required this.markIndex,
    required this.markColor,
    required this.grid,
    required this.baseLine,
    this.minAxis,
    this.maxAxis,
    this.ticks,
    this.zeroBased = false,
    this.referenceValue,
    this.dangerBelow,
    this.zoneStops,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var minV = minAxis ?? (zeroBased ? 0.0 : values.reduce(math.min).toDouble());
    var maxV = maxAxis ?? values.reduce(math.max).toDouble();
    if (maxV <= minV) maxV = minV + 1;

    const pad = 8.0;
    // 6dp inner horizontal padding so the first and last point never clip the
    // canvas edge.
    const padX = 6.0;
    final plotW = math.max(1.0, size.width - padX * 2);
    final dx = values.length <= 1 ? 0.0 : plotW / (values.length - 1);
    double yFor(num v) =>
        (size.height - ((v - minV) / (maxV - minV)) * (size.height - pad * 2) - pad)
            .clamp(pad, size.height - pad);

    final pts = [
      for (var i = 0; i < values.length; i++)
        Offset(padX + dx * i, yFor(values[i]))
    ];

    // Subtle dashed horizontal gridlines aligned to nice ticks
    final tickList = ticks ?? [minV, (minV + maxV) / 2, maxV];
    final dashGrid = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final tv in tickList) {
      final gy = yFor(tv);
      for (var x = 0.0; x < size.width; x += 7) {
        canvas.drawLine(
            Offset(x, gy), Offset(math.min(x + 3.5, size.width), gy), dashGrid);
      }
    }

    // Optional danger-zone shading (e.g. SpO2 < 95%)
    if (dangerBelow != null && dangerBelow! > minV) {
      final dy = yFor(dangerBelow!);
      canvas.drawRect(
        Rect.fromLTRB(0, dy, size.width, size.height - pad),
        Paint()..color = const Color(0x14F59E0B), // #F59E0B @ 8%
      );
    }

    final line = buildMonotonePath(pts);

    // Soft vertical area fill (22% -> 0%)
    final area = Path.from(line)
      ..lineTo(padX + plotW, size.height - pad)
      ..lineTo(padX, size.height - pad)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fill, fill.withValues(alpha: 0.0)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (zoneStops != null && zoneStops!.length >= 2) {
      final sorted = [...zoneStops!]..sort((a, b) => b.value.compareTo(a.value));
      final colors = [for (final z in sorted) z.color];
      final stops = [
        for (final z in sorted)
          ((maxV - z.value) / (maxV - minV)).clamp(0.0, 1.0),
      ];
      strokePaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
        stops: stops,
      ).createShader(Rect.fromLTWH(0, pad, size.width, size.height - pad * 2));
    } else {
      strokePaint.color = color;
    }
    canvas.drawPath(line, strokePaint);

    if (referenceValue != null &&
        referenceValue! >= minV &&
        referenceValue! <= maxV) {
      final y = yFor(referenceValue!);
      final dash = Paint()
        ..color = baseLine
        ..strokeWidth = 1.1;
      for (var x = 0.0; x < size.width; x += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 3, size.width), y),
          dash,
        );
      }
    }

    // Quiet end-point anchor dot
    final mark = pts[markIndex.clamp(0, pts.length - 1)];
    canvas.drawCircle(mark, 4.0, Paint()..color = markColor);
    canvas.drawCircle(mark, 1.8, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) =>
      _objSeqSig(old.values) != _objSeqSig(values) ||
      old.color != color ||
      old.minAxis != minAxis ||
      old.maxAxis != maxAxis ||
      old.referenceValue != referenceValue ||
      old.dangerBelow != dangerBelow;
}

class _LineOverlayPainter extends CustomPainter {
  final ValueNotifier<int?> activeIdx;
  final List<int> values;
  final List<String>? labels;
  final String Function(int)? format;
  final double minAxis;
  final double maxAxis;
  final Color markColor;
  final Color crosshairColor;
  final Color pillBg;
  final Color pillBorder;
  final Color pillText;

  _LineOverlayPainter({
    required this.activeIdx,
    required this.values,
    required this.labels,
    required this.format,
    required this.minAxis,
    required this.maxAxis,
    required this.markColor,
    required this.crosshairColor,
    required this.pillBg,
    required this.pillBorder,
    required this.pillText,
  }) : super(repaint: activeIdx);

  @override
  void paint(Canvas canvas, Size size) {
    final idx = activeIdx.value;
    if (idx == null || values.length < 2) return;
    final i = idx.clamp(0, values.length - 1);
    const pad = 8.0;
    const padX = 6.0;
    final plotW = math.max(1.0, size.width - padX * 2);
    final x = padX + (i / (values.length - 1)) * plotW;
    final span = math.max(1.0, maxAxis - minAxis);
    final y = (size.height - ((values[i] - minAxis) / span) * (size.height - pad * 2) - pad)
        .clamp(pad, size.height - pad);

    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = crosshairColor
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(Offset(x, y), 7.5, Paint()..color = markColor.withValues(alpha: 0.24));
    canvas.drawCircle(Offset(x, y), 4.2, Paint()..color = markColor);
    canvas.drawCircle(Offset(x, y), 2.0, Paint()..color = Colors.white);

    // Floating glass pill clamped inside horizontal bounds
    final lbl = labels != null && i < labels!.length ? '${labels![i]} · ' : '';
    final val = format?.call(values[i]) ?? '${values[i]}';
    final tp = TextPainter(
      text: TextSpan(
        text: '$lbl$val',
        style: AppType.numeric(pillText, size: 10.5, weight: 700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final pw = tp.width + 16;
    const ph = 22.0;
    final px = (x - pw / 2)
        .clamp(2.0, math.max(2.0, size.width - pw - 2))
        .toDouble();
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(px, 2, pw, ph),
      const Radius.circular(999),
    );
    canvas.drawRRect(rect, Paint()..color = pillBg);
    canvas.drawRRect(
      rect,
      Paint()
        ..color = pillBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    tp.paint(canvas, Offset(px + 8, 2 + (ph - tp.height) / 2));
  }

  @override
  bool shouldRepaint(covariant _LineOverlayPainter old) =>
      _objSeqSig(old.values) != _objSeqSig(values) ||
      old.minAxis != minAxis ||
      old.maxAxis != maxAxis;
}

/// Compact inline sparkline for list rows.
class ZenSparkline extends StatelessWidget {
  final List<int> values;
  final double height;
  final Color? color;

  const ZenSparkline({
    super.key,
    required this.values,
    this.height = 20,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) return SizedBox(height: height);
    final tone = color ?? context.palette.accent;
    return Semantics(
      label: 'Trend, latest ${values.last}',
      child: SizedBox(
        height: height,
        child: CustomPaint(
          painter: _LinePainter(
            values: values,
            color: tone,
            fill: Colors.transparent,
            markIndex: values.length - 1,
            markColor: tone,
            grid: Colors.transparent,
            baseLine: Colors.transparent,
          ),
        ),
      ),
    );
  }
}

/// Card that keeps the calm summary at rest and reveals the physiology on tap.
class ZenDisclosure extends StatefulWidget {
  final Widget header;
  final Widget child;
  final Widget? summary;
  final bool initiallyOpen;

  /// When the disclosure lives inside an existing [ZenCard], skip the extra
  /// card chrome so borders do not stack.
  final bool embedded;

  const ZenDisclosure({
    super.key,
    required this.header,
    required this.child,
    this.summary,
    this.initiallyOpen = false,
    this.embedded = false,
  });

  @override
  State<ZenDisclosure> createState() => _ZenDisclosureState();
}

class _ZenDisclosureState extends State<ZenDisclosure> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              widget.embedded ? 0 : 18,
              widget.embedded ? 10 : 16,
              widget.embedded ? 0 : 12,
              widget.embedded ? 6 : 16,
            ),
            child: Row(
              children: [
                Expanded(child: widget.header),
                Icon(
                  _open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 22,
                  color: p.textMuted,
                ),
              ],
            ),
          ),
        ),
        if (widget.summary != null && !_open)
          Padding(
            padding: EdgeInsets.fromLTRB(
                widget.embedded ? 0 : 18, 0, widget.embedded ? 0 : 18, 16),
            child: widget.summary!,
          ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                      widget.embedded ? 0 : 18,
                      0,
                      widget.embedded ? 0 : 18,
                      widget.embedded ? 6 : 18),
                  child: widget.child,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );

    if (widget.embedded) return content;
    return ZenCard(padding: EdgeInsets.zero, child: content);
  }
}

/// Calm empty state instead of a sentence floating in void.
class ZenEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const ZenEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ZenCard(
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.fill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: p.textMuted, size: 22),
          ),
          const SizedBox(height: 12),
          Text(title, style: AppType.cardTitle(p.textPrimary)),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppType.body(p.textMuted, size: 13),
          ),
        ],
      ),
    );
  }
}

/// Tappable "add" pill used in section headers.
class ZenActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  const ZenActionPill({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.accent.withValues(alpha: p.isDark ? 0.18 : 0.10),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: p.accent),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.label(p.accent, size: 12.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
