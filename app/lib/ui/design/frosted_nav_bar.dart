import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_typography.dart';

typedef NavDestination = ({IconData icon, IconData activeIcon, String label});

/// Translucent frosted glass bottom navigation bar with unified active pill
/// styling across all 4 tabs (28dp radius, 64dp height, subtle top sheen).
class FrostedNavBar extends StatelessWidget {
  final List<NavDestination> destinations;
  final int index;
  final ValueChanged<int> onSelected;

  const FrostedNavBar({
    super.key,
    required this.destinations,
    required this.index,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: 64,
            decoration: BoxDecoration(
              color: p.isDark
                  ? const Color(0xD110171F) // #10171F @ 82%
                  : p.card.withValues(alpha: 0.84),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: p.isDark ? const Color(0x1AFFFFFF) : p.cardBorder,
              ),
            ),
            child: Row(
              children: [
                for (var i = 0; i < destinations.length; i++)
                  Expanded(
                    child: _NavItem(
                      destination: destinations[i],
                      selected: i == index,
                      onTap: () => onSelected(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final NavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Stable handle for UI automation: Flutter does not expose an id, so the
    // label carries it and `uiautomator dump` can find the tab deterministically
    // instead of relying on hardcoded pixel taps.
    final semanticsLabel = 'nav_${destination.label.toLowerCase()}';
    return Semantics(
      label: semanticsLabel,
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: 44,
              height: 28,
              decoration: BoxDecoration(
                color: selected
                    ? p.accent.withValues(alpha: p.isDark ? 0.18 : 0.13)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Icon(
                selected ? destination.activeIcon : destination.icon,
                size: 20,
                color: selected ? p.accent : p.textMuted,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.label(
                selected ? p.accent : p.textMuted,
                size: 10.5,
              ).copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
