import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_typography.dart';

/// Apple-style sliding pill segmented control. No Material borders, no ticks:
/// a tonal track with a white (or raised dark) thumb that slides.
class ZenSegmentedControl<T> extends StatelessWidget {
  final List<({T value, String label})> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  const ZenSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final count = segments.length;
    final activeIndex = segments.indexWhere((s) => s.value == selected);
    final index = activeIndex < 0 ? 0 : activeIndex;

    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: Alignment(-1 + (2 * index) / (count == 1 ? 1 : count - 1), 0),
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 1 / count,
              child: Container(
                height: 32,
                decoration: BoxDecoration(
                  color: p.isDark ? const Color(0xFF283647) : p.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                      color: p.isDark
                          ? const Color(0x24FFFFFF)
                          : p.cardBorder),
                  boxShadow: p.isDark
                      ? null
                      : const [
                          BoxShadow(
                            color: Color(0x0F1B2440),
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final s in segments)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (s.value != selected) {
                        HapticFeedback.selectionClick();
                      }
                      onChanged(s.value);
                    },
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: AppType.label(
                          s.value == selected ? p.accent : p.textSecondary,
                          size: 12.5,
                        ).copyWith(
                          fontWeight: s.value == selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                        child: Text(s.label),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
