import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';
import '../data/health_api.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/blurred_sheet.dart';
import 'design/zen_card.dart';
import 'design/zen_charts.dart';
import 'design/zen_multichart.dart';
import 'run_detail_screen.dart';
import 'design/zen_segmented_control.dart';
import 'strava_web_upload_screen.dart';
import 'widgets/band_status_pill.dart';
import 'widgets/run_route_map.dart';

/// Activity: the workout and run-planning hub.
class WorkoutsScreen extends StatefulWidget {
  final BandController controller;
  final VoidCallback? onOpenConnection;

  const WorkoutsScreen({
    super.key,
    required this.controller,
    this.onOpenConnection,
  });

  @override
  State<WorkoutsScreen> createState() => _WorkoutsScreenState();
}

class _WorkoutsScreenState extends State<WorkoutsScreen> {
  String _selectedRecordDist = '1k';
  static const _shareChannel = MethodChannel('com.huaband.app/rfcomm');

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
    if (widget.controller.workoutSummaries.isEmpty &&
        widget.controller.stage == HandshakeStage.connected) {
      widget.controller.loadWorkouts();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  BandController get c => widget.controller;

  String _dur(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  String _km(int? metres) {
    if (metres == null || metres <= 0) return '—';
    return '${(metres / 1000).toStringAsFixed(2)} km';
  }

  String _pace(WorkoutSummary w) {
    final dist = w.distance ?? 0;
    final sec = w.durationValue.inSeconds;
    // Below 500 m the band's own distance is unreliable (no GPS fix), and a
    // pace derived from it is meaningless — hide it rather than show 310'/km.
    if (dist < 500 || sec <= 0) return '—';
    final secPerKm = (sec / (dist / 1000)).round();
    final m = secPerKm ~/ 60;
    final s = secPerKm % 60;
    return "$m'${s.toString().padLeft(2, '0')}\"/km";
  }

  String _dateLabel(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')} $hh:$mm';
  }

  IconData _sportIcon(int? type) {
    if (type == 0x01 || type == 0x04 || type == 0x0D) {
      return Icons.directions_run;
    }
    if (type == 0x02 || type == 0x05 || type == 0x0C) {
      return Icons.directions_walk;
    }
    if (type == 0x03 || type == 0x06 || type == 0x17) {
      return Icons.directions_bike;
    }
    if (type == 0x0A || type == 0x0B) return Icons.pool;
    return Icons.fitness_center;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final connected = c.stage == HandshakeStage.connected;
    final bandDistM =
        c.workoutSummaries.fold<int>(0, (sum, w) => sum + (w.distance ?? 0));
    final bandDur = c.workoutSummaries
        .fold<Duration>(Duration.zero, (sum, w) => sum + w.durationValue);
    final stravaDistM = c.stravaActivities
        .fold<int>(0, (sum, a) => sum + a.distanceM.round());
    final stravaDur = Duration(
      seconds: c.stravaActivities.fold<int>(0, (sum, a) => sum + a.movingSec),
    );
    final totalCount = c.workoutSummaries.length + c.stravaActivities.length;
    final totalDistM = bandDistM + stravaDistM;
    final totalDur = bandDur + stravaDur;

    return RefreshIndicator(
      color: p.accent,
      onRefresh: () async {
        HapticFeedback.mediumImpact();
        if (connected) {
          await c.loadWorkouts();
        } else {
          await c.refreshFromServer();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 64.0 + MediaQuery.paddingOf(context).bottom + 36.0),
        children: [
          ZenHeader(
            'Activity',
            subtitle: 'Runs & plans',
            actions: [
              BandStatusPill(
                controller: c,
                onOpenConnection: widget.onOpenConnection,
              ),
            ],
          ),
          if (c.isLoadingWorkouts)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: const LinearProgressIndicator(minHeight: 3),
              ),
            ),

          // ── Summary ────────────────────────────────────────────────────
          ZenCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ZenHero('$totalCount', unit: 'workouts', size: 36),
                const Spacer(),
                ZenStat((totalDistM / 1000).toStringAsFixed(1), 'km'),
                const SizedBox(width: 18),
                ZenStat(_dur(totalDur), 'time'),
              ],
            ),
          ),

          // ── Risk & phase guardrails ───────────────────────────────────
          if (c.riskSnapshot != null) ...[
            ZenSectionHeader('Risk & phase'),
            ZenCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c.riskSnapshot!.safeMaxKmToday != null) ...[
                    Text(
                      'Safe max today ≤ ${c.riskSnapshot!.safeMaxKmToday!.toStringAsFixed(1)} km',
                      style: AppType.sectionHeader(p.textPrimary),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      ZenBadge(
                        _phaseLabel(c.riskSnapshot!.phase),
                        color: p.accent,
                      ),
                      const SizedBox(width: 8),
                      ZenBadge(
                        switch (c.riskSnapshot!.riskLevel) {
                          'red' => 'High load',
                          'amber' => 'Watch',
                          _ => 'Clear',
                        },
                        color: switch (c.riskSnapshot!.riskLevel) {
                          'red' => p.danger,
                          'amber' => p.chartWarn,
                          _ => p.chartGood,
                        },
                      ),
                      if (c.riskSnapshot!.taperStatus != null) ...[
                        const SizedBox(width: 8),
                        ZenBadge(
                          c.riskSnapshot!.taperStatus!.replaceAll('_', ' '),
                          color: p.textMuted,
                        ),
                      ],
                      const Spacer(),
                      if (c.riskSnapshot!.ctl != null)
                        Text(
                          '${c.label('CTL', 'Fitness')} '
                          '${c.riskSnapshot!.ctl!.toStringAsFixed(0)} · '
                          '${c.label('TSB', 'Freshness')} '
                          '${c.riskSnapshot!.tsb!.toStringAsFixed(0)}',
                          style: AppType.numeric(p.textMuted, size: 11, weight: 600),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (c.riskSnapshot!.flags.isEmpty)
                    Text(
                      'No load flags. Keep the long-run cap and sleep steady.',
                      style: AppType.body(p.textMuted, size: 12.5),
                    )
                  else ...[
                    for (final f in c.riskSnapshot!.flags)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              f.grade == 'red'
                                  ? Icons.error_outline_rounded
                                  : Icons.warning_amber_rounded,
                              size: 16,
                              color: f.grade == 'red'
                                  ? p.danger
                                  : f.grade == 'amber'
                                      ? p.chartWarn
                                      : p.chartGood,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(f.title,
                                      style: AppType.rowTitle(p.textPrimary)),
                                  Text(f.detail,
                                      style: AppType.caption(p.textMuted,
                                          size: 11.5)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (c.riskSnapshot!.flags.any((f) => f.evidence.isNotEmpty))
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => showBlurredSheet<void>(
                            context,
                            title: 'Sources & methodology',
                            builder: (_) => Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final f in c.riskSnapshot!.flags)
                                  if (f.evidence.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 12),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(f.title,
                                              style: AppType.rowTitle(
                                                  p.textPrimary)),
                                          const SizedBox(height: 2),
                                          Text(f.evidence,
                                              style: AppType.caption(
                                                  p.textMuted,
                                                  size: 12)),
                                        ],
                                      ),
                                    ),
                              ],
                            ),
                          ),
                          icon: Icon(Icons.info_outline_rounded,
                              size: 14, color: p.textMuted),
                          label: Text('Sources & methodology',
                              style: AppType.caption(p.textMuted, size: 11.5)),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],

          // ── Weekly / Monthly / Yearly Progress & Cumulative Chart ──────
          if (c.overview != null) ...[
            ZenSectionHeader(
              'Training progress',
              subtitle:
                  '${c.overview!.allSportStreakWeeks}w streak (best ${c.overview!.longestStreakWeeks}w) · '
                  'Eddington E=${c.overview!.eddingtonKm}',
            ),
            ZenCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Granularity on its own row, then the From/To window, so the
                  // segmented control never gets squeezed.
                  ZenSegmentedControl<String>(
                    segments: const [
                      (value: 'week', label: 'Week'),
                      (value: 'month', label: 'Month'),
                      (value: 'year', label: 'Year'),
                    ],
                    selected: c.overviewGranularity,
                    onChanged: (g) => c.setOverviewFilter(granularity: g),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _windowPicker(
                        context,
                        label: 'From',
                        value: _effectiveWindow(c.overview!).$1,
                        keys: _periodKeys(c.overview!, c.overviewGranularity),
                        onPick: (v) => c.setOverviewFilter(from: v),
                      ),
                      const SizedBox(width: 8),
                      _windowPicker(
                        context,
                        label: 'To',
                        value: _effectiveWindow(c.overview!).$2,
                        keys: _periodKeys(c.overview!, c.overviewGranularity),
                        onPick: (v) => c.setOverviewFilter(to: v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // M-S 7-day strip
                  if (c.overview!.currentWeek.isNotEmpty)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final d in c.overview!.currentWeek)
                          Column(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: ((d['count'] as num?)?.toInt() ?? 0) > 0
                                      ? p.accent
                                      : p.textMuted.withValues(alpha: 0.14),
                                  border: d['is_today'] == true
                                      ? Border.all(color: p.highlight, width: 1.8)
                                      : null,
                                ),
                                child: Text(
                                  '${d['label']}',
                                  style: AppType.label(
                                    ((d['count'] as num?)?.toInt() ?? 0) > 0
                                        ? Colors.white
                                        : p.textMuted,
                                    size: 11.5,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                ((d['distance_m'] as num?)?.toInt() ?? 0) > 0
                                    ? (((d['distance_m'] as num).toDouble()) / 1000)
                                        .toStringAsFixed(1)
                                    : '·',
                                style: AppType.numeric(p.textMuted,
                                    size: 10, weight: 580),
                              ),
                            ],
                          ),
                      ],
                    ),
                  if (c.overview!.weeklyBars.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      '${c.overviewGranularity == 'week' ? 'Weekly' : c.overviewGranularity == 'month' ? 'Monthly' : 'Yearly'} running volume',
                      style: AppType.label(p.textMuted, size: 11.5),
                    ),
                    const SizedBox(height: 6),
                    // Week-over-week: up (teal) when the week beat the one
                    // before it, down (coral) when it fell short - the point
                    // of dropping the cumulative curve.
                    () {
                      final bars = _barsInWindow(c.overview!);
                      final vals = [
                        for (final b in bars)
                          ((b['distance_m'] as num?)?.toDouble() ?? 0) / 1000,
                      ];
                      final colors = <Color>[];
                      for (var i = 0; i < vals.length; i++) {
                        if (i == 0) {
                          colors.add(p.accent);
                          continue;
                        }
                        colors.add(vals[i] >= vals[i - 1]
                            ? p.chartGood
                            : p.chartHr);
                      }
                      final up = [
                        for (var i = 1; i < vals.length; i++)
                          if (vals[i] >= vals[i - 1]) i,
                      ].length;
                      final down = vals.length - 1 - up;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '$up up · $down down',
                                style: AppType.caption(p.textMuted, size: 11),
                              ),
                              const Spacer(),
                              Text(
                                'green = above previous week',
                                style: AppType.caption(p.textMuted, size: 10),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ZenBarChart(
                            bars: [
                              for (var i = 0; i < bars.length; i++)
                                (
                                  label: (bars[i]['label'] ??
                                          bars[i]['week_start'] ??
                                          '')
                                      .toString(),
                                  value: (vals[i] * 10).round(),
                                ),
                            ],
                            colors: colors,
                            height: 185,
                            barSlotWidth: 40,
                            format: (v) => (v / 10).toStringAsFixed(1),
                          ),
                        ],
                      );
                    }(),
                  ],
                  if (c.overview!.elevActualM > 0) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.terrain_rounded,
                            size: 15, color: p.textSecondary),
                        const SizedBox(width: 6),
                        Text(
                          'Elevation  ${c.overview!.elevActualM} m actual',
                          style: AppType.label(p.textSecondary, size: 12),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '≈ ${c.overview!.elevEquivalentM} m heat-equivalent',
                          style: AppType.label(p.highlight, size: 12),
                        ),
                      ],
                    ),
                  ],
                  if (c.overview!.heatmap.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      '26-week consistency · ${c.overview!.eddingtonNeeded} more '
                      '${c.overview!.eddingtonNextKm}km days for E=${c.overview!.eddingtonNextKm}',
                      style: AppType.caption(p.textMuted, size: 11),
                    ),
                    const SizedBox(height: 6),
                    ZenHeatmap(
                      levels: [
                        for (final cell in c.overview!.heatmap.take(182))
                          (cell['level'] as num?)?.toInt() ?? 0,
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],

          // ── Everything hua-node holds (band + Strava history in its index) ──
          if (c.serverWorkouts.isNotEmpty && c.serverWorkouts.length >
              c.workoutSummaries.length) ...[
            ZenSectionHeader(
              "Run archive",
              subtitle:
                  "${c.serverWorkouts.length} workouts from hua-node · band + Strava history",
            ),
            ZenCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0;
                      i < c.serverWorkouts.length && i < 60;
                      i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 66,
                        color: p.isDark
                            ? const Color(0x0DFFFFFF)
                            : p.cardBorder,
                      ),
                    _archiveRow(context, p, c.serverWorkouts[i]),
                  ],
                ],
              ),
            ),
          ],

          // ── Top 5 Personal Records (400m -> 42.2k, linked to runs) ────
          if (c.topRecords != null && c.topRecords!.distances.isNotEmpty) ...[
            const ZenSectionHeader(
              'Top 5 records',
              subtitle: 'Elapsed time · tap any effort to open run',
            ),
            ZenCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final dist in c.topRecords!.distances)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(dist.toUpperCase()),
                              selected: _selectedRecordDist == dist,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) =>
                                  setState(() => _selectedRecordDist = dist),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if ((c.topRecords!.records[_selectedRecordDist] ?? const [])
                      .isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No recorded $_selectedRecordDist effort yet.',
                        style: AppType.caption(p.textMuted, size: 12),
                      ),
                    )
                  else
                    for (final r
                        in c.topRecords!.records[_selectedRecordDist]!)
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _openRecordRun(r),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: 7, horizontal: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 26,
                                child: Text(
                                  r.rank == 1
                                      ? '#1'
                                      : r.rank == 2
                                          ? '#2'
                                          : r.rank == 3
                                              ? '#3'
                                              : '#${r.rank}',
                                  style: AppType.numeric(
                                    r.rank <= 3 ? p.highlight : p.textMuted,
                                    size: 12.5,
                                    weight: 750,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.rowTitle(p.textPrimary),
                                    ),
                                    Text(
                                      '${r.date} · ${_fmtPaceSec(r.paceSecPerKm)} · '
                                      '${r.speedKmh.toStringAsFixed(1)} km/h'
                                      '${r.insideLongerRun && r.runDistanceKm != null ? ' · in ${r.runDistanceKm!.toStringAsFixed(1)} km run' : ''}',
                                      style: AppType.caption(p.textMuted,
                                          size: 11),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                _dur(Duration(seconds: r.elapsedSec)),
                                style: AppType.numeric(p.textPrimary,
                                    size: 14, weight: 700),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.chevron_right_rounded,
                                  size: 18, color: p.textMuted),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],

          if (c.achievements != null && c.achievements!.trophies.isNotEmpty) ...[
            ZenSectionHeader(
              'Trophy case',
              subtitle:
                  '${c.achievements!.trophies.where((t) => t['status'] == 'earned').length} earned',
            ),
            ZenCard(
              child: Column(
                children: [
                  for (final t in c.achievements!.trophies.take(4))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Icon(
                            t['status'] == 'earned'
                                ? Icons.emoji_events_rounded
                                : Icons.flag_outlined,
                            size: 18,
                            color: t['status'] == 'earned'
                                ? p.highlight
                                : p.textMuted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${t['title']}',
                                    style: AppType.rowTitle(p.textPrimary)),
                                Text('${t['detail'] ?? ''}',
                                    style: AppType.caption(p.textMuted,
                                        size: 11.5)),
                              ],
                            ),
                          ),
                          ZenBadge(
                            t['status'] == 'earned'
                                ? 'Earned'
                                : '${t['progress_pct'] ?? 0}%',
                            color: t['status'] == 'earned'
                                ? p.good
                                : p.textMuted,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],

          // ── Endurance VDOT, Shape & Heat-Adjusted Paces (Phase 3A) ─────
          if (c.pmcSnapshot != null) ...[
            ZenSectionHeader(
              'Endurance & paces',
              subtitle: c.heatPaces?.dewPointC != null
                  ? '${c.label('VDOT', 'Pace level')} '
                      '${c.pmcSnapshot!.vdotCurrent?.toStringAsFixed(1) ?? '—'} · '
                      'heat +${c.heatPaces!.heatPenaltyPct.toStringAsFixed(1)}%'
                  : 'Calibrated from real runs',
            ),
            ZenCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ZenStat(
                          c.pmcSnapshot!.vdotCurrent?.toStringAsFixed(1) ?? '—',
                          c.label('VDOT', 'Pace level')),
                      const SizedBox(width: 18),
                      ZenStat(
                          c.pmcSnapshot!.hmShapePct != null
                              ? '${c.pmcSnapshot!.hmShapePct!.toStringAsFixed(0)}%'
                              : '—',
                          c.label('HM shape', 'Half readiness')),
                      const SizedBox(width: 18),
                      ZenStat(c.pmcSnapshot!.runTsb.toStringAsFixed(1),
                          c.label('TSB', 'Freshness')),
                      const Spacer(),
                      ZenStat(
                          c.pmcSnapshot!.monotony7d.toStringAsFixed(2),
                          c.label('monotony', 'variety')),
                    ],
                  ),
                  if (c.pmcSnapshot!.predictionsSec.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final e in const [
                          ('5k', '5K'),
                          ('10k', '10K'),
                          ('hm', 'HM'),
                        ])
                          if (c.pmcSnapshot!.predictionsSec[e.$1] != null)
                            ZenBadge(
                              '${e.$2} ${_dur(Duration(seconds: c.pmcSnapshot!.predictionsSec[e.$1]!))}',
                              color: p.accent,
                            ),
                      ],
                    ),
                  ],
                  if (c.pmcSnapshot!.tid30dPct.z1 != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      c.label('30-day intensity distribution (Seiler 3-zone)',
                          '30-day effort mix'),
                        style: AppType.label(p.textMuted, size: 11.5)),
                    const SizedBox(height: 6),
                    ZenTidBar(
                      z1Pct: c.pmcSnapshot!.tid30dPct.z1 ?? 0,
                      z2Pct: c.pmcSnapshot!.tid30dPct.z2 ?? 0,
                      z3Pct: c.pmcSnapshot!.tid30dPct.z3 ?? 0,
                    ),
                  ],
                  if (c.heatPaces != null && c.heatPaces!.zones.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text('Today\'s heat-adjusted pace zones',
                        style: AppType.label(p.textMuted, size: 11.5)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final z in const ['E', 'M', 'T', 'I'])
                          if (c.heatPaces!.zones[z] != null)
                            ZenBadge(
                              '$z · ${_fmtPaceBand(c.heatPaces!.zones[z]!.adjustedSecPerKm)}',
                              color: z == 'E'
                                  ? p.good
                                  : z == 'T' || z == 'I'
                                      ? p.highlight
                                      : p.accent,
                            ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],

          // ── Strava History, PRs & Gear ─────────────────────────────────

          // ── Run plans ──────────────────────────────────────────────────
          ZenSectionHeader(
            'Run plans',
            subtitle: 'Outdoor interval templates',
            trailing: ZenActionPill(
              icon: Icons.add_rounded,
              label: 'Plan run',
              onPressed: _openRunMaker,
            ),
          ),
          if (c.savedRunPlans.isEmpty && c.savedRunSchedules.isEmpty)
            ZenCard(
              child: Text(
                'No run plan yet. Build one and it syncs to your band as a schedule.',
                style: AppType.body(p.textMuted, size: 13),
              ),
            )
          else
            ZenGroup(
              children: [
                for (final plan in c.savedRunPlans.take(3))
                  ZenRow(
                    icon: Icons.route_rounded,
                    title: '${plan['name']}',
                    subtitle:
                        '${plan['warmupMin']}m warm · '
                        '${plan['intervals']}×(${plan['workMin']}m/${plan['restMin']}m) · '
                        '${plan['cooldownMin']}m cool',
                    trailing: ZenBadge('Z${plan['targetZone']}'),
                  ),
                for (final s in c.savedRunSchedules.take(3))
                  ZenRow(
                    icon: Icons.alarm_rounded,
                    title: '${s['name']}',
                    subtitle: 'Scheduled reminder',
                    trailing: Text(
                      '${s['hour'].toString().padLeft(2, '0')}:'
                      '${s['minute'].toString().padLeft(2, '0')}',
                      style: AppType.numeric(p.textPrimary, size: 14, weight: 680),
                    ),
                  ),
              ],
            ),

          // ── Recent activity ────────────────────────────────────────────
          ZenSectionHeader(
            'Recent activity',
            subtitle: c.newWorkoutNotice ??
                (totalCount == 0 ? null : '$totalCount sessions'),
            trailing: Row(
              children: [
                if (c.hiddenWorkouts.isNotEmpty)
                  IconButton(
                    tooltip: 'Restore ${c.hiddenWorkouts.length} hidden',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.undo_rounded, size: 19, color: p.textMuted),
                    onPressed: () => c.unhideAllWorkouts(),
                  ),
                IconButton(
                  tooltip: 'Refresh',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.refresh_rounded, size: 19, color: p.textMuted),
                  onPressed: c.isLoadingWorkouts
                      ? null
                      : () =>
                          connected ? c.loadWorkouts() : c.refreshFromServer(),
                ),
              ],
            ),
          ),

          if (!c.isLoadingWorkouts && totalCount == 0)
            const ZenEmpty(
              icon: Icons.directions_run,
              title: 'No workouts yet',
              message: 'Go for a run, then pull down to sync your band.',
            ),

          for (final w in c.workoutSummaries)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Dismissible(
                key: ValueKey('w${w.number}'),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => _confirmHide(w),
                onDismissed: (_) => c.hideWorkout(w.number),
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 22),
                  decoration: BoxDecoration(
                    color: p.highlight.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Icon(Icons.visibility_off_outlined, color: p.highlight),
                ),
                child: ZenCard(
                  padding: EdgeInsets.zero,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => RunDetailScreen(
                          controller: c,
                          canonicalId: 'band_${w.startTime}',
                          title: w.typeName,
                          subtitle: '${_dateLabel(w.startTime)} · ${_km(w.distance)}',
                          bandNumber: w.number,
                          distanceM: w.distance?.toDouble(),
                          movingS: w.durationValue.inSeconds,
                        ),
                      )),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: p.accent.withValues(alpha: p.isDark ? 0.20 : 0.10),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(_sportIcon(w.type), size: 20, color: p.accent),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      w.typeName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.rowTitle(p.textPrimary),
                                    ),
                                  ),
                                  if (c.workoutTracks[w.number]?.isNotEmpty ??
                                      false) ...[
                                    const SizedBox(width: 6),
                                    Icon(Icons.route_rounded,
                                        size: 14, color: p.textMuted),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${_dateLabel(w.startTime)} · ${_km(w.distance)}'
                                '${(w.distance ?? 0) >= 500 ? ' · ${_pace(w)}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.caption(p.textMuted, size: 11.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _dur(w.durationValue),
                              style: AppType.numeric(p.textPrimary,
                                  size: 14, weight: 680),
                            ),
                            // Legacy band rows stored the run's MIN HR in
                            // avgHeartRate; only show a value once the summary
                            // carries a real min (post-fix payloads do).
                            if (w.avgHeartRate != null &&
                                w.minHeartRate != null) ...[
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.favorite_rounded,
                                      size: 10, color: p.textMuted),
                                  const SizedBox(width: 3),
                                  Text(
                                    '${w.avgHeartRate}',
                                    style: AppType.numeric(p.textMuted,
                                        size: 11.5, weight: 600),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

        ],
      ),
    );
  }

  // ignore: unused_element
  IconData _stravaIcon(String sport) {
    final s = sport.toLowerCase();
    if (s.contains('run')) return Icons.directions_run;
    if (s.contains('walk') || s.contains('hike')) return Icons.directions_walk;
    if (s.contains('ride') || s.contains('bike') || s.contains('cycl')) {
      return Icons.directions_bike;
    }
    if (s.contains('swim')) return Icons.pool;
    return Icons.fitness_center;
  }

  String _stravaPace(StravaActivity a) {
    if (a.distanceM < 200 || a.movingSec <= 0) return '—';
    final secPerKm = (a.movingSec / (a.distanceM / 1000)).round();
    final m = secPerKm ~/ 60;
    final s = secPerKm % 60;
    return "$m'${s.toString().padLeft(2, '0')}\"/km";
  }

  String _fmtPaceBand(List<int> band) {
    if (band.length < 2) return '—';
    String f(int s) => "${s ~/ 60}'${(s % 60).toString().padLeft(2, '0')}\"";
    return '${f(band[0])}–${f(band[1])}';
  }

  String _fmtPaceSec(double? secPerKm) {
    if (secPerKm == null || secPerKm <= 0) return '—';
    final s = secPerKm.round();
    return "${s ~/ 60}'${(s % 60).toString().padLeft(2, '0')}\"/km";
  }

  // ignore: unused_element
  List<Widget> _buildMonthGroupedStrava(
    BuildContext context,
    AppPalette p,
    List<StravaActivity> items,
  ) {
    if (items.isEmpty) return const [];
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    final grouped = <String, List<StravaActivity>>{};
    for (final a in items) {
      final dt = a.startEpochSec > 0
          ? DateTime.fromMillisecondsSinceEpoch(a.startEpochSec * 1000)
          : DateTime.now();
      final key = '${monthNames[dt.month - 1]} ${dt.year}';
      grouped.putIfAbsent(key, () => []).add(a);
    }

    final widgets = <Widget>[];
    grouped.forEach((monthLabel, list) {
      final monthKm =
          list.fold<double>(0, (s, a) => s + a.distanceM) / 1000.0;
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: Row(
            children: [
              Text(
                monthLabel,
                style: AppType.label(p.textSecondary, size: 12),
              ),
              const Spacer(),
              Text(
                '${monthKm.toStringAsFixed(1)} km · ${list.length}',
                style: AppType.numeric(p.textMuted, size: 11.5, weight: 600),
              ),
            ],
          ),
        ),
      );
      widgets.add(
        ZenCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 66,
                    color: p.isDark ? const Color(0x0DFFFFFF) : p.cardBorder,
                  ),
                _buildStravaRow(p, list[i]),
              ],
            ],
          ),
        ),
      );
    });
    return widgets;
  }

  // ignore: unused_element
  Widget _buildStravaRow(AppPalette p, StravaActivity a) {
    final isWalk = a.sportType.toLowerCase().contains('walk');
    final km = a.distanceM / 1000.0;
    final isMilestone = !isWalk && km >= 15.0;
    final iconColor = isWalk ? Brand.restZone : p.accent;
    final pace = _stravaPace(a);
    // Under 440dp the icon, pace and duration leave roughly 150dp for the
    // title, which truncated "4.50 km · Outdoor run". Tighten icon and gaps.
    final narrow = MediaQuery.sizeOf(context).width < 440;
    final iconSize = narrow ? 32.0 : 38.0;
    final gap = narrow ? 8.0 : 12.0;

    return InkWell(
      key: ValueKey('s_${a.id}'),
      onTap: () => _showStravaDetail(a),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isMilestone)
              Container(
                width: 3.5,
                color: Brand.goldDark,
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    isMilestone ? (narrow ? 9.5 : 12.5) : (narrow ? 12 : 16),
                    13,
                    narrow ? 12 : 16,
                    13),
                child: Row(
                  children: [
                    Container(
                      width: iconSize,
                      height: iconSize,
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: p.isDark ? 0.16 : 0.11),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(_stravaIcon(a.sportType),
                          size: narrow ? 17 : 19, color: iconColor),
                    ),
                    SizedBox(width: gap),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${_km(a.distanceM.round())} · ${a.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.rowTitle(p.textPrimary)
                                      .copyWith(fontSize: narrow ? 13.5 : null),
                                ),
                              ),
                              if (isMilestone) ...[
                                const SizedBox(width: 6),
                                ZenBadge(
                                  km >= 20.5 ? 'HM' : 'Long run',
                                  color: Brand.goldDark,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            a.startEpochSec > 0
                                ? _dateLabel(a.startEpochSec)
                                : a.sportType,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.caption(p.textMuted, size: 11.5),
                          ),
                        ],
                      ),
                    ),
                    if (pace != '—') ...[
                      SizedBox(width: narrow ? 4 : 10),
                      Text(
                        pace,
                        style: AppType.numeric(p.textSecondary,
                            size: narrow ? 12 : 13, weight: 640),
                      ),
                    ],
                    SizedBox(width: narrow ? 4 : 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _dur(Duration(seconds: a.movingSec)),
                          style: AppType.numeric(p.textPrimary,
                              size: narrow ? 12.5 : 13.5, weight: 700),
                        ),
                        if (a.avgHr != null) ...[
                          const SizedBox(height: 3),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.favorite_rounded,
                                  size: 10, color: Brand.coralDark),
                              const SizedBox(width: 3),
                              Text(
                                '${a.avgHr!.round()}',
                                style: AppType.numeric(p.textMuted,
                                    size: 11, weight: 600),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showStravaDetail(StravaActivity a) async {
    final p = context.palette;
    final detailFuture = c.fetchStravaActivityDetail(a.id);
    final scienceFuture = c.fetchRunDeepDive(a.id);
    await showBlurredSheet<void>(
      context,
      title: a.name,
      builder: (_) => FutureBuilder<(StravaActivityDetail?, RunDeepDive?)>(
        future: Future.wait([detailFuture, scienceFuture])
            .then((v) => (v[0] as StravaActivityDetail?, v[1] as RunDeepDive?)),
        builder: (ctx, snap) {
          final det = snap.data?.$1;
          final sci = snap.data?.$2;
          final gear = c.stravaStats?.gear
              .where((g) => g.id == a.gearId)
              .firstOrNull;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${a.sportType} · Strava #${a.id}'
                '${a.calories != null && a.calories! > 0 ? ' · ${a.calories!.round()} kcal' : ''}',
                style: AppType.caption(p.textMuted, size: 12),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                      child: ZenStat(_km(a.distanceM.round()), 'distance')),
                  Expanded(
                      child:
                          ZenStat(_dur(Duration(seconds: a.movingSec)), 'moving')),
                  Expanded(child: ZenStat(_stravaPace(a), 'pace')),
                  Expanded(
                    child: ZenStat(
                      sci?.avgGapSecPerKm != null
                          ? _fmtPaceSec(sci!.avgGapSecPerKm)
                          : '—',
                      'GAP',
                    ),
                  ),
                ],
              ),
              if (sci != null && sci.trackPoints.length >= 2) ...[
                const SizedBox(height: 14),
                ZenRouteMapReplay(trackPoints: sci.trackPoints),
              ],
              if (sci != null && sci.scrubPoints.length >= 2) ...[
                const SizedBox(height: 14),
                ZenRunMultiChart(points: sci.scrubPoints),
              ],
              if (sci != null) ...[
                const SizedBox(height: 14),
                Builder(builder: (_) {
                  final hasHr = a.avgHr != null ||
                      sci.scrubPoints.any((pt) => pt.hrBpm != null);
                  final trimpText =
                      (hasHr && sci.trimp != null && sci.trimp! > 0)
                          ? sci.trimp!.toStringAsFixed(0)
                          : '—';
                  return Row(
                    children: [
                      Expanded(
                        child: ZenStat(
                          a.elevationGainM > 0
                              ? '${a.elevationGainM.round()} m'
                              : '—',
                          'elev gain',
                        ),
                      ),
                      Expanded(child: ZenStat(trimpText, c.label('TRIMP', 'Effort score'))),
                      Expanded(
                        child: ZenStat(
                          sci.efGap != null
                              ? sci.efGap!.toStringAsFixed(2)
                              : '—',
                          'EF',
                        ),
                      ),
                      Expanded(
                        child: ZenStat(
                          sci.decouplingPct != null
                              ? '${sci.decouplingPct!.toStringAsFixed(1)}%'
                              : '—',
                          'decoupling',
                        ),
                      ),
                    ],
                  );
                }),
                if (sci.cadenceLockPct > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Cadence-lock suspect: ${sci.cadenceLockPct.toStringAsFixed(0)}%',
                    style: AppType.caption(p.chartWarn, size: 11.5),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.accent,
                            side: BorderSide(color: p.accent, width: 1.4),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _openAnnotationDrawer(
                                sci.canonicalId, sci.annotation);
                          },
                          icon: const Icon(Icons.edit_note_rounded, size: 18),
                          label: Text(
                            sci.annotation != null
                                ? 'Edit RPE & shoe'
                                : 'Log RPE, shoe & fueling',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 48,
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.fill,
                          foregroundColor: p.textPrimary,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openShareSticker(a, sci);
                        },
                        icon: const Icon(Icons.ios_share_rounded, size: 17),
                        label: const Text('Share'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 48,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.fill,
                          foregroundColor: p.textPrimary,
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        onPressed: () async {
                          final ok = await c.exportWorkoutFit(sci.canonicalId);
                          if (!ctx.mounted) return;
                          if (!ok) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                  content: Text('Could not export .fit file')),
                            );
                          }
                        },
                        child: const Text('.fit'),
                      ),
                    ),
                  ],
                ),
              ],
              if (a.avgHr != null || a.maxHr != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    if (a.avgHr != null)
                      ZenStat('${a.avgHr!.round()} bpm', 'avg HR'),
                    if (a.maxHr != null)
                      ZenStat('${a.maxHr!.round()} bpm', 'max HR'),
                  ],
                ),
              ],
              if (gear != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Gear: ${gear.name} (${(gear.distanceM / 1000).toStringAsFixed(1)} km)',
                  style: AppType.caption(p.textSecondary, size: 12),
                ),
              ],
              if (snap.connectionState == ConnectionState.waiting) ...[
                const SizedBox(height: 14),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (det != null && det.bestEfforts.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Best efforts',
                    style: AppType.label(p.textMuted, size: 11.5)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final e in det.bestEfforts.take(8))
                      ZenBadge(
                        '${e.name} · ${_dur(Duration(seconds: e.elapsedSec))}',
                        color: p.accent,
                      ),
                  ],
                ),
              ],
              if (det != null && det.laps.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Laps (${det.laps.length})',
                    style: AppType.label(p.textMuted, size: 11.5)),
                const SizedBox(height: 6),
                for (final l in det.laps.take(8))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Text(
                          '${l['name'] ?? 'Lap'}',
                          style: AppType.caption(p.textPrimary, size: 12),
                        ),
                        const Spacer(),
                        Text(
                          '${(((l['distance'] as num?)?.toDouble() ?? 0) / 1000).toStringAsFixed(2)} km · '
                          '${_dur(Duration(seconds: (l['moving_time'] as num?)?.toInt() ?? 0))}',
                          style: AppType.numeric(p.textSecondary,
                              size: 12, weight: 600),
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

  Future<void> _openAnnotationDrawer(
    String canonicalId,
    Map<String, dynamic>? existing,
  ) async {
    String category = existing?['category']?.toString() ?? 'easy';
    String? plannedZone = existing?['planned_zone']?.toString();
    String? shoeId = existing?['shoe_id']?.toString();
    double rpe = ((existing?['rpe'] as num?)?.toDouble() ?? 5).clamp(1, 10);
    double? soreness = (existing?['soreness'] as num?)?.toDouble();
    String? painSite = existing?['pain_site']?.toString();
    final fuel = (existing?['fueling'] as Map?)?.cast<String, dynamic>();
    final carbsCtrl =
        TextEditingController(text: '${fuel?['carbs_g'] ?? ''}');
    final fluidCtrl =
        TextEditingController(text: '${fuel?['fluid_ml'] ?? ''}');
    final notesCtrl =
        TextEditingController(text: existing?['notes']?.toString() ?? '');
    final p = context.palette;

    final action = await showBlurredSheet<String>(
      context,
      title: 'Post-run log',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Theme(
          data: Theme.of(ctx).copyWith(
            sliderTheme: SliderTheme.of(ctx).copyWith(
              activeTrackColor: p.accent,
              inactiveTrackColor: p.fill,
              thumbColor: p.accent,
              overlayColor: p.accent.withValues(alpha: 0.18),
              valueIndicatorColor: p.accent,
              valueIndicatorTextStyle: TextStyle(
                color: p.onCta,
                fontWeight: FontWeight.w700,
              ),
              trackHeight: 4,
            ),
            chipTheme: ChipTheme.of(ctx).copyWith(
              backgroundColor: p.fill,
              selectedColor: p.accent.withValues(alpha: 0.18),
              checkmarkColor: p.accent,
              labelStyle: TextStyle(color: p.textSecondary, fontSize: 12.5),
              secondaryLabelStyle: TextStyle(
                color: p.accent,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: p.cardBorder),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
            Text('Category', style: AppType.label(p.textMuted, size: 11.5)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final cat in const [
                  'easy',
                  'long_run',
                  'tempo',
                  'intervals',
                  'race',
                  'strength',
                ])
                  ChoiceChip(
                    label: Text(cat.replaceAll('_', ' ')),
                    selected: category == cat,
                    onSelected: (_) => setLocal(() => category = cat),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Planned VDOT zone',
                style: AppType.label(p.textMuted, size: 11.5)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final z in const ['E', 'M', 'T', 'I', 'R'])
                  ChoiceChip(
                    label: Text(z),
                    selected: plannedZone == z,
                    onSelected: (sel) =>
                        setLocal(() => plannedZone = sel ? z : null),
                  ),
              ],
            ),
            if (c.shoes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Shoe', style: AppType.label(p.textMuted, size: 11.5)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in c.shoes)
                    ChoiceChip(
                      label: Text(s.name),
                      selected: shoeId == s.shoeId,
                      onSelected: (sel) =>
                          setLocal(() => shoeId = sel ? s.shoeId : null),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Text('RPE (Session effort)',
                    style: AppType.label(p.textMuted, size: 11.5)),
                const Spacer(),
                Text('${rpe.round()} / 10',
                    style: AppType.numeric(p.textPrimary,
                        size: 13, weight: 700)),
              ],
            ),
            Slider(
              value: rpe,
              min: 1,
              max: 10,
              divisions: 9,
              label: '${rpe.round()}',
              onChanged: (v) {
                if (v.round() != rpe.round()) {
                  HapticFeedback.selectionClick();
                }
                setLocal(() => rpe = v);
              },
            ),
            Row(
              children: [
                Text('Soreness (optional)',
                    style: AppType.label(p.textMuted, size: 11.5)),
                const Spacer(),
                Text(
                    soreness == null ? 'not set' : '${soreness!.round()} / 5',
                    style: AppType.numeric(p.textPrimary,
                        size: 13, weight: 700)),
              ],
            ),
            Slider(
              value: soreness ?? 1,
              min: 1,
              max: 5,
              divisions: 4,
              label: soreness == null ? 'not set' : '${soreness!.round()}',
              onChanged: (v) {
                if (soreness == null || v.round() != soreness!.round()) {
                  HapticFeedback.selectionClick();
                }
                setLocal(() => soreness = v);
              },
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final site in const [
                  'none',
                  'knee',
                  'shin',
                  'achilles',
                  'plantar',
                  'hip',
                  'calf',
                  'other',
                ])
                  ChoiceChip(
                    label: Text(site),
                    selected: (painSite ?? 'none') == site,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setLocal(
                        () => painSite = site == 'none' ? null : site),
                  ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: carbsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Carbs (g)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: fluidCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Fluid (ml)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(labelText: 'Notes'),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop('cancel'),
                  child: Text('Cancel',
                      style: TextStyle(color: p.textSecondary)),
                ),
                const SizedBox(width: 6),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.fill,
                    foregroundColor: p.textPrimary,
                  ),
                  onPressed: () => Navigator.of(ctx).pop('save'),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
        ),
      ),
    );
    if (action == 'save') {
      final carbs = int.tryParse(carbsCtrl.text.trim());
      final fluid = int.tryParse(fluidCtrl.text.trim());
      final ok = await c.saveWorkoutAnnotation({
        'canonical_id': canonicalId,
        'category': category,
        'planned_zone': plannedZone,
        'is_race_effort': category == 'race',
        if (shoeId != null) 'shoe_id': shoeId,
        'rpe': rpe.round(),
        if (soreness != null) 'soreness': soreness!.round(),
        if (painSite != null) 'pain_site': painSite,
        if (carbs != null || fluid != null)
          'fueling': {
            if (carbs != null) 'carbs_g': carbs,
            if (fluid != null) 'fluid_ml': fluid,
          },
        'notes': notesCtrl.text.trim(),
      });
      var msg = ok ? 'Run log saved & recomputed' : 'Save failed';
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    }
    carbsCtrl.dispose();
    fluidCtrl.dispose();
    notesCtrl.dispose();
  }

  void _openRecordRun(RecordEffort r) {
    final match = c.stravaActivities
        .where((a) => a.id == r.stravaId || 'strava:${a.id}' == r.canonicalId)
        .firstOrNull;
    if (match != null) {
      _showStravaDetail(match);
      return;
    }
    _showStravaDetail(StravaActivity(
      id: r.stravaId ?? r.canonicalId,
      name: r.title,
      sportType: 'Run',
      distanceM: r.distanceM.toDouble(),
      movingSec: r.elapsedSec,
      elapsedSec: r.elapsedSec,
      avgHr: r.avgHrBpm,
    ));
  }

  Future<void> _openShareSticker(StravaActivity a, RunDeepDive sci) async {
    final key = GlobalKey();
    final p = context.palette;
    final streak = c.overview?.allSportStreakWeeks ?? 0;
    String bgMode = 'transparent'; // 'transparent' | 'dark' | 'light'
    bool hideEnds = true;

    await showBlurredSheet<void>(
      context,
      title: 'Social post studio',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLight = bgMode == 'light';
          final fg = isLight ? const Color(0xFF101828) : Colors.white;
          final fgMuted = isLight ? const Color(0xFF475467) : Colors.white70;
          final cardBg = bgMode == 'transparent'
              ? Colors.transparent
              : bgMode == 'light'
                  ? const Color(0xFFF8FAFC)
                  : const Color(0xFF0E131E);
          final pts = trimRouteEndpoints(sci.trackPoints, hideEndpoints: hideEnds);

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Style presets + privacy toggle
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in const [
                    ('transparent', 'Transparent'),
                    ('dark', 'Clean Dark'),
                    ('light', 'Clean Light'),
                  ])
                    ChoiceChip(
                      label: Text(m.$2),
                      selected: bgMode == m.$1,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setLocal(() => bgMode = m.$1),
                    ),
                  FilterChip(
                    label: const Text('Hide 200m ends'),
                    selected: hideEnds,
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setLocal(() => hideEnds = v),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Preview frame (checker/dim backdrop shows transparency)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: Colors.black.withValues(alpha: 0.35),
                ),
                child: RepaintBoundary(
                  key: key,
                  child: Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: bgMode == 'transparent'
                          ? null
                          : BorderRadius.circular(20),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (pts.length >= 2) ...[
                          SizedBox(
                            height: 120,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: RouteSilhouettePainter(
                                points: pts,
                                lineColor: p.accent,
                                dotColor: p.highlight,
                                strokeWidth: 3.4,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          a.name.toUpperCase(),
                          style: AppType.label(fgMuted, size: 11),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _km(a.distanceM.round()),
                          style: AppType.numeric(fg, size: 38, weight: 800),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 14,
                          runSpacing: 4,
                          children: [
                            Text(
                              'GAP ${_fmtPaceSec(sci.avgGapSecPerKm ?? (a.distanceM > 0 ? a.movingSec / (a.distanceM / 1000) : null))}',
                              style: AppType.numeric(fg, size: 13.5, weight: 650),
                            ),
                            Text(
                              _dur(Duration(seconds: a.movingSec)),
                              style: AppType.numeric(fgMuted,
                                  size: 13.5, weight: 650),
                            ),
                            if (a.avgHr != null)
                              Text(
                                '${a.avgHr!.round()} bpm',
                                style: AppType.numeric(fgMuted,
                                    size: 13.5, weight: 650),
                              ),
                            if (streak > 0)
                              Text(
                                '${streak}w streak',
                                style: AppType.label(p.highlight, size: 12),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Close'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        final boundary = key.currentContext?.findRenderObject()
                            as RenderRepaintBoundary?;
                        if (boundary == null) return;
                        final img = await boundary.toImage(pixelRatio: 3.0);
        final bd = await img.toByteData(
                            format: ui.ImageByteFormat.png);
                        img.dispose();
                        if (bd == null) return;
                        final pngBytes = bd.buffer.asUint8List();
                        await _shareChannel.invokeMethod('shareImage', {
                          'bytes': pngBytes,
                          'fileName': 'huaband-${a.id}.png',
                        });
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Share failed: $e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.ios_share_rounded, size: 17),
                    label: const Text('Share 3x PNG'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  String _phaseLabel(String phase) => switch (phase) {
        'race_week' => 'Race week',
        'taper' => 'Taper',
        'peak' => 'Peak',
        'build' => 'Build',
        'base' => 'Base',
        'recovery' => 'Recovery',
        'detraining' => 'Detraining',
        _ => 'Maintenance',
      };

  Future<bool> _confirmHide(WorkoutSummary w) async {
    final result = await showBlurredDialog<bool>(
      context,
      title: 'Remove from app?',
      builder: (ctx) {
        final p = ctx.palette;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${w.typeName} will be hidden in this app. It stays on the band '
              'and can be restored at any time.',
              style: AppType.body(p.textSecondary, size: 13.5),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  // ignore: unused_element
  void _showDetail(WorkoutSummary w) {
    // Band workouts resolve to band_<startTime> on the server. Reusing the same
    // deep dive the Strava rows render is what gives a band-synced run its map,
    // GAP, HR and cadence scrub instead of a bare squiggle.
    final scienceFuture = c.fetchRunDeepDive('band_${w.startTime}');
    showBlurredSheet<void>(
      context,
      title: w.typeName,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final p = ctx.palette;
          final track = c.workoutTracks[w.number] ?? const <TrackPoint>[];
          return FutureBuilder<RunDeepDive?>(
            future: scienceFuture,
            builder: (ctx, snap) {
              final sci = snap.data;
              return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _dateLabel(w.startTime),
                style: AppType.caption(p.textMuted, size: 12),
              ),
              const SizedBox(height: 14),
              if (sci != null) ...[
                Row(
                  children: [
                    Expanded(child: ZenStat(_km(w.distance), 'distance')),
                    Expanded(
                        child: ZenStat(
                            _dur(Duration(
                                seconds: (w.duration ?? w.totalTime ?? 0))),
                            'moving')),
                    Expanded(child: ZenStat(_pace(w), 'pace')),
                    Expanded(
                      child: ZenStat(
                        sci.avgGapSecPerKm != null
                            ? _fmtPaceSec(sci.avgGapSecPerKm)
                            : '—',
                        'GAP',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              if (sci != null && sci.trackPoints.length >= 2)
                ZenRouteMapReplay(trackPoints: sci.trackPoints)
              else if (track.length >= 2) ...[
                Container(
                  height: 140,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: p.fill,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.all(14),
                  child: CustomPaint(
                    painter: _TrackPainter(track, p.accent, p.good, p.highlight),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (sci != null && sci.scrubPoints.length >= 2) ...[
                const SizedBox(height: 16),
                ZenRunMultiChart(points: sci.scrubPoints),
              ],
              if (sci != null) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ZenStat(
                        (sci.elevGainM ?? 0) > 0
                            ? '${sci.elevGainM!.round()} m'
                            : '—',
                        'elev gain',
                      ),
                    ),
                    Expanded(
                      child: ZenStat(
                        sci.trimp != null && sci.trimp! > 0
                            ? sci.trimp!.toStringAsFixed(0)
                            : '—',
                        'TRIMP',
                      ),
                    ),
                    Expanded(
                      child: ZenStat(
                        sci.efGap != null ? sci.efGap!.toStringAsFixed(2) : '—',
                        'EF',
                      ),
                    ),
                    Expanded(
                      child: ZenStat(
                        sci.decouplingPct != null
                            ? '${sci.decouplingPct!.toStringAsFixed(1)}%'
                            : '—',
                        'decoupling',
                      ),
                    ),
                  ],
                ),
              ],
              Wrap(
                spacing: 18,
                runSpacing: 14,
                children: [
                  _tile('Duration', _dur(w.durationValue)),
                  _tile('Distance', _km(w.distance)),
                  _tile('Avg pace', _pace(w)),
                  _tile('Calories', w.calories != null ? '${w.calories} kcal' : '—'),
                  _tile('Avg HR',
                      (sci?.avgHrBpm ?? w.avgHeartRate) != null
                          ? '${(sci?.avgHrBpm ?? w.avgHeartRate)!.round()} bpm'
                          : '—'),
                  _tile('Max HR',
                      (sci?.maxHrBpm ?? w.maxHeartRate) != null
                          ? '${(sci?.maxHrBpm ?? w.maxHeartRate)!.round()} bpm'
                          : '—'),
                  _tile('Steps', w.stepCount?.toString() ?? '—'),
                  _tile('Elevation +',
                      w.elevationGain != null ? '${w.elevationGain} m' : '—'),
                  _tile('Load', w.workoutLoad?.toString() ?? '—'),
                  _tile('Recovery',
                      w.recoveryTime != null
                          ? '${(w.recoveryTime! / 60).round()} h'
                          : '—'),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.route_rounded, size: 18),
                      label: Text(
                        track.isEmpty ? 'Fetch GPS track' : '${track.length} pts',
                      ),
                      onPressed: () async {
                        final refs = c.workoutRefs
                            .where((r) => r.number == w.number);
                        final ref = refs.isNotEmpty
                            ? refs.first
                            : WorkoutRef(
                                number: w.number,
                                dataCount: 0,
                                paceCount: 0,
                                trajectoriesData: 1,
                              );
                        final pts = await c.fetchWorkoutTrack(ref);
                        setSheetState(() {});
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(pts.isEmpty
                                ? 'No GPS track found on band for #${w.number}'
                                : 'Loaded ${pts.length} GPS points'),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Export GPX'),
                      onPressed: track.isEmpty
                          ? null
                          : () async {
                              final gpx = buildGpx(
                                name: '${w.typeName} ${_dateLabel(w.startTime)}',
                                type: w.typeName,
                                points: track,
                              );
                              String? savedPath;
                              try {
                                final dir = Directory(
                                    '/storage/emulated/0/Download/HuaBand');
                                if (!await dir.exists()) {
                                  await dir.create(recursive: true);
                                }
                                final file =
                                    File('${dir.path}/workout-${w.number}.gpx');
                                await file.writeAsString(gpx);
                                savedPath = file.path;
                              } catch (_) {
                                await Clipboard.setData(
                                    ClipboardData(text: gpx));
                              }
                              if (!mounted) return;
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(savedPath != null
                                      ? 'Saved $savedPath'
                                      : 'GPX copied to clipboard (${track.length} pts)'),
                                ),
                              );
                            },
                    ),
                  ),
                ],
              ),
              if (sci?.form != null && !sci!.form!.isEmpty) ...[
                const SizedBox(height: 14),
                _formCard(ctx, sci.form!),
              ],
              if (sci?.efficiency != null && !sci!.efficiency!.isEmpty) ...[
                const SizedBox(height: 14),
                _efficiencyCard(ctx, sci.efficiency!),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                      label: const Text('Upload to Strava'),
                      onPressed: () async {
                        final canon = 'band_${w.startTime}';
                        final fit = await c.prepareWorkoutFit(canon);
                        if (!mounted) return;
                        if (fit == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content:
                                    Text('Server .fit unavailable for this run')),
                          );
                          return;
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => StravaWebUploadScreen(
                            fitPath: fit.path,
                            fileName: fit.uri.pathSegments.last,
                          ),
                        ));
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('Export .fit'),
                      onPressed: () async {
                        final ok =
                            await c.exportWorkoutFit('band_${w.startTime}');
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(ok
                                  ? 'Share sheet opened'
                                  : 'Could not build .fit')),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          );
            },
          );
        },
      ),
    );
  }

  /// Running dynamics with the cited reference window (peer-reviewed ranges).
  Widget _formCard(BuildContext ctx, RunningForm f) {
    final p = ctx.palette;
    final rows = <(String, FormStat?, String)>[
      ('Cadence', f.cadence, 'spm'),
      ('Stride', f.strideLength, 'm'),
      ('Contact', f.groundContact, 'ms'),
      ('Vert osc', f.verticalOscillation, 'mm'),
    ];
    return ZenCard(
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
              for (final (label, stat, unit) in rows)
                if (stat != null)
                  SizedBox(
                    width: 78,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label,
                            style: AppType.caption(p.textMuted, size: 11)),
                        const SizedBox(height: 2),
                        Text(
                          '${stat.avg.toStringAsFixed(stat.avg < 10 ? 2 : 0)} $unit',
                          style: AppType.numeric(p.textPrimary,
                              size: 14, weight: 680),
                        ),
                        if (stat.inRange != null &&
                            label != 'Stride' &&
                            label != 'Cadence'
                            && label != 'Contact')
                          Text(
                            stat.inRange! ? 'in range' : 'outside range',
                            style: AppType.caption(
                              stat.inRange! ? p.good : p.chartWarn,
                              size: 9.5,
                            ),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
          if ((f.forePct ?? 0) + (f.midPct ?? 0) + (f.backPct ?? 0) > 0) ...[
            const SizedBox(height: 10),
            Text(
              'Landing  fore ${f.forePct?.round() ?? 0}% · '
              'mid ${f.midPct?.round() ?? 0}% · '
              'back ${f.backPct?.round() ?? 0}%',
              style: AppType.caption(p.textMuted, size: 11),
            ),
          ],
        ],
      ),
    );
  }

  /// Oxygen usage & efficiency (Daniels VO2 at pace, Friel efficiency factor).
  Widget _efficiencyCard(BuildContext ctx, RunningEfficiency e) {
    final p = ctx.palette;
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Oxygen usage & efficiency',
              style: AppType.cardTitle(p.textPrimary)),
          const SizedBox(height: 4),
          Text('Model estimates from pace and HR, not measured spirometry.',
              style: AppType.caption(p.textMuted, size: 10.5)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ZenStat(
                  e.vo2AtPace != null
                      ? e.vo2AtPace!.toStringAsFixed(1)
                      : '—',
                  'VO2 at pace',
                ),
              ),
              Expanded(
                child: ZenStat(
                  e.pctVo2maxUsed != null
                      ? '${e.pctVo2maxUsed!.toStringAsFixed(0)}%'
                      : '—',
                  '%VO2max used',
                ),
              ),
              Expanded(
                child: ZenStat(
                  e.efficiencyFactor != null
                      ? e.efficiencyFactor!.toStringAsFixed(1)
                      : '—',
                  'EF',
                ),
              ),
              Expanded(
                child: ZenStat(
                  e.cardiacDriftPct != null
                      ? '${e.cardiacDriftPct!.toStringAsFixed(1)}%'
                      : '—',
                  'drift',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Period keys available in the current overview (newest first).
  List<String> _periodKeys(OverviewSnapshot ov, String granularity) {
    final keys = <String>{};
    for (final b in ov.weeklyBars) {
      final start = (b['week_start'] ?? b['start'] ?? '').toString();
      if (start.isEmpty) continue;
      keys.add(granularity == 'year'
          ? start.substring(0, 4)
          : granularity == 'month'
              ? start.substring(0, 7)
              : start);
    }
    final list = keys.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  /// Effective (from, to) for the chart: the picked window, else the newest 8.
  (String, String) _effectiveWindow(OverviewSnapshot ov) {
    final keys = _periodKeys(ov, c.overviewGranularity);
    if (keys.isEmpty) return ('', '');
    final to = keys.contains(c.overviewTo) ? c.overviewTo : keys.first;
    final from = keys.contains(c.overviewFrom)
        ? c.overviewFrom
        : keys[(keys.length - 1).clamp(0, 7)];
    return (from, to);
  }

  List<Map<String, dynamic>> _barsInWindow(OverviewSnapshot ov) {
    final (from, to) = _effectiveWindow(ov);
    if (from.isEmpty) return ov.weeklyBars;
    final g = c.overviewGranularity;
    bool inWin(Map<String, dynamic> b) {
      final start = (b['week_start'] ?? b['start'] ?? '').toString();
      if (start.isEmpty) return false;
      final key = g == 'year'
          ? start.substring(0, 4)
          : g == 'month'
              ? start.substring(0, 7)
              : start;
      return key.compareTo(from) >= 0 && key.compareTo(to) <= 0;
    }

    return [for (final b in ov.weeklyBars) if (inWin(b)) b];
  }

  Widget _windowPicker(
    BuildContext context, {
    required String label,
    required String value,
    required List<String> keys,
    required ValueChanged<String> onPick,
  }) {
    final p = context.palette;
    return PopupMenuButton<String>(
      initialValue: keys.contains(value) ? value : null,
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final k in keys)
          PopupMenuItem<String>(value: k, child: Text(k)),
      ],
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: p.fill,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 4),
            Text(value,
                style: AppType.numeric(p.textPrimary, size: 12, weight: 700)),
            Icon(Icons.keyboard_arrow_down_rounded,
                size: 15, color: p.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _archiveRow(
      BuildContext context, AppPalette p, ServerWorkout w) {
    // Band workouts arrive as lowercase type names ("run"); match the
    // title-cased Strava labels instead of mixing cases in one list.
    final rawTitle = w.title.trim();
    final title = rawTitle.toLowerCase() == 'run' || rawTitle.isEmpty
        ? 'Outdoor run'
        : rawTitle[0].toUpperCase() + rawTitle.substring(1);
    final km = (w.distanceM / 1000).toStringAsFixed(2);
    final srcLabel = switch (w.source) {
      'band' => 'Band',
      'strava' => 'Strava',
      'both' => 'Band+Strava',
      _ => 'Run',
    };
    return InkWell(
      key: ValueKey(w.canonicalId),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => RunDetailScreen(
              controller: c,
              canonicalId: w.canonicalId,
              title: title,
              subtitle: '${w.date} · ${(w.distanceM / 1000).toStringAsFixed(2)} km',
              bandNumber: w.bandNumber,
              distanceM: w.distanceM.toDouble(),
              movingS: w.movingS,
            ),
          )),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: (w.source == 'band' ? p.accent : p.highlight)
                    .withValues(alpha: p.isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                w.sportFamily == 'ride'
                    ? Icons.directions_bike
                    : w.sportFamily == 'walk'
                        ? Icons.directions_walk
                        : Icons.directions_run,
                size: 18,
                color: w.source == 'band' ? p.accent : p.highlight,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.rowTitle(p.textPrimary)),
                  Text(
                    '${w.date} · $km km',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption(p.textMuted, size: 11.5),
                  ),
                ],
              ),
            ),
            Text(
              _dur(Duration(seconds: w.movingS)),
              style: AppType.numeric(p.textPrimary, size: 13.5, weight: 680),
            ),
            const SizedBox(width: 6),
            ZenBadge(
              srcLabel,
              color: w.source == 'band' ? p.accent : p.highlight,
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: p.textMuted),
          ],
        ),
      ),
    );
  }

  /// Deep dive for any canonical workout, from data hua-node already holds.
  // ignore: unused_element
  Future<void> _showServerWorkout(ServerWorkout w) async {
    final p = context.palette;
    final sciFuture = c.fetchRunDeepDive(w.canonicalId);
    await showBlurredSheet<void>(
      context,
      title: w.title,
      builder: (ctx) => FutureBuilder<RunDeepDive?>(
        future: sciFuture,
        builder: (ctx, snap) {
          final sci = snap.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${w.date} · ${(w.distanceM / 1000).toStringAsFixed(2)} km · '
                '${w.source == 'band' ? 'Band' : w.source == 'both' ? 'Band+Strava' : 'Strava history'}',
                style: AppType.caption(p.textMuted, size: 12),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: ZenStat('${(w.distanceM / 1000).toStringAsFixed(2)} km', 'distance')),
                  Expanded(child: ZenStat(_dur(Duration(seconds: w.movingS)), 'moving')),
                  Expanded(
                    child: ZenStat(
                      sci?.avgGapSecPerKm != null
                          ? _fmtPaceSec(sci!.avgGapSecPerKm)
                          : '—',
                      'GAP',
                    ),
                  ),
                  Expanded(
                    child: ZenStat(
                      sci?.avgHrBpm != null
                          ? '${sci!.avgHrBpm!.round()} bpm'
                          : (w.avgHrBpm != null ? '${w.avgHrBpm!.round()} bpm' : '—'),
                      'avg HR',
                    ),
                  ),
                ],
              ),
              if (sci != null && sci.trackPoints.length >= 2) ...[
                const SizedBox(height: 14),
                ZenRouteMapReplay(trackPoints: sci.trackPoints),
              ],
              if (sci != null && sci.scrubPoints.length >= 2) ...[
                const SizedBox(height: 14),
                ZenRunMultiChart(points: sci.scrubPoints),
              ],
              if (snap.connectionState == ConnectionState.waiting) ...[
                const SizedBox(height: 14),
                const LinearProgressIndicator(minHeight: 2),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tile(String k, String v) {
    final p = context.palette;
    return SizedBox(
      width: 92,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: AppType.caption(p.textMuted, size: 11)),
          const SizedBox(height: 3),
          Text(v, style: AppType.numeric(p.textPrimary, size: 14, weight: 650)),
        ],
      ),
    );
  }

  void _openRunMaker() {
    final nameCtrl = TextEditingController(text: 'Outdoor 5K');
    var warmup = 5;
    var intervals = 4;
    var work = 3;
    var rest = 2;
    var cooldown = 5;
    var targetZone = 3;
    var schedTime = const TimeOfDay(hour: 6, minute: 30);
    var repeatMask = 0x15; // Mon/Wed/Fri
    var alsoSchedule = true;
    const dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    showBlurredSheet<void>(
      context,
      title: 'Outdoor Run Maker',
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final p = ctx.palette;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ZenField(controller: nameCtrl, label: 'Workout name'),
              const SizedBox(height: 14),
              Text(
                'Warmup ${warmup}m · $intervals×(${work}m run / ${rest}m jog) · '
                'Cooldown ${cooldown}m',
                style: AppType.body(p.textMuted, size: 12.5),
              ),
              const SizedBox(height: 16),
              _sliderBlock(
                ctx,
                label: 'Intervals',
                badge: '$intervals×${work}m',
                child: Slider(
                  value: intervals.toDouble(),
                  min: 1,
                  max: 12,
                  divisions: 11,
                  label: '$intervals',
                  onChanged: (v) => setLocal(() => intervals = v.round()),
                ),
              ),
              _sliderBlock(
                ctx,
                label: 'Target HR zone',
                badge: 'Z$targetZone',
                child: Slider(
                  value: targetZone.toDouble(),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  label: 'Z$targetZone',
                  onChanged: (v) => setLocal(() => targetZone = v.round()),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                decoration: BoxDecoration(
                  color: p.fill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Schedule reminder on band',
                              style: AppType.rowTitle(p.textPrimary)),
                          const SizedBox(height: 2),
                          Text(
                            alsoSchedule
                                ? 'Reminds at ${schedTime.format(ctx)}'
                                : 'Plan only',
                            style: AppType.caption(p.textMuted, size: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: alsoSchedule,
                      onChanged: (v) => setLocal(() => alsoSchedule = v),
                    ),
                  ],
                ),
              ),
              if (alsoSchedule) ...[
                const SizedBox(height: 12),
                ZenTimePill(
                  label: 'Reminder',
                  time: schedTime,
                  onPicked: (t) => setLocal(() => schedTime = t),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: GestureDetector(
                            onTap: () => setLocal(() {
                              repeatMask = repeatMask & (1 << i) != 0
                                  ? repeatMask & ~(1 << i)
                                  : repeatMask | (1 << i);
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              height: 36,
                              decoration: BoxDecoration(
                                color: repeatMask & (1 << i) != 0
                                    ? p.cta
                                    : p.fill,
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Text(
                                  dayLetters[i],
                                  style: AppType.label(
                                    repeatMask & (1 << i) != 0
                                        ? Colors.white
                                        : p.textSecondary,
                                    size: 12.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim().isEmpty
                        ? 'Outdoor Run'
                        : nameCtrl.text.trim();
                    await c.createRunPlan({
                      'name': name,
                      'warmupMin': warmup,
                      'intervals': intervals,
                      'workMin': work,
                      'restMin': rest,
                      'cooldownMin': cooldown,
                      'targetZone': targetZone,
                    });
                    if (alsoSchedule) {
                      await c.createRunSchedule({
                        'name': name,
                        'hour': schedTime.hour,
                        'minute': schedTime.minute,
                        'repeat': repeatMask,
                        'enabled': true,
                      });
                    }
                    if (!mounted) return;
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(alsoSchedule
                            ? 'Saved "$name" & queued schedule for band sync'
                            : 'Saved "$name"'),
                      ),
                    );
                  },
                  child: const Text('Save & Schedule'),
                ),
              ),
              const SizedBox(height: 6),
            ],
          );
        },
      ),
    );
  }

  Widget _sliderBlock(
    BuildContext context, {
    required String label,
    required String badge,
    required Widget child,
  }) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: AppType.rowTitle(p.textPrimary)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: p.isDark ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: AppType.numeric(p.accent, size: 12.5, weight: 700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              inactiveTrackColor:
                  Brand.secondary.withValues(alpha: p.isDark ? 0.28 : 0.55),
              activeTrackColor: Brand.primary,
              thumbColor: Brand.primary,
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  final List<TrackPoint> points;
  final Color color;
  final Color startColor;
  final Color endColor;

  _TrackPainter(this.points, this.color, this.startColor, this.endColor);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    var minLat = points.first.latitude, maxLat = points.first.latitude;
    var minLon = points.first.longitude, maxLon = points.first.longitude;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }
    final dLat = (maxLat - minLat).abs() < 1e-6 ? 1e-6 : (maxLat - minLat);
    final dLon = (maxLon - minLon).abs() < 1e-6 ? 1e-6 : (maxLon - minLon);

    Offset toXY(TrackPoint p) => Offset(
          ((p.longitude - minLon) / dLon) * size.width,
          size.height - ((p.latitude - minLat) / dLat) * size.height,
        );

    final path = Path();
    final first = toXY(points.first);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < points.length; i++) {
      final pt = toXY(points[i]);
      path.lineTo(pt.dx, pt.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(first, 4, Paint()..color = startColor);
    canvas.drawCircle(toXY(points.last), 4, Paint()..color = endColor);
  }

  @override
  bool shouldRepaint(covariant _TrackPainter old) =>
      old.points != points || old.color != color;
}
