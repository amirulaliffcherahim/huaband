import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../../data/band_controller.dart';
import '../design/app_colors.dart';
import '../design/app_typography.dart';
import '../design/blurred_sheet.dart';
import '../design/zen_card.dart';

/// The single, calm connection affordance: a dot and the band's name in the top
/// bar. Replaces the full-width offline banners that used to repeat on every
/// tab. Tapping reveals the detail in a frosted sheet.
class BandStatusPill extends StatelessWidget {
  final BandController controller;
  final VoidCallback? onOpenConnection;

  const BandStatusPill({
    super.key,
    required this.controller,
    this.onOpenConnection,
  });

  /// "HUAWEI Band 11 Pro-877" -> "Band 11 Pro" so the pill never truncates to
  /// "HUAWEI Band 1..." on a phone.
  String get _shortName {
    final full = controller.pairedName ?? 'No band';
    final cleaned = full
        .replaceFirst(RegExp(r'^HUAWEI\s+', caseSensitive: false), '')
        .replaceFirst(RegExp(r'-[0-9A-Fa-f]{3}$'), '')
        .trim();
    return cleaned.isEmpty ? full : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final connected = controller.stage == HandshakeStage.connected;
    final dot = connected ? p.good : p.textMuted;
    final wide = MediaQuery.sizeOf(context).width >= 600;

    return Material(
      color: p.fill,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => _openStatus(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              ConstrainedBox(
                constraints: BoxConstraints(
                  // Widen on tablets, keep the short label on phones so the page
                  // title never has to wrap and the name never ellipsizes.
                  maxWidth: wide ? 150 : 104,
                ),
                child: Text(
                  wide ? (controller.pairedName ?? 'No band') : _shortName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.label(p.textSecondary, size: 11.5),
                ),
              ),
              if (controller.batteryLevel != null) ...[
                const SizedBox(width: 6),
                Text(
                  '${controller.batteryLevel}%',
                  style: AppType.numeric(
                    controller.batteryLevel! < 20 ? p.highlight : p.textMuted,
                    size: 11.5,
                    weight: 620,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openStatus(BuildContext context) async {
    final connected = controller.stage == HandshakeStage.connected;
    await showBlurredSheet<void>(
      context,
      title: 'Band status',
      builder: (ctx) {
        final p = ctx.palette;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ZenGroup(
              children: [
                ZenRow(
                  title: connected ? 'Connected' : 'Disconnected',
                  subtitle: controller.pairedName ?? 'No band paired',
                  icon: connected
                      ? Icons.bluetooth_connected_rounded
                      : Icons.bluetooth_disabled_rounded,
                  iconColor: connected ? p.good : p.textMuted,
                  trailing: ZenBadge(
                    connected ? 'Live' : 'Offline',
                    color: connected ? p.good : p.textMuted,
                  ),
                ),
                ZenRow(
                  title: 'Battery',
                  icon: Icons.battery_5_bar_outlined,
                  trailing: Text(
                    controller.batteryLevel != null
                        ? '${controller.batteryLevel}%'
                        : '—',
                    style: AppType.numeric(p.textPrimary, size: 14, weight: 650),
                  ),
                ),
                FutureBuilder<int>(
                  future: controller.sessionStore.loadLastSyncEpoch(),
                  builder: (ctx, snap) {
                    final epoch = snap.data ?? 0;
                    return ZenRow(
                      title: 'Last sync',
                      icon: Icons.sync_rounded,
                      trailing: Text(
                        epoch > 0 ? _when(epoch) : 'Never',
                        style: AppType.numeric(p.textSecondary, size: 13, weight: 600),
                      ),
                    );
                  },
                ),
              ],
            ),
            if (controller.errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                controller.errorMessage!,
                style: AppType.body(p.highlight, size: 13),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                if (onOpenConnection != null)
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(ctx).maybePop();
                        onOpenConnection!();
                      },
                      child: const Text('Open Connection'),
                    ),
                  )
                else if (!connected)
                  Expanded(
                    child: FilledButton(
                      onPressed: () => controller.reconnectSaved(),
                      child: const Text('Reconnect'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
          ],
        );
      },
    );
  }

  String _when(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    final now = DateTime.now();
    final sameDay = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (sameDay) return '$hh:$mm today';
    return '${dt.day}/${dt.month} $hh:$mm';
  }
}
