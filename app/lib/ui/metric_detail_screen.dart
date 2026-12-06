import 'package:flutter/material.dart';

import '../data/band_controller.dart';
import 'design/app_colors.dart';
import 'design/app_theme.dart';
import 'design/app_typography.dart';
import 'design/zen_card.dart';
import 'design/zen_charts.dart';
import 'health_metrics.dart';

enum HealthMetric { steps, heartRate, sleep, spo2, stress, hrv }

/// Metric detail, chart-first: the trend and the daily shape carry the story;
/// there are no log-style value tables. Raw samples stay in Diagnostics.
class MetricDetailScreen extends StatelessWidget {
  final BandController controller;
  final HealthMetric metric;

  const MetricDetailScreen({
    super.key,
    required this.controller,
    required this.metric,
  });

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

  /// Harmonized biometric tones: one brand family, never a stray teal.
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

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final samples = controller.stepSamples;
    final analytics = controller.healthAnalytics;
    final accent = _tone(context);

    final series = <int>[];
    final clockLabels = <String>[];
    // Plot oldest -> newest regardless of how the API ordered the samples.
    final ordered = [...samples]
      ..sort((a, b) => a.timestampSec.compareTo(b.timestampSec));
    final window = ordered.length > 120
        ? ordered.sublist(ordered.length - 120)
        : ordered;
    for (final s in window) {
      clockLabels.add(_clock(s.timestampSec));
      switch (metric) {
        case HealthMetric.steps:
          series.add(s.steps < 0 ? 0 : s.steps);
        case HealthMetric.heartRate:
          if (s.heartRate > 0) series.add(s.heartRate);
        case HealthMetric.spo2:
          if (s.spo2 > 0) series.add(s.spo2);
        default:
          break;
      }
    }
    if (metric == HealthMetric.stress) {
      series.addAll([for (final e in controller.decodedStress.take(120)) e.score]);
    }
    if (metric == HealthMetric.hrv) {
      for (final v in controller.decodedSamples.take(120)) {
        if (v != null && v > 0) series.add(v);
      }
    }

