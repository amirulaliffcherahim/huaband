import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/app_clock.dart';
import '../data/band_controller.dart';
import '../data/health_api.dart';
import 'design/app_colors.dart';
import 'design/app_theme.dart';
import 'design/app_typography.dart';
import 'design/zen_card.dart';
import 'design/zen_charts.dart';
import 'design/zen_segmented_control.dart';
import 'health_metrics.dart';

enum HealthMetric { steps, heartRate, sleep, spo2, stress, hrv }

enum _MetricPeriod { today, d7, d30, all }

/// Metric detail: period-aware, breakdown-rich, safe-area aware, zero average-only
/// hiding. Uses nice Y-axes, calendar ghost slots, binned step bars, monotone
/// SpO2 with <95% danger shading, and zone-gradient HR curves.
class MetricDetailScreen extends StatefulWidget {
  final BandController controller;
  final HealthMetric metric;

  const MetricDetailScreen({
    super.key,
    required this.controller,
    required this.metric,
  });

  @override
  State<MetricDetailScreen> createState() => _MetricDetailScreenState();
}

class _MetricDetailScreenState extends State<MetricDetailScreen> {
  _MetricPeriod _period = _MetricPeriod.d7;
  int? _selectedNightIdx;
  MetricSeries? _server;

  String get _periodKey => switch (_period) {
        _MetricPeriod.today => 'today',
        _MetricPeriod.d7 => '7d',
        _MetricPeriod.d30 => '30d',
        _MetricPeriod.all => 'all',
      };

  /// All numbers on this screen come from hua-node: the server returns ready
  /// buckets (min/avg/max/sum) and totals, the app only formats them.
  Future<void> _loadServerSeries() async {
    if (metric == HealthMetric.stress || metric == HealthMetric.hrv) return;
    final m = switch (metric) {
      HealthMetric.steps => 'steps',
      HealthMetric.heartRate => 'hr',
      HealthMetric.spo2 => 'spo2',
      _ => 'steps',
    };
    final series = await controller.api?.metricSeries(
      controller.pairedMac ?? 'default',
      metric: m,
      period: _periodKey,
    );
    if (!mounted) return;
    setState(() {
      _server = series;
    });
  }

