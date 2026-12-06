import 'package:flutter/material.dart';

import '../../data/dashboard_prefs.dart';
import '../design/app_colors.dart';
import '../design/app_typography.dart';
import '../design/blurred_sheet.dart';
import '../design/zen_segmented_control.dart';

/// Shared blurred customizer. The center dashboard and Settings both open this,
/// and both read the same [DashboardPrefs] notifier.
Future<void> showDashboardCustomizer(BuildContext context) {
  return showBlurredSheet<void>(
    context,
    title: 'Customize dashboard',
    builder: (ctx) => _CustomizerBody(prefs: DashboardPrefs.instance),
  );
}

class _CustomizerBody extends StatelessWidget {
  final DashboardPrefs prefs;
  const _CustomizerBody({required this.prefs});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) {
        final order = prefs.order;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Card layout', style: AppType.rowTitle(p.textPrimary)),
                      const SizedBox(height: 2),
                      Text('Compact is two per row',
                          style: AppType.caption(p.textMuted, size: 11.5)),
                    ],
                  ),
                ),
                SizedBox(
                  width: 152,
                  child: ZenSegmentedControl<bool>(
                    segments: const [
                      (value: false, label: 'Full'),
                      (value: true, label: 'Compact'),
                    ],
                    selected: prefs.bento,
                    onChanged: (v) => prefs.setBento(v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Drag to reorder · switch a card off to hide it',
              style: AppType.caption(p.textMuted, size: 11.5),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 384,
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                physics: const BouncingScrollPhysics(),
                itemCount: order.length,
                onReorderItem: (oldIndex, newIndex) {
                  final next = [...order];
                  final moved = next.removeAt(oldIndex);
                  next.insert(newIndex, moved);
                  prefs.setOrder(next);
                },
                proxyDecorator: (child, index, animation) => Material(
                  color: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.cardBorder),
                      ),
                      child: child,
                    ),
                  ),
                ),
                itemBuilder: (context, index) {
                  final spec = prefs.spec(order[index]);
                  final enabled = !prefs.hidden.contains(spec.id);
                  return Padding(
                    key: ValueKey(spec.id),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: p.fill,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            spec.icon,
                            size: 18,
                            color: enabled ? p.accent : p.textMuted,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              spec.label,
                              style: AppType.rowTitle(
                                enabled ? p.textPrimary : p.textMuted,
                              ),
                            ),
                          ),
                          Switch(
                            value: enabled,
                            onChanged: (v) => prefs.setEnabled(spec.id, v),
                          ),
                          ReorderableDragStartListener(
                            index: index,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.drag_handle_rounded,
                                  size: 20, color: p.textMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: prefs.reset,
                child: const Text('Reset layout'),
              ),
            ),
          ],
        );
      },
    );
  }
}
