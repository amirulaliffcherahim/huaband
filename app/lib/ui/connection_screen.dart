import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';
import '../data/datagovmy_weather.dart';
import '../data/metmalaysia_weather.dart';
import '../data/weather_api.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/blurred_sheet.dart';
import 'design/zen_card.dart';
import 'design/zen_segmented_control.dart';
import 'qr_scanner_screen.dart';
import 'technical_cards.dart';

/// Connection: every external dependency in one calm place — the band, phone
/// sensors, the server, and the local database.
class ConnectionScreen extends StatefulWidget {
  final BandController controller;

  const ConnectionScreen({super.key, required this.controller});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  bool _busy = false;
  String _weatherStatus = '';
  late final TextEditingController _metToken =
      TextEditingController(text: widget.controller.metToken);

  BandController get c => widget.controller;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _run(Future<void> Function() fn, [String? ok]) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (ok != null) _toast(ok);
    } catch (e) {
      _toast('Failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanQr() async {
    final ok = await c.ensureCameraPermission();
    if (!mounted) return;
    if (!ok) {
      _toast('Camera permission denied');
      return;
    }
    final target = await Navigator.of(context).push<QrTarget>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (target != null) {
      await c.connectByQrTarget(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final connected = c.stage == HandshakeStage.connected;
    final syncMinutes = c.autoSyncMinutes;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
      children: [
        ZenHeader('Connection', subtitle: 'Devices, services & sync'),
        if (_busy || c.isSyncing)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: const LinearProgressIndicator(minHeight: 3),
            ),
          ),

        // ── Wearable device ────────────────────────────────────────────
        ZenSectionHeader('Wearable device', subtitle: 'Bluetooth LE'),
        if (c.pairedMac != null)
          ZenCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: p.fill,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(Icons.watch_outlined, size: 20, color: p.accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.pairedName ?? c.pairedMac!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.rowTitle(p.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: connected ? p.good : p.textMuted,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _stageLabel(connected),
                                style: AppType.caption(p.textMuted, size: 11.5),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: () => c.reconnectSaved(),
                      icon: const Icon(Icons.link_rounded, size: 17),
                      label: const Text('Reconnect'),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _showDeviceDetails,
                      child: const Text('Details'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: c.toggleScan,
                icon: Icon(
                  c.isScanning
                      ? Icons.stop_rounded
                      : Icons.bluetooth_searching_rounded,
                  size: 17,
                ),
                label: Text(c.isScanning ? 'Stop scan' : 'Scan BLE'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _scanQr,
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                label: const Text('Scan QR'),
              ),
            ),
          ],
        ),
        if (c.errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              c.errorMessage!,
              style: AppType.body(p.highlight, size: 12.5),
            ),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Show all Huawei / Honor devices',
                  style: AppType.body(p.textSecondary, size: 13),
                ),
              ),
              Switch(
                value: c.showAllDevices,
                onChanged: c.setShowAllDevices,
              ),
            ],
          ),
        ),
        ZenSectionHeader(
          'Nearby bands',
          subtitle: '${c.scannedBands.length} found',
        ),
        if (c.scannedBands.isEmpty)
          ZenCard(
            child: Text(
              'Tap Scan BLE or Scan QR to find your band.',
              style: AppType.body(p.textMuted, size: 13),
            ),
          )
        else
          ZenGroup(
            children: [
              for (final band in c.scannedBands)
                ZenRow(
                  title: band.name,
                  subtitle: '${band.mac}  ·  ${band.rssi} dBm',
                  icon: Icons.bluetooth_rounded,
                  iconColor: p.accent,
                  trailing: FilledButton.tonal(
                    onPressed: () => c.connectToBand(band),
                    child: const Text('Connect'),
                  ),
                ),
            ],
          ),

        // ── Advanced band data ─────────────────────────────────────────
        const SizedBox(height: 8),
        _AdvancedBandData(controller: c, busy: _busy, onRun: _run),

        // ── Sensors & environment ──────────────────────────────────────
        ZenSectionHeader('Sensors & environment'),
        ZenCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              ZenRow(
                title: 'Camera',
                subtitle: 'Used to scan the pairing QR code',
                icon: Icons.photo_camera_outlined,
                iconColor: p.textSecondary,
                onTap: () async {
                  final ok = await c.ensureCameraPermission();
                  if (mounted) {
                    _toast(ok ? 'Camera permission granted' : 'Camera denied');
                  }
                },
                trailing: Text(
                  'Check',
                  style: AppType.label(p.accent, size: 12.5),
                ),
              ),
              ZenRow(
                title: 'GPS assist',
                subtitle: c.gpsAssistActive
                    ? 'Pushing phone location to the band'
                    : 'Waiting for the band to request a fix',
                icon: Icons.gps_fixed_rounded,
                iconColor: c.gpsAssistActive ? p.good : p.textSecondary,
              ),
              ZenRow(
                title: 'Weather service',
                subtitle: _weatherStatus.isEmpty
                    ? _providerLabel(c.weatherProvider)
                    : _weatherStatus,
                icon: Icons.wb_sunny_outlined,
                iconColor: p.textSecondary,
                trailing: TextButton(
                  onPressed: _busy ? null : _updateWeather,
                  child: const Text('Update'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                child: ZenSegmentedControl<String>(
                  segments: const [
                    (value: 'datagovmy', label: 'data.gov.my'),
                    (value: 'openmeteo', label: 'Open-Meteo'),
                    (value: 'metmalaysia', label: 'MET'),
                  ],
                  selected: c.weatherProvider,
                  onChanged: (v) => _run(() => c.setWeatherProvider(v)),
                ),
              ),
              if (c.weatherProvider == 'metmalaysia')
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
                  child: TextField(
                    controller: _metToken,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'METMalaysia token',
                      hintText: 'from developer.met.gov.my',
                    ),
                    onSubmitted: (v) => c.setMetToken(v),
                  ),
                ),
              if (c.weatherProvider == 'metmalaysia')
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _busy ? null : _probeMet,
                      child: const Text('Test token'),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AgnssCard(controller: c),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Answer GPS request as "unsupported"',
                        style: AppType.rowTitle(p.textPrimary)),
                    const SizedBox(height: 2),
                    Text(
                      c.pgnssReplyUnsupported
                          ? 'Replying — watching for assisted GPS requests'
                          : 'Silent — the band falls back to cold-start GPS',
                      style: AppType.caption(p.textMuted, size: 11.5),
                    ),
                  ],
                ),
              ),
              Switch(
                value: c.pgnssReplyUnsupported,
                onChanged: (v) => c.setPgnssReplyUnsupported(v),
              ),
            ],
          ),
        ),

        // ── Server & API ───────────────────────────────────────────────
        ZenSectionHeader('Server & API', subtitle: 'hua-node health store'),
        ZenCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ZenRow(
            title: 'API connectivity',
            subtitle: c.serverUrl.isEmpty
                ? 'No server configured'
                : (c.healthSummary == null
                    ? 'Not reachable — check the URL and token'
                    : '${c.healthSummary!.sampleCount} samples indexed · '
                        '${c.healthSummary!.daily.length} days'),
            icon: Icons.cloud_done_outlined,
            iconColor: c.healthSummary == null ? p.textMuted : p.good,
            trailing: TextButton(
              onPressed: _busy ? null : () => _run(c.refreshFromServer),
              child: const Text('Check'),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ServerCard(controller: c),

        // ── Local database & sync ──────────────────────────────────────
        ZenSectionHeader('Database & sync', subtitle: 'On this phone'),
        ZenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ZenStat('${c.workoutSummaries.length}', 'Workouts',
                        align: CrossAxisAlignment.start),
                  ),
                  Expanded(
                    child: ZenStat('${c.stepSamples.length}', 'Readings',
                        align: CrossAxisAlignment.start),
                  ),
                  Expanded(
                    child: ZenStat('${c.alarms.length}', 'Alarms',
                        align: CrossAxisAlignment.start),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: p.fill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Text('Auto-sync',
                        style: AppType.rowTitle(p.textPrimary)),
                    const Spacer(),
                    SizedBox(
                      width: 168,
                      child: ZenSegmentedControl<int>(
                        segments: const [
                          (value: 2, label: '2m'),
                          (value: 5, label: '5m'),
                          (value: 15, label: '15m'),
                          (value: 0, label: 'Off'),
                        ],
                        selected: syncMinutes,
                        onChanged: (v) => c.setAutoSyncMinutes(v),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FutureBuilder<int>(
                future: c.sessionStore.loadLastSyncEpoch(),
                builder: (context, snap) {
                  final epoch = snap.data ?? 0;
                  return Row(
                    children: [
                      Icon(Icons.schedule_rounded, size: 16, color: p.textMuted),
                      const SizedBox(width: 8),
                      Text(
                        epoch > 0
                            ? 'Last sync ${_when(epoch)}'
                            : 'Never synced on this phone',
                        style: AppType.caption(p.textMuted, size: 11.5),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: c.isSyncing ? null : () => _run(c.syncNow),
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: Text(c.isSyncing ? 'Syncing…' : 'Sync now'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _run(c.refreshFromServer),
                      icon: const Icon(Icons.cloud_download_outlined, size: 17),
                      label: const Text('From server'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Sync now pulls the band and uploads to your server. '
                'From server reloads the stored history.',
                style: AppType.caption(p.textMuted, size: 11.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _probeMet() async {
    setState(() => _busy = true);
    final out = await MetMalaysiaWeather(token: c.metToken).probe();
    if (!mounted) return;
    setState(() => _busy = false);
    await showBlurredDialog<void>(
      context,
      title: 'MET raw reply',
      builder: (ctx) {
        final p = ctx.palette;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              out,
              style: TextStyle(
                fontFamily: 'monospace',
                fontFamilyFallback: const ['Nunito'],
                fontSize: 11.5,
                height: 1.4,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        );
      },
    );
  }

  String _providerLabel(String provider) {
    switch (provider) {
      case 'metmalaysia':
        return 'METMalaysia · token required';
      case 'openmeteo':
        return 'Open-Meteo · free, no key';
      default:
        return 'data.gov.my · MET forecast';
    }
  }

  String _stageLabel(bool connected) {
    if (connected) return 'Connected · ${c.batteryLevel ?? '—'}%';
    switch (c.stage) {
      case HandshakeStage.linkParams:
      case HandshakeStage.securityNegotiation:
        return 'Linking to band…';
      case HandshakeStage.confirmOnBand:
        return 'Confirm the pairing prompt on your band';
      case HandshakeStage.authenticating:
        return 'Authenticating…';
      case HandshakeStage.initializing:
        return 'Finishing setup…';
      case HandshakeStage.failed:
        return 'Saved · last attempt failed';
      default:
        return 'Saved · not connected';
    }
  }

  String _when(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000).toLocal();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month} $hh:$mm';
  }

  Future<void> _showDeviceDetails() async {
    await showBlurredSheet<void>(
      context,
      title: 'Device details',
      builder: (ctx) {
        final p = ctx.palette;
        final info = c.productInfo;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ZenGroup(
              children: [
                ZenRow(
                  title: 'Saved as',
                  subtitle: c.pairedName ?? '—',
                  trailing: Icon(Icons.watch_outlined, size: 18, color: p.textMuted),
                ),
                ZenRow(
                  title: 'MAC address',
                  subtitle: c.pairedMac ?? '—',
                  trailing: Icon(Icons.tag_rounded, size: 18, color: p.textMuted),
                ),
                if (info?.productModel != null)
                  ZenRow(title: 'Model', subtitle: info!.productModel),
                if (info?.softwareVersion != null)
                  ZenRow(title: 'Firmware', subtitle: info!.softwareVersion),
                if (info?.hardwareVersion != null)
                  ZenRow(title: 'Hardware', subtitle: info!.hardwareVersion),
                if (info?.serialNumber != null)
                  ZenRow(title: 'Serial', subtitle: info!.serialNumber),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'The MAC stays here rather than on the main screen.',
              style: AppType.caption(p.textMuted, size: 11.5),
            ),
          ],
        );
      },
    );
  }

  // ── Weather (unchanged protocol payloads) ────────────────────────────

  Future<void> _updateWeather() async {
    final useMet = c.weatherProvider == 'metmalaysia';
    final useGov = c.weatherProvider == 'datagovmy';
    setState(() => _weatherStatus = useGov
        ? 'Fetching data.gov.my (MET)…'
        : useMet
            ? 'Fetching METMalaysia…'
            : 'Fetching Open-Meteo…');

    if (useGov) {
      final f = await DataGovMyWeather().forecast();
      if (!mounted) return;
      if (f == null || !f.ok) {
        setState(() => _weatherStatus = 'data.gov.my: ${f?.error ?? 'no data'}');
        return;
      }
      final today = f.days.first;
      await _run(
        () => c.sendWeather(
          icon: today.icon,
          currentTemp: f.todayMid ?? 30,
          lowTemp: f.todayMin ?? 26,
          highTemp: f.todayMax ?? 32,
          location: f.location.isEmpty ? 'Kuala Lumpur' : f.location,
          hourly: [
            for (final h in f.hourlySlots())
              WeatherTimeData(h.ts, h.icon, h.temp),
          ],
          daily: [
            for (final d in f.days)
              WeatherDayData(
                timestampSec: d.epochSec ?? 0,
                icon: d.icon,
                highTemperature: d.maxTemp ?? 32,
                lowTemperature: d.minTemp ?? 26,
              ),
          ],
        ),
        'Weather sent to band',
      );
      setState(() => _weatherStatus =
          '${DataGovIcons.label(today.summary)} · '
          '${f.todayMin}–${f.todayMax}°C · ${f.days.length}d');
      return;
    }

    if (useMet) {
      if (c.metToken.trim().isEmpty) {
        setState(() => _weatherStatus =
            'METMalaysia needs a token — get one at developer.met.gov.my');
        return;
      }
      final met = MetMalaysiaWeather(token: c.metToken);
      final f = await met.forecast(locationName: 'Kuala Lumpur');
      if (!mounted) return;
      if (f == null || !f.ok) {
        setState(() => _weatherStatus = 'MET: ${f?.error ?? 'no data'}');
        return;
      }
      await _run(
        () => c.sendWeather(
          icon: f.icon,
          currentTemp: 30,
          lowTemp: 25,
          highTemp: 33,
          location: f.location.isEmpty ? 'Kuala Lumpur' : f.location,
        ),
        'MET forecast sent',
      );
      setState(() => _weatherStatus = 'MET: ${f.entries.first.summary}');
      return;
    }

    final loc = await c.refreshLocation();
    final lat = loc?.lat ?? 3.139;
    final lon = loc?.lon ?? 101.6869;
    final locLabel = loc != null
        ? '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}'
        : 'Kuala Lumpur';
    final w = await WeatherApi().current(lat, lon);
    if (!mounted) return;
    if (w == null) {
      setState(() => _weatherStatus = 'Open-Meteo unreachable');
      return;
    }
    await _run(
      () => c.sendWeather(
        icon: WeatherIcon.fromWmo(w.code),
        currentTemp: w.temperature,
        lowTemp: w.lowTemp,
        highTemp: w.highTemp,
        location: locLabel,
        humidity: w.humidity,
        uvIndex: w.uvIndex,
        feelLike: w.feelLike,
        windSpeed: w.windSpeed,
        windDirectionDeg: w.windDirection,
        hourly: [
          for (final h in w.hourly)
            WeatherTimeData(h.ts, WeatherIcon.fromWmo(h.code), h.temp),
        ],
        daily: [
          for (final d in w.daily)
            WeatherDayData(
              timestampSec: d.ts,
              icon: WeatherIcon.fromWmo(d.code),
              highTemperature: d.high,
              lowTemperature: d.low,
              sunrise: d.sunrise,
              sunset: d.sunset,
            ),
        ],
      ),
      'Weather sent to band',
    );
    setState(() =>
        _weatherStatus = '${w.temperature}°C, ${w.daily.length}d forecast sent');
  }
}

/// Raw sequence-file fetches stay reachable but folded away.
class _AdvancedBandData extends StatelessWidget {
  final BandController controller;
  final bool busy;
  final Future<void> Function(Future<void> Function(), [String?]) onRun;

  const _AdvancedBandData({
    required this.controller,
    required this.busy,
    required this.onRun,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final names = const [
      'hw.heart_rate',
      'hw.stress',
      'hw.spo2',
      'hw.sleep',
      'hw.heart_rate_variability',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ZenDisclosure(
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Advanced band data',
                style: AppType.cardTitle(p.textPrimary)),
            const SizedBox(height: 2),
            Text(
              'Sequence downloads, decoded payloads',
              style: AppType.caption(p.textMuted, size: 11.5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final name in names)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name.replaceFirst('hw.', ''),
                            style: AppType.rowTitle(p.textPrimary),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            controller.lastSequenceName == name &&
                                    controller.lastSequenceFile != null
                                ? '${controller.lastSequenceFile!.records.length} records · 7 days'
                                : '7 days of data',
                            style:
                                AppType.caption(p.textMuted, size: 11.5),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => onRun(() async {
                                final f =
                                    await controller.downloadSequenceFile(name);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(f == null
                                        ? '$name: download or parse failed'
                                        : '$name: ${f.records.length} records'),
                                  ),
                                );
                              }),
                      child: const Text('Fetch'),
                    ),
                  ],
                ),
              ),
            if (controller.decodedSleepStages.isNotEmpty ||
                controller.decodedSamples.isNotEmpty ||
                controller.decodedStress.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.fill,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (controller.decodedSleepStages.isNotEmpty)
                      Text(
                        '${controller.decodedSleepStages.length} stage minutes · '
                        'deep ${controller.decodedSleepStages.where((s) => s.isDeep).length} · '
                        'light ${controller.decodedSleepStages.where((s) => s.isLight).length} · '
                        'rem ${controller.decodedSleepStages.where((s) => s.isRem).length}',
                        style: AppType.caption(p.textSecondary, size: 11.5),
                      ),
                    if (controller.decodedStress.isNotEmpty)
                      Text(
                        '${controller.decodedStress.length} stress entries',
                        style: AppType.caption(p.textSecondary, size: 11.5),
                      ),
                    if (controller.decodedSamples.isNotEmpty)
                      Text(
                        '${controller.decodedSamples.where((s) => s != null).length} HRV readings',
                        style: AppType.caption(p.textSecondary, size: 11.5),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}