    final analyticsData = analytics;
    final daily = analyticsData?.daily ?? const [];
    final baselines = analyticsData?.baselines ?? const {};
    final stageCounts = sleepStages(controller);
    final hero = _hero(stageCounts);

    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        title: Text(_title),
        systemOverlayStyle: AppTheme.overlayStyle(p),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              // ── Hero + baseline strip ─────────────────────────────────
              ZenCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      metric == HealthMetric.sleep ? 'Asleep' : 'Latest',
                      style: AppType.caption(p.textMuted, size: 11.5),
                    ),
                    const SizedBox(height: 6),
                    ZenHero(
                      hero.$1,
                      unit: hero.$2.isEmpty ? null : hero.$2,
                      size: 36,
                      color: metric == HealthMetric.stress ? accent : null,
                    ),
                    if (metric == HealthMetric.sleep) ...[
                      const SizedBox(height: 14),
                      ZenSegmentBar(
                        height: 14,
                        segments: [
                          (
                            label: 'Deep',
                            value: stageCounts.deep,
                            color: Brand.sleepDeep
                          ),
                          (
                            label: 'Light',
                            value: stageCounts.light,
                            color: Brand.sleepLight
                          ),
                          (
                            label: 'REM',
                            value: stageCounts.rem,
                            color: Brand.sleepRem
                          ),
                          (
                            label: 'Awake',
                            value: stageCounts.awake,
                            color: Brand.awake
                          ),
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: p.fill,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Wrap(
                        spacing: 26,
                        runSpacing: 10,
                        children: _baselineStats(context, baselines),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── Trend (or sleep depth) ────────────────────────────────
              ZenCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (metric == HealthMetric.sleep)
                      _sleepChart(context)
                    else ...[
                      Row(
                        children: [
                          Text('Trend',
                              style: AppType.cardTitle(p.textPrimary)),
                          const Spacer(),
                          Text('Scrub to inspect',
                              style: AppType.caption(p.textMuted, size: 11)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ZenChart(
                        values: series,
                        labels: metric == HealthMetric.steps
                            ? clockLabels
                            : null,
                        height: 140,
                        color: accent,
                        zeroBased: metric == HealthMetric.steps,
                        referenceValue:
                            metric == HealthMetric.spo2 ? 95 : null,
                        referenceLabel:
                            metric == HealthMetric.spo2 ? '≥95%' : null,
                        emptyLabel: 'No readings synced for this metric yet',
                      ),
                    ],
                  ],
                ),
              ),

              // Daily history as a chart, never a table.
              if (daily.isNotEmpty &&
                  (metric == HealthMetric.steps ||
                      metric == HealthMetric.heartRate ||
                      metric == HealthMetric.spo2)) ...[
                const SizedBox(height: 14),
                _dailyChart(context, daily),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _sleepChart(BuildContext context) {
    final p = context.palette;
    final stages = controller.decodedSleepStages;
    if (stages.isEmpty) {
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
    final records = [
      for (final st in stages)
        (timestampSec: st.timestampSec, stage: st.name.toLowerCase()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sleep depth over the night',
            style: AppType.cardTitle(p.textPrimary)),
        const SizedBox(height: 4),
        Text(
          'Each ribbon is time spent in that stage.',
          style: AppType.caption(p.textMuted, size: 11.5),
        ),
        const SizedBox(height: 14),
        ZenSleepHrChart(
          sleepSamples: records,
          hrSamples: [
            for (final s in controller.stepSamples)
              if (s.heartRate > 35)
                (timestampSec: s.timestampSec, hr: s.heartRate),
          ],
        ),
      ],
    );
  }

  Widget _dailyChart(BuildContext context, List<Map<String, dynamic>> daily) {
    final p = context.palette;
    final rows = daily.reversed.take(14).toList().reversed.toList();
    final days = [for (final d in rows) '${d['day']}'];

    String shortDay(String ymd) {
      final parts = ymd.split('-');
      return parts.length == 3 ? parts[2] : ymd;
    }

    String? finding;
    Widget chart;

    switch (metric) {
      case HealthMetric.steps:
        final bars = [
          for (var i = 0; i < rows.length; i++)
            (
              label: shortDay(days[i]),
              value: (rows[i]['steps'] as num?)?.toInt() ?? 0
            ),
        ];
        final best = bars.map((b) => b.value).fold<int>(0, (a, b) => a > b ? a : b);
        finding = 'Best ${grouped(best)} steps';
        chart = ZenBarChart(
          bars: bars,
          height: 120,
          showValues: rows.length <= 7,
          format: (v) => grouped(v),
        );
      case HealthMetric.heartRate:
        final values = [
          for (final d in rows) (d['hrAvg'] as num?)?.toInt() ?? 0,
        ];
        finding = _rangeFinding(values, 'bpm');
        chart = ZenChart(
          values: values,
          labels: [for (final d in days) shortDay(d)],
          height: 120,
          color: _tone(context),
          format: (v) => '$v bpm',
          emptyLabel: 'No daily heart rate yet',
        );
      default:
        final values = [
          for (final d in rows) (d['spo2Avg'] as num?)?.toInt() ?? 0,
        ];
        final clean = [for (final v in values) if (v > 0) v];
        final avg = clean.isEmpty
            ? 0
            : (clean.reduce((a, b) => a + b) / clean.length).round();
        finding = clean.isEmpty ? null : 'Avg $avg%';
        chart = ZenChart(
          values: values,
          labels: [for (final d in days) shortDay(d)],
          height: 120,
          color: _tone(context),
          format: (v) => '$v%',
          referenceValue: 95,
          referenceLabel: '≥95%',
          emptyLabel: 'No daily SpO2 yet',
        );
    }

    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Last ${rows.length} days',
                  style: AppType.cardTitle(p.textPrimary)),
              const Spacer(),
              if (finding != null)
                Text(finding,
                    style:
                        AppType.caption(p.textMuted, size: 11.5)),
            ],
          ),
          const SizedBox(height: 12),
          chart,
        ],
      ),
    );
  }

  String _rangeFinding(List<int> values, String unit) {
    final clean = [for (final v in values) if (v > 0) v];
    if (clean.isEmpty) return '—';
    final avg = (clean.reduce((a, b) => a + b) / clean.length).round();
    return 'Avg $avg $unit';
  }

  /// Latest value for the hero, from the metric's own series.
  (String, String) _hero(
      ({int deep, int light, int rem, int awake, int asleep}) sleep) {
    switch (metric) {
      case HealthMetric.steps:
        return ('${todayActivity(controller).steps}', _unit);
      case HealthMetric.heartRate:
        final hr = recentHr(controller);
        return (hr.isEmpty ? '—' : '${hr.last}', _unit);
      case HealthMetric.sleep:
        return (durationLabel(sleep.asleep), '');
      case HealthMetric.spo2:
        final spo2 = recentSpo2(controller);
        return (spo2.isEmpty ? '—' : '${spo2.last}', _unit);
      case HealthMetric.stress:
        final stress = recentStress(controller);
        return (stress.isEmpty ? '—' : '${stress.last}', _unit);
      case HealthMetric.hrv:
        final hrv = recentHrv(controller);
        return (hrv.isEmpty ? '—' : '${hrv.last}', _unit);
    }
  }

  List<Widget> _baselineStats(
    BuildContext context,
    Map<String, dynamic> b,
  ) {
    final p = context.palette;
    Widget cell(String k, String v) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(k, style: AppType.caption(p.textMuted, size: 11)),
            const SizedBox(height: 2),
            Text(v, style: AppType.numeric(p.textPrimary, size: 14, weight: 650)),
          ],
        );

    switch (metric) {
      case HealthMetric.steps:
        return [
          cell('7d avg', '${b['avgSteps7d'] ?? '—'}'),
          cell('28d avg', '${b['avgSteps28d'] ?? '—'}'),
        ];
      case HealthMetric.heartRate:
        return [
          cell('7d avg', b['hrAvg7d'] != null ? '${b['hrAvg7d']} bpm' : '—'),
          cell('7d min/max', '${b['hrMin7d'] ?? '—'} / ${b['hrMax7d'] ?? '—'}'),
          cell('RHR 7d/28d', '${b['rhr7d'] ?? '—'} / ${b['rhr28d'] ?? '—'}'),
        ];
      case HealthMetric.spo2:
        return [
          cell('7d avg', b['spo2Avg7d'] != null ? '${b['spo2Avg7d']}%' : '—'),
          cell('7d min', b['spo2Min7d'] != null ? '${b['spo2Min7d']}%' : '—'),
        ];
      case HealthMetric.sleep:
        return [
          cell('7d total',
              durationLabel((b['sleepMinutes7d'] as num?)?.toInt() ?? 0)),
          cell('Efficiency',
              b['sleepEfficiency'] != null ? '${b['sleepEfficiency']}%' : '—'),
        ];
      case HealthMetric.stress:
        return [cell('Entries', '${controller.decodedStress.length}')];
      case HealthMetric.hrv:
        return [
          cell('Samples',
              '${controller.decodedSamples.where((s) => s != null).length}'),
        ];
    }
  }

  String _clock(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }
}
