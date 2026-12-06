import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_typography.dart';

/// The one container in the app.
///
/// Tonal fill, hairline border, continuous 24px corners, ambient shadow in
/// light mode only (shadows on a dark canvas read as dirt). No gradients.
class ZenCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool padded;

  const ZenCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.padded = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(24);
    final body = Padding(padding: padding, child: child);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: p.isDark
            ? null
            : const [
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
            ? (padded ? body : child)
            : InkWell(onTap: onTap, child: padded ? body : child),
      ),
    );
    return surface;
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
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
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
                  style: AppType.screenTitle(p.textPrimary),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(subtitle!, style: AppType.caption(p.textMuted)),
                  ),
              ],
            ),
          ),
          for (final a in actions) ...[const SizedBox(width: 8), a],
        ],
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

/// Quiet line. No grid, no glow. Scrubbing updates the readout above the plot
/// instead of floating a tooltip over it.
class ZenChart extends StatefulWidget {
  final List<int> values;
  final List<String>? labels;
  final double height;
  final Color? color;
  final String? emptyLabel;
  final String Function(int value)? format;

  /// Absolute values (steps) start at zero; rates (HR, SpO2) may not.
  final bool zeroBased;

  /// Optional clinical/meaning line, e.g. SpO2 95% or stress 40.
  final int? referenceValue;
  final String? referenceLabel;

  const ZenChart({
    super.key,
    required this.values,
    this.labels,
    this.height = 96,
    this.color,
    this.emptyLabel,
    this.format,
    this.zeroBased = false,
    this.referenceValue,
    this.referenceLabel,
  });

  @override
  State<ZenChart> createState() => _ZenChartState();
}

class _ZenChartState extends State<ZenChart> {
  int? _index;

  int get _selected => (_index ?? widget.values.length - 1)
      .clamp(0, math.max(0, widget.values.length - 1));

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
    final idx = _selected;
    final selectedLabel = widget.labels != null && idx < widget.labels!.length
        ? widget.labels![idx]
        : null;
    final selectedValue = widget.format?.call(values[idx]) ?? '${values[idx]}';
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);

    return Semantics(
      label: 'Trend, ${values.length} readings. Low $low, high $high, '
          'latest ${values.last}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (selectedLabel != null) ...[
                Text(selectedLabel,
                    style: AppType.caption(p.textMuted, size: 11.5)),
                const SizedBox(width: 8),
              ],
              Text(
                selectedValue,
                style: AppType.numeric(p.textPrimary, size: 13, weight: 650),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  widget.referenceLabel != null
                      ? 'Low $low · High $high · ${widget.referenceLabel}'
                      : 'Low $low · High $high',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AppType.numeric(p.textMuted, size: 10.5, weight: 560),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              void pick(double dx) {
                final ratio = (dx / box.maxWidth).clamp(0.0, 1.0);
                setState(() => _index = (ratio * (values.length - 1)).round());
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
                onHorizontalDragEnd: (_) => setState(() => _index = null),
                child: SizedBox(
                  height: widget.height,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _LinePainter(
                      values: values,
                      color: color,
                      fill: color.withValues(alpha: p.isDark ? 0.10 : 0.06),
                      markIndex: idx,
                      markColor: color,
                      grid: p.cardBorder,
                      baseLine: p.textMuted.withValues(alpha: 0.6),
                      zeroBased: widget.zeroBased,
                      referenceValue: widget.referenceValue,
                    ),
                  ),
                ),
              );
            },
          ),
          if (widget.labels != null && widget.labels!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Text(widget.labels!.first,
                    style: AppType.numeric(p.textMuted, size: 10, weight: 540)),
                const Spacer(),
                Text(widget.labels!.last,
                    style: AppType.numeric(p.textMuted, size: 10, weight: 540)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<int> values;
  final Color color;
  final Color fill;
  final Color grid;
  final Color baseLine;
  final int markIndex;
  final Color markColor;
  final bool zeroBased;
  final int? referenceValue;

  _LinePainter({
    required this.values,
    required this.color,
    required this.fill,
    required this.markIndex,
    required this.markColor,
    required this.grid,
    required this.baseLine,
    this.zeroBased = false,
    this.referenceValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var minV = zeroBased ? 0 : values.reduce(math.min);
    var maxV = values.reduce(math.max);
    if (referenceValue != null) {
      minV = math.min(minV, referenceValue!);
      maxV = math.max(maxV, referenceValue!);
    }
    final flat = maxV == minV;
    if (flat) {
      if (zeroBased) {
        maxV = maxV == 0 ? 1 : (maxV * 1.2).ceil();
      } else {
        maxV = maxV + 1;
        minV = minV - 1;
      }
    }
    const pad = 6.0;
    final dx = size.width / (values.length - 1);

    double yFor(num v) =>
        size.height - ((v - minV) / (maxV - minV)) * (size.height - pad * 2) - pad;

    Offset at(int i) => Offset(dx * i, yFor(values[i]));

    if (zeroBased) {
      final y = yFor(minV);
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = baseLine
          ..strokeWidth = 1,
      );
    }

    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      final prev = at(i - 1);
      final cur = at(i);
      final midX = (prev.dx + cur.dx) / 2;
      line.cubicTo(midX, prev.dy, midX, cur.dy, cur.dx, cur.dy);
    }

    if (!flat) {
      final area = Path.from(line)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(area, Paint()..color = fill);
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (referenceValue != null &&
        referenceValue! >= minV &&
        referenceValue! <= maxV) {
      final y = yFor(referenceValue!);
      final dash = Paint()
        ..color = baseLine
        ..strokeWidth = 1;
      for (var x = 0.0; x < size.width; x += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 3, size.width), y),
          dash,
        );
      }
    }

    final mark = at(markIndex);
    canvas.drawLine(
      Offset(mark.dx, 0),
      Offset(mark.dx, size.height),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    canvas.drawCircle(mark, 4.5, Paint()..color = markColor);
    canvas.drawCircle(mark, 2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) =>
      old.values != values ||
      old.color != color ||
      old.markIndex != markIndex ||
      old.markColor != markColor ||
      old.zeroBased != zeroBased ||
      old.referenceValue != referenceValue;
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