  BandController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadServerSeries());
  }
  HealthMetric get metric => widget.metric;

  String get _title {
    switch (metric) {
      case HealthMetric.steps:
        return 'Steps & activity';
      case HealthMetric.heartRate:
        return 'Heart rate';
      case HealthMetric.sleep:
        return 'Sleep';
      case HealthMetric.spo2:
        return 'Blood oxygen';
      case HealthMetric.stress:
        return 'Stress';
      case HealthMetric.hrv:
        return 'HRV';
    }
  }

  String get _unit {
    switch (metric) {
      case HealthMetric.steps:
        return 'steps';
      case HealthMetric.heartRate:
        return 'bpm';
      case HealthMetric.sleep:
        return '';
      case HealthMetric.spo2:
        return '%';
      case HealthMetric.stress:
        return 'score';
      case HealthMetric.hrv:
        return 'ms';
    }
  }

  Color _tone(BuildContext context) {
    final p = context.palette;
    switch (metric) {
      case HealthMetric.steps:
        return p.accent;
      case HealthMetric.heartRate:
        return Brand.z2;
      case HealthMetric.sleep:
        return Brand.sleepRem;
      case HealthMetric.spo2:
        return Brand.lifted;
      case HealthMetric.stress:
        return p.highlight;
      case HealthMetric.hrv:
        return p.good;
    }
  }

  int _cutoffEpochSec() {
    final now = appNow();
    switch (_period) {
      case _MetricPeriod.today:
        return DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/
            1000;
      case _MetricPeriod.d7:
        return now.subtract(const Duration(days: 7)).millisecondsSinceEpoch ~/
            1000;
      case _MetricPeriod.d30:
        return now.subtract(const Duration(days: 30)).millisecondsSinceEpoch ~/
            1000;
      case _MetricPeriod.all:
        return 0;
    }
  }

  List<Map<String, dynamic>> _filterDaily(List<Map<String, dynamic>> daily) {
    if (daily.isEmpty) return const [];
    switch (_period) {
      case _MetricPeriod.today:
        return [daily.last];
      case _MetricPeriod.d7:
        return daily.length > 7 ? daily.sublist(daily.length - 7) : daily;
      case _MetricPeriod.d30:
        return daily.length > 30 ? daily.sublist(daily.length - 30) : daily;
      case _MetricPeriod.all:
        return daily;
    }
  }

  /// Build full calendar dates (e.g. all 7 days for 7D, 30 days for 30D) so
  /// sparse 2–3 day datasets display balanced ghost tracks instead of stretching.
  List<String> _calendarDays(List<Map<String, dynamic>> daily) {
    if (_period == _MetricPeriod.all) {
      return [for (final d in daily) '${d['day'] ?? ''}'];
    }
    final count = _period == _MetricPeriod.d7
        ? 7
        : _period == _MetricPeriod.d30
            ? 30
            : 1;
    final anchor = daily.isNotEmpty
        ? (DateTime.tryParse('${daily.last['day']}') ?? appNow())
        : appNow();
    final start = DateTime(anchor.year, anchor.month, anchor.day)
        .subtract(Duration(days: count - 1));
    return [
      for (var i = 0; i < count; i++)
        () {
          final dt = start.add(Duration(days: i));
          return '${dt.year.toString().padLeft(4, '0')}-'
              '${dt.month.toString().padLeft(2, '0')}-'
              '${dt.day.toString().padLeft(2, '0')}';
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accent = _tone(context);
    final analytics = controller.healthAnalytics;
    final allDaily = analytics?.daily ?? const <Map<String, dynamic>>[];
    final daily = _filterDaily(allDaily);
    final baselines = analytics?.baselines ?? const <String, dynamic>{};
    final sleepNights = metric == HealthMetric.sleep
        ? groupSleepNights(controller.decodedSleepStages)
        : const <SleepNight>[];
    final activeNight = sleepNights.isEmpty
        ? null
        : sleepNights[(_selectedNightIdx ?? (sleepNights.length - 1))
            .clamp(0, sleepNights.length - 1)];
    final stageCounts = activeNight != null
        ? (
            deep: activeNight.deep,
            light: activeNight.light,
            rem: activeNight.rem,
            awake: activeNight.awake,
            asleep: activeNight.asleep,
          )
        : sleepStages(controller);
    final hero = _hero(stageCounts, sleepDateLabel: activeNight?.dateLabel);

    final ordered = [...controller.stepSamples]
      ..sort((a, b) => a.timestampSec.compareTo(b.timestampSec));
    final cutoff = _cutoffEpochSec();
    final filtered = cutoff == 0
        ? ordered
        : ordered.where((s) => s.timestampSec >= cutoff).toList();
    final activeSamples = filtered.isNotEmpty ? filtered : ordered;

    final rawValues = <int>[];
    final rawLabels = <String>[];
    for (final s in activeSamples) {
      final lbl = _period == _MetricPeriod.today
          ? _clock(s.timestampSec)
          : _shortDateTime(s.timestampSec);
      switch (metric) {
        case HealthMetric.steps:
          rawValues.add(s.steps < 0 ? 0 : s.steps);
          rawLabels.add(lbl);
        case HealthMetric.heartRate:
          if (s.heartRate > 0) {
            rawValues.add(s.heartRate);
            rawLabels.add(lbl);
          }
        case HealthMetric.spo2:
          if (s.spo2 > 0) {
            rawValues.add(s.spo2);
            rawLabels.add(lbl);
          }
        default:
          break;
      }
    }
    if (metric == HealthMetric.stress) {
      for (final e in controller.decodedStress) {
        rawValues.add(e.score);
        rawLabels.add(_shortDateTime(e.startTimeSec));
      }
    }
    if (metric == HealthMetric.hrv) {
      var idx = 0;
      for (final v in controller.decodedSamples) {
        if (v != null && v > 0) {
          rawValues.add(v);
          rawLabels.add('#${++idx}');
        }
      }
    }

    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        title: Text(_title),
        systemOverlayStyle: AppTheme.overlayStyle(p),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 760;
            final chartH = isWide ? 220.0 : 190.0;

            final heroCard = _buildHeroCard(
              context,
              p,
              accent,
              hero,
              stageCounts,
              baselines,
              activeSamples,
              daily,
            );
            final breakdownCard = _buildBreakdownCard(
              context,
              p,
              accent,
              activeSamples,
              daily,
              stageCounts,
            );

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
                  children: [
                    if (metric != HealthMetric.sleep) ...[
                      ZenSegmentedControl<_MetricPeriod>(
                        selected: _period,
                        onChanged: (v) { setState(() => _period = v); _loadServerSeries(); },
                        segments: const [
                          (value: _MetricPeriod.today, label: 'Today'),
                          (value: _MetricPeriod.d7, label: '7D'),
                          (value: _MetricPeriod.d30, label: '30D'),
                          (value: _MetricPeriod.all, label: 'All'),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],

                    if (isWide && breakdownCard != null)
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: heroCard),
                            const SizedBox(width: 14),
                            Expanded(child: breakdownCard),
                          ],
                        ),
                      )
                    else ...[
                      heroCard,
                      if (breakdownCard != null) ...[
                        const SizedBox(height: 14),
                        breakdownCard,
                      ],
                    ],
                    const SizedBox(height: 14),

                    _buildPrimaryChartCard(
                      context,
                      p,
                      accent,
                      chartH,
                      activeSamples,
                      daily,
                      rawValues,
                      rawLabels,
                    ),

                    if (metric != HealthMetric.sleep &&
                        metric != HealthMetric.steps &&
                        rawValues.length >= 2) ...[
                      const SizedBox(height: 14),
                      _buildFullTimelineCard(
                        context,
                        p,
                        accent,
                        chartH,
                        rawValues,
                        rawLabels,
                      ),
                    ],

                    // Steps secondary view: binned hourly profile (never flat line)
                    if (metric == HealthMetric.steps &&
                        activeSamples.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _buildBinnedStepsTimeline(
                        context,
                        p,
                        accent,
                        chartH,
                        activeSamples,
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFullTimelineCard(
    BuildContext context,
    AppPalette p,
    Color accent,
    double chartH,
    List<int> rawValues,
    List<String> rawLabels,
  ) {
    final zones = controller.hrZones;
    final hrStops = metric == HealthMetric.heartRate
        ? <({double value, Color color})>[
            (value: zones[4].toDouble(), color: Brand.coralDark),
            (value: zones[3].toDouble(), color: Brand.goldDark),
            (value: zones[1].toDouble(), color: Brand.tealDark),
            (value: (zones[0] - 10).toDouble(), color: Brand.skyDark),
          ]
        : null;

    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Timeline',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.cardTitle(p.textPrimary),
                ),
              ),
              Text(
                '${rawValues.length} readings',
                style: AppType.caption(p.textMuted, size: 11),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ZenChart(
            values: rawValues,
            labels: rawLabels,
            height: chartH,
            color: accent,
            scrollable: true,
            pointWidth: 16,
            zeroBased: false,
            clampMax: metric == HealthMetric.spo2 ? 100 : null,
            dangerBelow: metric == HealthMetric.spo2 ? 95 : null,
            zoneStops: hrStops,
            format: (v) => _unit.isEmpty ? '$v' : '$v $_unit',
            referenceValue: metric == HealthMetric.spo2 ? 95 : null,
            referenceLabel: metric == HealthMetric.spo2 ? '≥95%' : null,
            emptyLabel: 'No readings synced for this range yet',
          ),
        ],
      ),
    );
  }

  /// Server-provided step bars (daily sums), used instead of local binning.
  List<({String label, int value})> get _serverStepBars {
    final srv = _server;
    if (srv == null || srv.buckets.isEmpty) return const [];
    return [
      for (final b in srv.buckets) (label: b.label, value: b.value),
    ];
  }

  Widget _buildBinnedStepsTimeline(
    BuildContext context,
    AppPalette p,
    Color accent,
    double chartH,
    List<StepSample> samples,
  ) {
    final bars = _hourlyStepBars(samples);
    if (bars.isEmpty) return const SizedBox.shrink();
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Hourly activity',
                  style: AppType.cardTitle(p.textPrimary),
                ),
              ),
              Text(
                '${bars.length}h window',
                style: AppType.caption(p.textMuted, size: 11),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ZenBarChart(
            bars: bars,
            height: chartH,
            color: accent,
            format: (v) => grouped(v),
            emptyLabel: 'No hourly step activity yet',
          ),
        ],
      ),
    );
  }

  Widget _buildHeroCard(
    BuildContext context,
    AppPalette p,
    Color accent,
    ({String value, String unit, String? subtitle}) hero,
    ({int deep, int light, int rem, int awake, int asleep}) stageCounts,
    Map<String, dynamic> baselines,
    List<StepSample> samples,
    List<Map<String, dynamic>> daily,
  ) {
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                metric == HealthMetric.sleep ? 'Asleep' : 'Latest',
                style: AppType.caption(p.textMuted, size: 11.5),
              ),
              if (hero.subtitle != null) ...[
                const SizedBox(width: 8),
                Text(
                  '· ${hero.subtitle!}',
                  style: AppType.caption(p.textSecondary, size: 11.5),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          ZenHero(
            hero.value,
            unit: hero.unit.isEmpty ? null : hero.unit,
            size: 42,
            color: metric == HealthMetric.stress ? accent : null,
          ),
          if (metric == HealthMetric.sleep) ...[
            const SizedBox(height: 14),
            ZenSegmentBar(
              height: 14,
              segments: [
                (label: 'Deep', value: stageCounts.deep, color: Brand.sleepDeep),
                (label: 'Light', value: stageCounts.light, color: Brand.sleepLight),
                (label: 'REM', value: stageCounts.rem, color: Brand.sleepRem),
                (label: 'Awake', value: stageCounts.awake, color: Brand.awake),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                ZenLegend(
                    label: 'Deep',
                    value: durationLabel(stageCounts.deep),
                    color: Brand.sleepDeep),
                ZenLegend(
                    label: 'Light',
                    value: durationLabel(stageCounts.light),
                    color: Brand.sleepLight),
                ZenLegend(
                    label: 'REM',
                    value: durationLabel(stageCounts.rem),
                    color: Brand.sleepRem),
                ZenLegend(
                    label: 'Awake',
                    value: durationLabel(stageCounts.awake),
                    color: Brand.awake),
              ],
            ),
          ],
          const SizedBox(height: 14),
          _evenStatStrip(p, _baselineCells(baselines, samples, daily)),
        ],
      ),
    );
  }

  /// Evenly distributed stat strip spanning 100% width with subtle 1px dividers.
  Widget _evenStatStrip(AppPalette p, List<({String k, String v})> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  color: p.isDark ? const Color(0x14FFFFFF) : p.cardBorder,
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      items[i].k,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption(p.textMuted, size: 10.5),
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        items[i].v,
                        style: AppType.numeric(p.textPrimary,
                            size: 14, weight: 700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget? _buildBreakdownCard(
    BuildContext context,
    AppPalette p,
    Color accent,
    List<StepSample> samples,
    List<Map<String, dynamic>> daily,
    ({int deep, int light, int rem, int awake, int asleep}) stageCounts,
  ) {
    switch (metric) {
      case HealthMetric.heartRate:
        final hrs = [for (final s in samples) if (s.heartRate > 0) s.heartRate];
        if (hrs.isEmpty) return null;
        final zones = controller.hrZones;
        // 6 buckets: Rest (<Z1), Z1 Easy, Z2 Aerobic, Z3 Tempo, Z4 Thresh, Z5 Max
        final zCounts = List<int>.filled(6, 0);
        for (final h in hrs) {
          if (h < zones[0]) {
            zCounts[0]++;
          } else if (h < zones[1]) {
            zCounts[1]++;
          } else if (h < zones[2]) {
            zCounts[2]++;
          } else if (h < zones[3]) {
            zCounts[3]++;
          } else if (h < zones[4]) {
            zCounts[4]++;
          } else {
            zCounts[5]++;
          }
        }
        final total = hrs.length;
        final names = [
          'Rest (<${zones[0]})',
          'Z1 Easy (${zones[0]}–${zones[1]})',
          'Z2 Aerobic (${zones[1]}–${zones[2]})',
          'Z3 Tempo (${zones[2]}–${zones[3]})',
          'Z4 Thresh (${zones[3]}–${zones[4]})',
          'Z5 Max (${zones[4]}+)',
        ];
        final tones = [
          Brand.restZone,
          Brand.zoneTones[0],
          Brand.zoneTones[1],
          Brand.zoneTones[2],
          Brand.zoneTones[3],
          Brand.zoneTones[4],
        ];
        return ZenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Zone breakdown',
                      style: AppType.cardTitle(p.textPrimary)),
                  const Spacer(),
                  Text('$total samples',
                      style: AppType.caption(p.textMuted, size: 11)),
                ],
              ),
              const SizedBox(height: 12),
              ZenSegmentBar(
                height: 14,
                segments: [
                  for (var i = 0; i < 6; i++)
                    (label: names[i], value: zCounts[i], color: tones[i]),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < 6; i++)
                    ZenLegend(
                      label: names[i],
                      value:
                          '${((zCounts[i] * 100) / total).round()}% (${zCounts[i]})',
                      color: tones[i],
                    ),
                ],
              ),
            ],
          ),
        );

      case HealthMetric.spo2:
        final vals = [for (final s in samples) if (s.spo2 > 0) s.spo2];
        if (vals.isEmpty) return null;
        final opt = vals.where((v) => v >= 98).length;
        final norm = vals.where((v) => v >= 95 && v < 98).length;
        final dip = vals.where((v) => v < 95).length;
        final total = vals.length;
        return ZenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Oxygen breakdown',
                      style: AppType.cardTitle(p.textPrimary)),
                  const Spacer(),
                  Text('Nadir ${vals.reduce(math.min)}%',
                      style: AppType.numeric(
                        dip > 0 ? p.highlight : p.good,
                        size: 11.5,
                        weight: 700,
                      )),
                ],
              ),
              const SizedBox(height: 12),
              ZenSegmentBar(
                height: 14,
                segments: [
                  (label: '98–100%', value: opt, color: p.good),
                  (label: '95–97%', value: norm, color: Brand.skyDark),
                  (label: '<95% dip', value: dip, color: p.highlight),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  ZenLegend(
                      label: '98–100% Optimal',
                      value: '${((opt * 100) / total).round()}% ($opt)',
                      color: p.good),
                  ZenLegend(
                      label: '95–97% Normal',
                      value: '${((norm * 100) / total).round()}% ($norm)',
                      color: Brand.skyDark),
                  ZenLegend(
                      label: '<95% Dips',
                      value: '${((dip * 100) / total).round()}% ($dip)',
                      color: p.highlight),
                ],
              ),
            ],
          ),
        );

      case HealthMetric.stress:
        final entries = controller.decodedStress;
        if (entries.isEmpty) return null;
        final relaxed = entries.where((e) => e.score < 30).length;
        final normal =
            entries.where((e) => e.score >= 30 && e.score < 60).length;
        final mod = entries.where((e) => e.score >= 60 && e.score < 80).length;
        final high = entries.where((e) => e.score >= 80).length;
        final total = entries.length;
        return ZenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Stress band breakdown',
                  style: AppType.cardTitle(p.textPrimary)),
              const SizedBox(height: 12),
              ZenSegmentBar(
                height: 14,
                segments: [
                  (label: 'Relaxed', value: relaxed, color: p.good),
                  (label: 'Normal', value: normal, color: Brand.z2),
                  (label: 'Moderate', value: mod, color: p.highlight),
                  (label: 'High', value: high, color: Brand.zoneTones[4]),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 8,
                children: [
                  ZenLegend(
                      label: 'Relaxed (<30)',
                      value: '${((relaxed * 100) / total).round()}%',
                      color: p.good),
                  ZenLegend(
                      label: 'Normal (30–59)',
                      value: '${((normal * 100) / total).round()}%',
                      color: Brand.z2),
                  ZenLegend(
                      label: 'Moderate (60–79)',
                      value: '${((mod * 100) / total).round()}%',
                      color: p.highlight),
                  ZenLegend(
                      label: 'High (≥80)',
                      value: '${((high * 100) / total).round()}%',
                      color: Brand.zoneTones[4]),
                ],
              ),
            ],
          ),
        );

      case HealthMetric.steps:
        if (daily.isEmpty) return null;
        final totalSteps = daily.fold<int>(
            0, (s, d) => s + ((d['steps'] as num?)?.toInt() ?? 0));
        final totalKcal = daily.fold<int>(
          0,
          (s, d) =>
              s +
              ((d['calories'] as num?)?.toInt() ?? 0), // analytics.daily is already kcal
        );
        final totalKm = daily.fold<double>(
            0, (s, d) => s + (((d['distance'] as num?)?.toDouble() ?? 0) / 1000));
        final activeDays = daily
            .where((d) => ((d['steps'] as num?)?.toInt() ?? 0) >= 5000)
            .length;
        final goalDays = daily
            .where((d) => ((d['steps'] as num?)?.toInt() ?? 0) >= 8000)
            .length;
        final best = daily
            .map((d) => (d['steps'] as num?)?.toInt() ?? 0)
            .fold<int>(0, math.max);
        return ZenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Period breakdown (${daily.length}d)',
                  style: AppType.cardTitle(p.textPrimary)),
              const SizedBox(height: 12),
              _evenStatStrip(p, [
                (k: 'Total', v: grouped(totalSteps)),
                (k: 'Best day', v: grouped(best)),
                (k: 'Distance', v: '${totalKm.toStringAsFixed(1)} km'),
                (k: 'Energy', v: '${grouped(totalKcal)} kcal'),
              ]),
              const SizedBox(height: 10),
              _evenStatStrip(p, [
                (k: '5k+ days', v: '$activeDays / ${daily.length}'),
                (k: '8k+ goal', v: '$goalDays / ${daily.length}'),
              ]),
            ],
          ),
        );

      case HealthMetric.sleep:
        final total = stageCounts.asleep + stageCounts.awake;
        if (total == 0) return null;
        final eff = ((stageCounts.asleep * 100) / total).round();
        return ZenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Stage breakdown',
                  style: AppType.cardTitle(p.textPrimary)),
              const SizedBox(height: 12),
              _evenStatStrip(p, [
                (k: 'Efficiency', v: '$eff%'),
                (k: 'Deep', v: '${((stageCounts.deep * 100) / total).round()}%'),
                (k: 'Light', v: '${((stageCounts.light * 100) / total).round()}%'),
                (k: 'REM', v: '${((stageCounts.rem * 100) / total).round()}%'),
                (k: 'Awake', v: '${((stageCounts.awake * 100) / total).round()}%'),
              ]),
            ],
          ),
        );

      case HealthMetric.hrv:
        return null;
    }
  }

  Widget _buildPrimaryChartCard(
    BuildContext context,
    AppPalette p,
    Color accent,
    double chartH,
    List<StepSample> samples,
    List<Map<String, dynamic>> daily,
    List<int> rawValues,
    List<String> rawLabels,
  ) {
    if (metric == HealthMetric.sleep) {
      return ZenCard(child: _sleepChart(context));
    }

    if (metric == HealthMetric.heartRate) {
      final serverHr = _server;
      final buckets = serverHr != null && serverHr.buckets.isNotEmpty
          ? [
              for (final b in serverHr.buckets)
                (label: b.label, detail: b.detail, min: b.min, avg: b.avg, max: b.max),
            ]
          : _period == _MetricPeriod.today
              ? _hourlyRangeBuckets(samples, (s) => s.heartRate)
              : _dailyRangeBuckets(daily, 'hrMin', 'hrAvg', 'hrMax');
      return ZenCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _period == _MetricPeriod.today
                  ? 'Hourly HR range'
                  : 'Daily HR range',
              style: AppType.cardTitle(p.textPrimary),
            ),
            const SizedBox(height: 12),
            ZenRangeBarChart(
              buckets: buckets,
              height: chartH,
              color: accent,
              unit: 'bpm',
              emptyLabel: 'No heart rate range data in this window',
            ),
          ],
        ),
      );
    }

    if (metric == HealthMetric.spo2) {
      final serverSpo2 = _server;
      final buckets = serverSpo2 != null && serverSpo2.buckets.isNotEmpty
          ? [
              for (final b in serverSpo2.buckets)
                (label: b.label, detail: b.detail, min: b.min, avg: b.avg, max: b.max),
            ]
          : _period == _MetricPeriod.today
              ? _hourlyRangeBuckets(samples, (s) => s.spo2)
              : _dailyRangeBuckets(daily, 'spo2Min', 'spo2Avg', 'spo2Avg');
      return ZenCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _period == _MetricPeriod.today
                  ? 'Hourly SpO2 range'
                  : 'Daily SpO2 range',
              style: AppType.cardTitle(p.textPrimary),
            ),
            const SizedBox(height: 12),
            ZenRangeBarChart(
              buckets: buckets,
              height: chartH,
              color: accent,
              unit: '%',
              referenceValue: 95,
              referenceLabel: '≥95%',
              emptyLabel: 'No SpO2 range data in this window',
            ),
          ],
        ),
      );
    }

    if (metric == HealthMetric.steps) {
      final byDay = {for (final d in daily) '${d['day']}': d};
      final calDays = _calendarDays(daily);
      final serverBars = _serverStepBars;
      final bars = serverBars.isNotEmpty
          ? serverBars
          : _period == _MetricPeriod.today
          ? _hourlyStepBars(samples)
          : [
              for (final ymd in calDays)
                (
                  label: _shortDay(ymd),
                  value: (byDay[ymd]?['steps'] as num?)?.toInt() ?? 0,
                ),
            ];
      return ZenCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _period == _MetricPeriod.today ? 'Hourly steps' : 'Daily steps',
              style: AppType.cardTitle(p.textPrimary),
            ),
            const SizedBox(height: 12),
            ZenBarChart(
              bars: bars,
              height: chartH,
              color: accent,
              format: (v) => grouped(v),
              emptyLabel: 'No step bars in this window',
            ),
          ],
        ),
      );
    }

    if (metric == HealthMetric.stress) {
      final entries = controller.decodedStress;
      final bars = [
        for (final e in entries)
          (label: _clock(e.startTimeSec), value: e.score),
      ];
      final colors = [
        for (final e in entries)
          e.score < 30
              ? p.good
              : e.score < 60
                  ? Brand.z2
                  : e.score < 80
                      ? p.highlight
                      : Brand.zoneTones[4],
      ];
      return ZenCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Stress timeline', style: AppType.cardTitle(p.textPrimary)),
            const SizedBox(height: 12),
            ZenBarChart(
              bars: bars,
              colors: colors,
              height: chartH,
              emptyLabel: 'No stress readings synced yet',
            ),
          ],
        ),
      );
    }

    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('HRV trend', style: AppType.cardTitle(p.textPrimary)),
          const SizedBox(height: 12),
          ZenChart(
            values: rawValues,
            labels: rawLabels,
            height: chartH,
            color: accent,
            scrollable: true,
            format: (v) => '$v ms',
            emptyLabel: 'No HRV readings synced yet',
          ),
        ],
      ),
    );
  }

  List<({String label, String detail, int min, int avg, int max})>
      _hourlyRangeBuckets(
    List<StepSample> samples,
    int Function(StepSample) getter,
  ) {
    final byHour = <int, List<int>>{};
    for (final s in samples) {
      final v = getter(s);
      if (v <= 0) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(s.timestampSec * 1000);
      byHour.putIfAbsent(dt.hour, () => []).add(v);
    }
    final hours = byHour.keys.toList()..sort();
    return [
      for (final h in hours)
        () {
          final vs = byHour[h]!;
          final lo = vs.reduce(math.min);
          final hi = vs.reduce(math.max);
          final av = (vs.reduce((a, b) => a + b) / vs.length).round();
          final hh = h.toString().padLeft(2, '0');
          return (
            label: '${hh}h',
            detail: '$hh:00–$hh:59',
            min: lo,
            avg: av,
            max: hi,
          );
        }(),
    ];
  }

  List<({String label, String detail, int min, int avg, int max})>
      _dailyRangeBuckets(
    List<Map<String, dynamic>> daily,
    String minKey,
    String avgKey,
    String maxKey,
  ) {
    final byDay = {for (final d in daily) '${d['day']}': d};
    final calDays = _calendarDays(daily);
    final out = <({String label, String detail, int min, int avg, int max})>[];
    for (final ymd in calDays) {
      final d = byDay[ymd];
      final av = (d?[avgKey] as num?)?.toInt() ?? 0;
      if (av <= 0) {
        out.add((label: _shortDay(ymd), detail: ymd, min: 0, avg: 0, max: 0));
      } else {
        final lo = (d?[minKey] as num?)?.toInt() ?? av;
        final hi = (d?[maxKey] as num?)?.toInt() ?? av;
        out.add((
          label: _shortDay(ymd),
          detail: ymd,
          min: math.min(lo, av),
          avg: av,
          max: math.max(hi, av),
        ));
      }
    }
    return out;
  }

  List<({String label, int value})> _hourlyStepBars(List<StepSample> samples) {
    final byHour = <int, int>{};
    for (final s in samples) {
      final dt = DateTime.fromMillisecondsSinceEpoch(s.timestampSec * 1000);
      final steps = s.steps < 0 ? 0 : s.steps;
      byHour[dt.hour] = (byHour[dt.hour] ?? 0) + steps;
    }
    if (byHour.isEmpty) return const [];
    final minH = byHour.keys.reduce(math.min);
    final maxH = byHour.keys.reduce(math.max);
    return [
      for (var h = minH; h <= maxH; h++)
        (label: '${h.toString().padLeft(2, '0')}h', value: byHour[h] ?? 0),
    ];
  }

  Widget _sleepChart(BuildContext context) {
    final p = context.palette;
    final nights = groupSleepNights(controller.decodedSleepStages);
    if (nights.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sleep depth', style: AppType.cardTitle(p.textPrimary)),
          const SizedBox(height: 12),
          Text('No sleep stages synced yet.',
              style: AppType.body(p.textMuted, size: 13)),
        ],
      );
    }
    final idx = (_selectedNightIdx ?? (nights.length - 1))
        .clamp(0, nights.length - 1);
    final night = nights[idx];
    final records = [
      for (final st in night.stages)
        (timestampSec: st.timestampSec, stage: st.name.toLowerCase()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Sleep depth & overnight HR',
                  style: AppType.cardTitle(p.textPrimary)),
            ),
            if (nights.length > 1) ...[
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.chevron_left_rounded,
                    color: idx > 0 ? p.textPrimary : p.textMuted),
                onPressed: idx > 0
                    ? () => setState(() => _selectedNightIdx = idx - 1)
                    : null,
              ),
              Text(
                night.dateLabel,
                style: AppType.numeric(p.textPrimary, size: 12.5, weight: 700),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.chevron_right_rounded,
                    color: idx < nights.length - 1
                        ? p.textPrimary
                        : p.textMuted),
                onPressed: idx < nights.length - 1
                    ? () => setState(() => _selectedNightIdx = idx + 1)
                    : null,
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Each ribbon is time spent in that stage; coral line is overnight HR.',
          style: AppType.caption(p.textMuted, size: 11.5),
        ),
        if (nights.length > 1) ...[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: Row(
              children: [
                for (var i = 0; i < nights.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                          '${nights[i].dateLabel} · ${durationLabel(nights[i].asleep)}'),
                      selected: i == idx,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _selectedNightIdx = i),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        ZenSleepHrChart(
          sleepSamples: records,
          hrSamples: [
            for (final s in controller.stepSamples)
              if (s.heartRate > 35)
                (timestampSec: s.timestampSec, hr: s.heartRate),
          ],
        ),
        if (nights.length > 1) ...[
          const SizedBox(height: 20),
          Text('Nightly sleep history (${nights.length} nights)',
              style: AppType.cardTitle(p.textPrimary)),
          const SizedBox(height: 10),
          ZenBarChart(
            bars: [
              for (final n in nights) (label: n.dateLabel, value: n.asleep),
            ],
            highlightIndex: idx,
            height: 150,
            color: Brand.sleepDeep,
            format: (v) => durationLabel(v),
          ),
        ],
      ],
    );
  }

  ({String value, String unit, String? subtitle}) _hero(
    ({int deep, int light, int rem, int awake, int asleep}) sleep, {
    String? sleepDateLabel,
  }) {
    switch (metric) {
      case HealthMetric.steps:
        return (
          value: grouped(todayActivity(controller).steps),
          unit: _unit,
          subtitle: 'Today',
        );
      case HealthMetric.heartRate:
        final last = latestHrReading(controller);
        return (
          value: last == null ? '—' : '${last.value}',
          unit: _unit,
          subtitle: last?.whenLabel,
        );
      case HealthMetric.sleep:
        return (
          value: durationLabel(sleep.asleep),
          unit: '',
          subtitle: sleepDateLabel,
        );
      case HealthMetric.spo2:
        final last = latestSpo2Reading(controller);
        return (
          value: last == null ? '—' : '${last.value}',
          unit: _unit,
          subtitle: last?.whenLabel,
        );
      case HealthMetric.stress:
        final stress = recentStress(controller);
        return (
          value: stress.isEmpty ? '—' : '${stress.last}',
          unit: _unit,
          subtitle: null,
        );
      case HealthMetric.hrv:
        final hrv = recentHrv(controller);
        return (
          value: hrv.isEmpty ? '—' : '${hrv.last}',
          unit: _unit,
          subtitle: null,
        );
    }
  }

  List<({String k, String v})> _baselineCells(
    Map<String, dynamic> b,
    List<StepSample> samples,
    List<Map<String, dynamic>> daily,
  ) {
    switch (metric) {
      case HealthMetric.steps:
        return [
          (k: '7d avg', v: '${b['avgSteps7d'] ?? '—'}'),
          (k: '28d avg', v: '${b['avgSteps28d'] ?? '—'}'),
          (k: 'Days synced', v: '${daily.length}'),
        ];
      case HealthMetric.heartRate:
        // Server buckets cover the whole selected period; `samples` is capped
        // for the timeline. Summarise from the buckets so the header cannot
        // contradict the chart.
        final serverBuckets =
            (_server?.buckets ?? const []).where((b) => b.max > 0).toList();
        final hrs = [for (final s in samples) if (s.heartRate > 0) s.heartRate];
        // Prefer the server totals: bucket averages are unweighted, so
        // averaging them (69.6) disagrees with the true period average (74).
        final totals = _server?.totals ?? const {};
        final lo = totals['min'] != null
            ? (totals['min'] as num).toInt()
            : serverBuckets.isNotEmpty
                ? serverBuckets.map((b) => b.min).reduce(math.min)
                : (hrs.isEmpty ? null : hrs.reduce(math.min));
        final hi = totals['max'] != null
            ? (totals['max'] as num).toInt()
            : serverBuckets.isNotEmpty
                ? serverBuckets.map((b) => b.max).reduce(math.max)
                : (hrs.isEmpty ? null : hrs.reduce(math.max));
        final av = totals['avg'] != null
            ? (totals['avg'] as num).round()
            : serverBuckets.isNotEmpty
                ? (serverBuckets.map((b) => b.avg).reduce((a, b) => a + b) /
                        serverBuckets.length)
                    .round()
                : (hrs.isEmpty
                    ? null
                    : (hrs.reduce((a, b) => a + b) / hrs.length).round());
        return [
          (k: 'Min', v: lo != null ? '$lo bpm' : '—'),
          (k: 'Avg', v: av != null ? '$av bpm' : '—'),
          (k: 'Max', v: hi != null ? '$hi bpm' : '—'),
          (k: 'RHR 7d/28d', v: '${b['rhr7d'] ?? '—'} / ${b['rhr28d'] ?? '—'}'),
        ];
      case HealthMetric.spo2:
        final vals = [for (final s in samples) if (s.spo2 > 0) s.spo2];
        final lo = vals.isEmpty ? null : vals.reduce(math.min);
        final hi = vals.isEmpty ? null : vals.reduce(math.max);
        final av = vals.isEmpty
            ? null
            : (vals.reduce((a, b) => a + b) / vals.length).round();
        return [
          (k: 'Nadir', v: lo != null ? '$lo%' : '—'),
          (k: 'Avg', v: av != null ? '$av%' : '—'),
          (k: 'Max', v: hi != null ? '$hi%' : '—'),
          (k: '7d min', v: b['spo2Min7d'] != null ? '${b['spo2Min7d']}%' : '—'),
        ];
      case HealthMetric.sleep:
        return [
          (
            k: '7d total',
            v: durationLabel((b['sleepMinutes7d'] as num?)?.toInt() ?? 0),
          ),
          (
            k: 'Efficiency',
            v: b['sleepEfficiency'] != null ? '${b['sleepEfficiency']}%' : '—',
          ),
        ];
      case HealthMetric.stress:
        final sc = [for (final e in controller.decodedStress) e.score];
        return [
          (k: 'Min', v: sc.isEmpty ? '—' : '${sc.reduce(math.min)}'),
          (
            k: 'Avg',
            v: sc.isEmpty
                ? '—'
                : '${(sc.reduce((a, b) => a + b) / sc.length).round()}',
          ),
          (k: 'Max', v: sc.isEmpty ? '—' : '${sc.reduce(math.max)}'),
          (k: 'Entries', v: '${sc.length}'),
        ];
      case HealthMetric.hrv:
        final hv = [
          for (final s in controller.decodedSamples)
            if (s != null && s > 0) s
        ];
        return [
          (k: 'Min', v: hv.isEmpty ? '—' : '${hv.reduce(math.min)} ms'),
          (
            k: 'Avg',
            v: hv.isEmpty
                ? '—'
                : '${(hv.reduce((a, b) => a + b) / hv.length).round()} ms',
          ),
          (k: 'Max', v: hv.isEmpty ? '—' : '${hv.reduce(math.max)} ms'),
          (k: 'Samples', v: '${hv.length}'),
        ];
    }
  }

  String _shortDay(String ymd) {
    final parts = ymd.split('-');
    return parts.length == 3 ? '${parts[1]}/${parts[2]}' : ymd;
  }

  String _clock(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }

  String _shortDateTime(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    return '${dt.month}/${dt.day} ${_clock(epochSec)}';
  }
}
