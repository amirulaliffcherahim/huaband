import 'dart:io';

import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';
import 'design/app_copy.dart';
import '../data/health_api.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/zen_card.dart';
import 'design/zen_multichart.dart';
import 'strava_web_upload_screen.dart';
import 'widgets/run_route_map.dart';

/// Full-screen run detail.
///
/// Runs carry a map, a ten-series chart and two metric cards; that does not fit
/// in a pull-up sheet, so this is a pushed page with its own scroll and app bar.
/// Every number comes from hua-node (`/api/analytics/run/<id>`).
class RunDetailScreen extends StatefulWidget {
  final BandController controller;
  final String canonicalId;
  final String title;
  final String? subtitle;
  /// Present when the run is still on the band (enables GPX + track fetch).
  final int? bandNumber;
  final double? distanceM;
  final int? movingS;

  const RunDetailScreen({
    super.key,
    required this.controller,
    required this.canonicalId,
    required this.title,
    this.subtitle,
    this.bandNumber,
    this.distanceM,
    this.movingS,
  });

  @override
  State<RunDetailScreen> createState() => _RunDetailScreenState();
}

class _RunDetailScreenState extends State<RunDetailScreen> {
  late Future<RunDeepDive?> _future;
  bool _busy = false;

  BandController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _future = c.fetchRunDeepDive(widget.canonicalId);
  }

  String _dur(int s) {
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${sec}s';
    return '${sec}s';
  }

  String _pace(double? secPerKm) {
    if (secPerKm == null || secPerKm <= 0 || secPerKm > 1800) return '—';
    final s = secPerKm.round();
    return "${s ~/ 60}'${(s % 60).toString().padLeft(2, '0')}\"/km";
  }

  Future<void> _upload() async {
    setState(() => _busy = true);
    final fit = await c.prepareWorkoutFit(widget.canonicalId);
    final meta = await c.api?.fetchFitMeta(widget.canonicalId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (fit == null) {
      final reason = c.api?.lastError ?? 'server .fit unavailable';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('FIT failed · $reason')),
      );
      return;
    }
    final bytes = meta?['bytes'];
    final gps = meta?['gps_pts'];
    final hr = meta?['hr_pts'];
    final avgHr = meta?['avg_hr'];
    final cad = meta?['avg_cadence_spm'];
    final receipt = BytesFormat.kb(bytes) +
        (gps == 0 ? ' · HR only (0 GPS pts)' : ' · $gps GPS pts') +
        (hr != null ? ' · $hr HR pts' : '') +
        (avgHr != null ? ' · Avg $avgHr bpm' : '') +
        (cad != null ? ' · $cad spm' : '');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('FIT ready · $receipt')),
    );
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StravaWebUploadScreen(
        fitPath: fit.path,
        fileName: fit.uri.pathSegments.last,
      ),
    ));
  }

  Future<void> _exportFit() async {
    setState(() => _busy = true);
    final ok = await c.exportWorkoutFit(widget.canonicalId);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Share sheet opened' : 'Could not build .fit')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.textPrimary,
        title: Text(widget.title,
            style: AppType.cardTitle(p.textPrimary).copyWith(fontSize: 18)),
        actions: [
          IconButton(
            tooltip: 'Upload to Strava',
            onPressed: _busy ? null : _upload,
            icon: Icon(Icons.cloud_upload_rounded, color: p.accent),
          ),
          IconButton(
            tooltip: 'Export .fit',
            onPressed: _busy ? null : _exportFit,
            icon: Icon(Icons.ios_share_rounded, color: p.accent),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: FutureBuilder<RunDeepDive?>(
        future: _future,
        builder: (ctx, snap) {
          final sci = snap.data;
          final loading = snap.connectionState == ConnectionState.waiting;
          final distKm = ((sci != null && sci.trackPoints.isNotEmpty)
                  ? (sci.trackPoints.last.distM / 1000)
                  : ((widget.distanceM ?? 0) / 1000));
          final moving = sci?.scrubPoints.isNotEmpty == true
              ? (sci!.scrubPoints.last.tSec - sci.scrubPoints.first.tSec)
              : (widget.movingS ?? 0);
          return ListView(
            padding: EdgeInsets.fromLTRB(
                16, 4, 16, 40 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (widget.subtitle != null)
                Text(widget.subtitle!,
                    style: AppType.caption(p.textMuted, size: 12)),
              const SizedBox(height: 10),
              ZenCard(
                child: Row(
                  children: [
                    Expanded(
                        child: ZenStat(
                            distKm > 0
                                ? '${distKm.toStringAsFixed(2)} km'
                                : '—',
                            'distance')),
                    Expanded(
                        child: ZenStat(
                            moving > 0 ? _dur(moving) : '—', 'moving')),
                    Expanded(
                        child: ZenStat(
                            _pace(sci?.avgGapSecPerKm ??
                                (moving > 0 && distKm > 0
                                    ? moving / distKm
                                    : null)),
                            _copy.gap)),
                    Expanded(
                        child: ZenStat(
                            sci?.avgHrBpm != null
                                ? '${sci!.avgHrBpm!.round()} bpm'
                                : '—',
                            'avg HR')),
                  ],
                ),
              ),
              if (loading) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (sci != null && sci.trackPoints.length >= 2) ...[
                const SizedBox(height: 14),
                ZenRouteMapReplay(trackPoints: sci.trackPoints),
              ],
              if (sci != null && sci.scrubPoints.length >= 2) ...[
                const SizedBox(height: 14),
                ZenCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Run streams',
                          style: AppType.cardTitle(p.textPrimary)),
                      const SizedBox(height: 4),
                      Text(
                        'Pace, GAP, HR, elevation, cadence and running dynamics on one axis.',
                        style: AppType.caption(p.textMuted, size: 11),
                      ),
                      const SizedBox(height: 12),
                      ZenRunMultiChart(points: sci.scrubPoints, height: 250),
                    ],
                  ),
                ),
              ],
              if (sci?.form != null && !sci!.form!.isEmpty) ...[
                const SizedBox(height: 14),
                _formCard(p, sci.form!),
              ],
              if (sci != null && sci.splits.isNotEmpty) ...[
                const SizedBox(height: 14),
                _splitsCard(p, sci.splits),
              ],
              if (sci?.bandZones != null &&
                  (sci?.bandZones?.seconds.any((s) => s > 0) ?? false)) ...[
                const SizedBox(height: 14),
                _bandZonesCard(p, sci!.bandZones!),
              ],
              const SizedBox(height: 14),
              ZenCard(
                child: Wrap(
                  spacing: 18,
                  runSpacing: 14,
                  children: [
                    _tile(
                        _copy.trimp,
                        sci?.trimp != null
                            ? sci!.trimp!.toStringAsFixed(0)
                            : '—'),
                    _tile(
                        _copy.economy,
                        sci?.efGap != null
                            ? sci!.efGap!.toStringAsFixed(2)
                            : (sci?.efficiency?.efficiencyFactor != null
                                ? (sci!.efficiency!.efficiencyFactor! / 100)
                                    .toStringAsFixed(2)
                                              : '—')),
                    _tile(
                        sci?.decouplingPct != null
                            ? _copy.decouplingLabel(sci!.decouplingPct!)
                            : _copy.decoupling,
                        sci?.decouplingPct != null
                            ? '${sci!.decouplingPct!.toStringAsFixed(1)}%'
                            : '—'),
                    if (!c.simpleMode && sci?.efficiency != null) ...[
                      _tile(
                          _copy.vo2,
                          sci!.efficiency!.vo2AtPace?.toStringAsFixed(1) ?? '—'),
                      _tile(
                          _copy.pctVo2,
                          sci.efficiency!.pctVo2maxUsed != null
                              ? '${sci.efficiency!.pctVo2maxUsed!.toStringAsFixed(0)}%'
                              : '—'),
                    ],
                    if (c.simpleMode &&
                        sci?.efficiency?.pctVo2maxUsed != null)
                      _tile(
                          _copy.vo2,
                          '${sci!.efficiency!.pctVo2maxUsed!.toStringAsFixed(0)}% of max'),
                    _tile(
                        sci?.elevSource == 'srtm30m'
                            ? 'Elev gain (terrain)'
                            : 'Elev gain',
                        (sci?.elevGainM ?? 0) > 0
                            ? '${sci!.elevGainM!.round()} m'
                            : '—'),
                    _tile('Max HR',
                        sci?.maxHrBpm != null
                            ? '${sci!.maxHrBpm!.round()} bpm'
                            : '—'),
                  ],
                ),
              ),
              if (widget.bandNumber != null) ...[
                const SizedBox(height: 14),
                ZenCard(
                  child: Row(
                    children: [
                      if (sci?.trackPoints.isEmpty ?? true)
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.route_rounded, size: 18),
                          label: const Text('Fetch GPS track'),
                          onPressed: () async {
                            final ref = c.workoutRefs
                                .where((r) => r.number == widget.bandNumber)
                                .toList();
                            if (ref.isEmpty) return;
                            await c.fetchWorkoutTrack(ref.first);
                            if (!mounted) return;
                            setState(() {
                              _future = c.fetchRunDeepDive(widget.canonicalId);
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Export GPX'),
                          onPressed: () async {
                            final w = c.workoutSummaries
                                .where((x) => x.number == widget.bandNumber)
                                .toList();
                            final track =
                                c.workoutTracks[widget.bandNumber!] ?? const [];
                            if (w.isEmpty || track.isEmpty) return;
                            final gpx = buildGpx(
                              name: '${w.first.typeName} ${w.first.startTime}',
                              type: w.first.typeName,
                              points: track,
                            );
                            try {
                              const dir = '/storage/emulated/0/Download/HuaBand';
                              final d = Directory(dir);
                              if (!await d.exists()) await d.create(recursive: true);
                              final f =
                                  File('$dir/workout-${w.first.number}.gpx');
                              await f.writeAsString(gpx);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Saved ${f.path}')),
                              );
                            } catch (_) {}
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  AppCopy get _copy => AppCopy(c.simpleMode);

  Widget _tile(String k, String v) => SizedBox(
        width: 96,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(k, style: AppType.caption(context.palette.textMuted, size: 11)),
            const SizedBox(height: 3),
            Text(v,
                style: AppType.numeric(context.palette.textPrimary,
                    size: 14, weight: 650)),
          ],
        ),
      );

  Widget _formCard(AppPalette p, RunningForm f) => ZenCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Running form', style: AppType.cardTitle(p.textPrimary)),
                const Spacer(),
                // A citation is technical vocabulary; keep it out of Simple.
                if (!c.simpleMode)
                  Text(f.provenance ?? 'Moore 2016',
                      style: AppType.caption(p.textMuted, size: 10.5)),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 12,
              children: [
                for (final (label, stat, unit) in <(String, FormStat?, String)>[
                  ('Cadence', f.cadence, 'spm'),
                  ('Stride', f.strideLength, 'm'),
                  ('Contact', f.groundContact, 'ms'),
                  ('Vert osc', f.verticalOscillation, 'mm'),
                ])
                  if (stat != null)
                    SizedBox(
                      width: 82,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label,
                              style: AppType.caption(p.textMuted, size: 11)),
                          Text(
                            '${stat.avg.toStringAsFixed(stat.avg < 10 ? 2 : 0)} $unit',
                            style: AppType.numeric(p.textPrimary,
                                size: 14, weight: 680),
                          ),
                          if (stat.inRange != null &&
                              label != 'Stride' &&
                              label != 'Cadence'
                              && label != 'Contact')
                            Text(stat.inRange! ? 'in range' : 'outside range',
                                style: AppType.caption(
                                    stat.inRange! ? p.good : p.chartWarn,
                                    size: 9.5)),
                        ],
                      ),
                    ),
              ],
            ),
          ],
        ),
      );

  Widget _splitsCard(AppPalette p, List<RunSplit> splits) {
    final full = splits.where((s) => !s.partial).toList();
    final avg = full.isEmpty
        ? null
        : full.fold<double>(0, (a, s) => a + (s.paceSecPerKm ?? 0)) /
            full.where((s) => s.paceSecPerKm != null).length;
    String pace(double? s) => s == null
        ? '—'
        : "${s ~/ 60}'${(s.round() % 60).toString().padLeft(2, '0')}\"";
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Splits', style: AppType.cardTitle(p.textPrimary)),
              const Spacer(),
              Text(
                avg == null ? 'per km' : 'avg ${pace(avg)} /km',
                style: AppType.caption(p.textMuted, size: 10.5),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Cut from the band 1 Hz distance and time stream.',
            style: AppType.caption(p.textMuted, size: 10.5),
          ),
          const SizedBox(height: 10),
          for (final s in splits)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      s.partial
                          ? '${(s.distanceM / 1000).toStringAsFixed(2)} km'
                          : '${s.km} km',
                      style: AppType.caption(p.textMuted, size: 11),
                    ),
                  ),
                  SizedBox(
                    width: 54,
                    child: Text(
                      pace(s.paceSecPerKm),
                      style: AppType.numeric(p.textPrimary,
                          size: 13, weight: 680),
                    ),
                  ),
                  Expanded(
                    child: _splitBar(p, s.paceSecPerKm, avg),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 52,
                    child: Text(
                      s.avgHrBpm == null
                          ? '—'
                          : '${s.avgHrBpm!.round()} bpm',
                      style: AppType.caption(p.textMuted, size: 10),
                    ),
                  ),
                  SizedBox(
                    width: 46,
                    child: Text(
                      (s.elevGainM ?? 0) > 0
                          ? '+${s.elevGainM!.round()} m'
                          : '${(s.elevLossM ?? 0).round()} m',
                      style: AppType.caption(p.textMuted, size: 10),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Fast/slow bar around the average: left = faster, right = slower.
  Widget _splitBar(AppPalette p, double? paceSec, double? avgSec) {
    if (paceSec == null || avgSec == null || avgSec <= 0) {
      return const SizedBox(height: 8);
    }
    final delta = (paceSec - avgSec) / avgSec;
    final frac = (delta.abs() / 0.2).clamp(0.04, 1.0);
    final faster = delta < 0;
    return SizedBox(
      height: 8,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: p.fill,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Align(
            alignment: faster ? Alignment.centerLeft : Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: frac,
              child: Container(
                decoration: BoxDecoration(
                  color: faster ? p.good : p.chartWarn,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bandZonesCard(AppPalette p, BandZones z) {
    // One denominator for every row, including <Z1, so 9m cannot look
    // like 34m.
    final frac = AppCopy.zoneFractions(z.belowZ1S, z.seconds);
    String bound(int v) =>
        z.mode == 'pace' ? "${v ~/ 60}'${(v % 60).toString().padLeft(2, '0')}\"" : '$v';
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(z.mode == 'pace' ? 'Band pace zones' : 'Band HR zones',
                  style: AppType.cardTitle(p.textPrimary)),
              const Spacer(),
              Text('computed by the band',
                  style: AppType.caption(p.textMuted, size: 10.5)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            z.mode == 'pace'
                ? 'Seconds the band attributes to each pace zone, with the bounds it was configured with.'
                : 'Seconds the band attributes to each heart-rate zone, with the bounds it was configured with.',
            style: AppType.caption(p.textMuted, size: 10.5),
          ),
          const SizedBox(height: 12),
          if (z.belowZ1S > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 54,
                    child: Text(
                      z.mode == 'pace'
                          ? '<Z1 >${bound(z.bounds[0])}'
                          : '<Z1 <${z.bounds.isNotEmpty ? z.bounds[0] : 0}',
                      style: AppType.caption(p.textMuted, size: 10),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: frac[0],
                        minHeight: 7,
                        backgroundColor: p.fill,
                        valueColor:
                            AlwaysStoppedAnimation(p.textMuted),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 46,
                    child: Text(
                      '${z.belowZ1S ~/ 60}m ${z.belowZ1S % 60}s',
                      style: AppType.numeric(p.textMuted,
                          size: 11, weight: 640),
                    ),
                  ),
                ],
              ),
            ),
          for (var i = 0; i < z.seconds.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 54,
                    child: Text(
                      'Z${i + 1} ${i < z.bounds.length - 1 ? bound(z.bounds[i]) + '–' + bound(z.bounds[i + 1]) : ''}',
                      style: AppType.caption(p.textMuted, size: 10),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: frac[i + 1],
                        minHeight: 7,
                        backgroundColor: p.fill,
                        valueColor: AlwaysStoppedAnimation(p.accent),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 46,
                    child: Text(
                      '${z.seconds[i] ~/ 60}m ${z.seconds[i] % 60}s',
                      style: AppType.numeric(p.textPrimary,
                          size: 11, weight: 640),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class BytesFormat {
  static String kb(Object? bytes) {
    final n = (bytes as num?)?.toDouble();
    if (n == null || n <= 0) return 'size unknown';
    return '${(n / 1024).toStringAsFixed(1)} KB';
  }
}
