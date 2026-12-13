import 'package:flutter/material.dart';

import '../data/band_controller.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/zen_card.dart';
import 'health_metrics.dart';

/// Technical, rarely-touched configuration. Lives in Connection, never on the
/// data screens: those are for readings, not for URLs.
class ServerCard extends StatefulWidget {
  final BandController controller;

  const ServerCard({super.key, required this.controller});

  @override
  State<ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends State<ServerCard> {
  late final TextEditingController _url =
      TextEditingController(text: widget.controller.serverUrl);
  late final TextEditingController _token =
      TextEditingController(text: widget.controller.serverToken);

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final summary = widget.controller.healthSummary;
    final configured = widget.controller.serverUrl.isNotEmpty;
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_outlined, size: 18, color: p.textSecondary),
              const SizedBox(width: 8),
              Text('Server endpoint', style: AppType.cardTitle(p.textPrimary)),
              const Spacer(),
              ZenBadge(configured ? 'set' : 'not set', color: p.textMuted),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Vitals are stored on your server, not on this phone.',
            style: AppType.body(p.textMuted, size: 12.5),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _url,
            decoration: const InputDecoration(
              labelText: 'Server URL',
              hintText: 'https://your-huanode-host.example',
            ),
            onSubmitted: (v) =>
                widget.controller.setServerUrl(v, token: _token.text),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _token,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'API token',
              hintText: 'from hua-node API_TOKEN',
            ),
            onSubmitted: (v) =>
                widget.controller.setServerUrl(_url.text, token: v),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                await widget.controller.setServerUrl(_url.text,
                    token: _token.text);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_url.text.trim().isEmpty
                        ? 'Server cleared — data stays in session only'
                        : 'Server saved')),
                  );
                }
              },
              icon: const Icon(Icons.save_outlined, size: 17),
              label: const Text('Save'),
            ),
          ),
          if (summary != null && summary.daily.isNotEmpty) ...[
            Divider(height: 20, color: p.cardBorder),
            Text(
              'Last ${summary.daily.length} days',
              style: AppType.label(p.textSecondary, size: 12),
            ),
            const SizedBox(height: 4),
            for (final d in summary.daily.take(7))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(d.day,
                          style: AppType.caption(p.textMuted, size: 11.5)),
                    ),
                    Expanded(
                      child: Text(
                        '${d.steps} steps · ${normalizeKcal(d.calories)} kcal · ${d.distance} m',
                        style: AppType.caption(p.textSecondary, size: 11.5),
                      ),
                    ),
                    Text(
                      d.hrAvg > 0 ? '${d.hrAvg} bpm' : '—',
                      style: AppType.numeric(p.textMuted, size: 11.5, weight: 600),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class AgnssCard extends StatefulWidget {
  final BandController controller;

  const AgnssCard({super.key, required this.controller});

  @override
  State<AgnssCard> createState() => _AgnssCardState();
}

class _AgnssCardState extends State<AgnssCard> {
  late final TextEditingController _url =
      TextEditingController(text: widget.controller.agnssUrl);
  bool _open = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = widget.controller;
    final effective = c.effectiveAgnssUrl;
    final enabled = effective.isNotEmpty;
    // The receipt is the truth: an offer with no ACK must never read as
    // "Updated 7.2 KB", and a rejected transfer must say why.
    final r = c.agnssReceipt;
    final statusText = c.agnssAwaitingAck
        ? 'Offered to band — waiting for ACK…'
        : r != null
            ? r.describe()
            : enabled
                ? (c.agnssUrl.trim().isEmpty
                    ? 'Auto via server (/api/agnss/rtcm33)'
                    : 'RTCM 3.3 assist enabled')
                : 'Not configured — cold-start GPS';
    final skip = c.agnssPgnssSkip;
    return ZenCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
              child: Row(
                children: [
                  Icon(Icons.satellite_alt_rounded,
                      size: 18, color: p.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('GPS ephemeris',
                            style: AppType.rowTitle(p.textPrimary)),
                        const SizedBox(height: 2),
                        Text(
                          statusText,
                          style: AppType.caption(p.textMuted, size: 11.5),
                        ),
                      ],
                    ),
                  ),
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
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'RTCM 3.3 ephemeris, uploaded on connect or on demand.',
                    style: AppType.body(p.textMuted, size: 12.5),
                  ),
                  if (skip != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      skip,
                      style: AppType.caption(p.textMuted, size: 11.5),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _url,
                    decoration: InputDecoration(
                      labelText: 'Ephemeris URL (optional override)',
                      hintText: effective.isNotEmpty
                          ? effective
                          : 'https://your-huanode-host.example/api/agnss/rtcm33',
                    ),
                    onSubmitted: c.setAgnssUrl,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (enabled && c.isConnected)
                        TextButton.icon(
                          onPressed: c.agnssActive
                              ? null
                              : () async {
                                  final ok = await c.updateAgnssNow();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(ok
                                            ? 'AGNSS offered to band — waiting for ACK'
                                            : (c.lastAgnssError ??
                                                'GPS ephemeris fetch failed')),
                                      ),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.my_location_rounded, size: 16),
                          label: const Text('Sync AGNSS Now'),
                        ),
                      TextButton.icon(
                        onPressed: () async {
                          await c.setAgnssUrl(_url.text);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(_url.text.trim().isEmpty
                                    ? 'Using server default AGNSS URL'
                                    : 'Ephemeris URL saved'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.save_outlined, size: 17),
                        label: const Text('Save'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
