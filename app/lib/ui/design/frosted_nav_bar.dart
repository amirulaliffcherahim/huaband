import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_typography.dart';

typedef NavDestination = ({IconData icon, IconData activeIcon, String label});

/// Translucent frosted bottom bar. The center destination (Dashboard) is the
/// focal anchor: a filled cobalt disc when selected.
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
    final center = destinations.length ~/ 2;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            height: 62,
            decoration: BoxDecoration(
              color: p.card.withValues(alpha: p.isDark ? 0.72 : 0.78),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: p.cardBorder),
            ),
            child: Row(
              children: [
                for (var i = 0; i < destinations.length; i++)
                  Expanded(
                    child: _NavItem(
                      destination: destinations[i],
                      selected: i == index,
                      focal: i == center,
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
  final bool focal;
  final VoidCallback onTap;

  const _NavItem({
    required this.destination,
    required this.selected,
    required this.focal,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    if (focal) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: selected ? p.cta : p.fill,
                shape: BoxShape.circle,
              ),
              child: Icon(
                selected ? destination.activeIcon : destination.icon,
                size: 19,
                color: selected ? Colors.white : p.textSecondary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.label(
                selected ? p.textPrimary : p.textMuted,
                size: 10,
              ),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: 32,
            height: 26,
            decoration: BoxDecoration(
              color: selected
                  ? p.accent.withValues(alpha: p.isDark ? 0.22 : 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Icon(
              selected ? destination.activeIcon : destination.icon,
              size: 19,
              color: selected ? p.accent : p.textSecondary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            destination.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.label(
              selected ? p.textPrimary : p.textMuted,
              size: 10,
            ),
          ),
        ],
      ),
    );
  }
}
