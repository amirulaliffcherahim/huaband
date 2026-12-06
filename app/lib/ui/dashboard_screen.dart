import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';
import '../data/health_api.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/blurred_sheet.dart';
import 'design/zen_card.dart';
import 'design/zen_charts.dart';
import 'design/zen_segmented_control.dart';
import 'health_metrics.dart';
import 'metric_detail_screen.dart';
import 'widgets/band_status_pill.dart';

/// Data: the physiological and performance view. Calm at rest, with the
/// sports-science context one tap away.
class DashboardScreen extends StatelessWidget {
  final BandController controller;
  final VoidCallback? onOpenConnection;

  const DashboardScreen({
    super.key,
    required this.controller,
    this.onOpenConnection,
  });

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final steps = todayActivity(controller);
    final stepSeries = recentSteps(controller);
    final stepClock = sampleClockLabels(controller);
    var peakSteps = 0;
    var peakIndex = 0;
    for (var i = 0; i < stepSeries.length; i++) {
      if (stepSeries[i] > peakSteps) {
        peakSteps = stepSeries[i];
        peakIndex = i;
      }
    }
    final peakClock = peakIndex < stepClock.length ? stepClock[peakIndex] : '';
    final hr = recentHr(controller);
    final spo2 = recentSpo2(controller);
    final stress = recentStress(controller);
    final hrv = recentHrv(controller);
    final sleep = sleepStages(controller);
    final analytics = controller.healthAnalytics;
    final sleepEfficiency =
        (analytics?.baselines['sleepEfficiency'] as num?)?.toInt();
    final now = DateTime.now();

    void open(HealthMetric m) => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MetricDetailScreen(controller: controller, metric: m),
          ),
        );

    return RefreshIndicator(
      onRefresh: () async {
        if (controller.stage == HandshakeStage.connected) {
          await controller.syncNow();
        } else {
          await controller.refreshFromServer();
        }
      },
      color: p.accent,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
        children: [
          ZenHeader(
            'Data',
            subtitle: 'Today · ${now.day} ${_months[now.month - 1]}',
            actions: [
              BandStatusPill(
                controller: controller,
                onOpenConnection: onOpenConnection,
              ),
            ],
          ),
          if (controller.isSyncing)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: const LinearProgressIndicator(minHeight: 3),
              ),
            ),

          // ── Steps & daily activity ─────────────────────────────────────
          ZenCard(
            onTap: () => open(HealthMetric.steps),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Steps & daily activity',
                    style: AppType.cardTitle(p.textPrimary)),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    ZenHero(grouped(steps.steps), unit: 'steps'),
                    const Spacer(),
                    ZenStat(
                      (steps.metres / 1000).toStringAsFixed(2),
                      'km',
                    ),
                    const SizedBox(width: 18),
                    ZenStat('${steps.kcal}', 'kcal'),
                  ],
                ),
                const SizedBox(height: 16),
                ZenChart(
                  values: stepSeries,
                  labels: stepClock,
                  height: 92,
                  zeroBased: true,
                  format: (v) => '$v steps',
                  emptyLabel: 'No step readings yet today',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('Today\'s trend',
                        style: AppType.caption(p.textMuted, size: 11.5)),
                    const Spacer(),
                    Text(
                      peakSteps > 0
                          ? 'Peak ${grouped(peakSteps)} · $peakClock'
                          : 'Tap to explore',
                      style: AppType.caption(p.textMuted, size: 11.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Readiness & recovery ───────────────────────────────────────
          if (analytics != null)
            ZenCard(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
              child: _ReadinessBody(analytics: analytics),
            ),
          if (analytics != null) const SizedBox(height: 14),

          // ── Sleep ──────────────────────────────────────────────────────
          ZenCard(
            onTap: () => open(HealthMetric.sleep),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Sleep architecture',
                          style: AppType.cardTitle(p.textPrimary)),
                    ),
                    Text(
                      durationLabel(sleep.asleep),
                      style: AppType.numeric(p.textPrimary, size: 15, weight: 700),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded,
                        size: 20, color: p.textMuted),
                  ],
                ),
                const SizedBox(height: 14),
                ZenSegmentBar(
                  height: 14,
                  segments: [
                    (label: 'Deep', value: sleep.deep, color: Brand.sleepDeep),
                    (label: 'Light', value: sleep.light, color: Brand.sleepLight),
                    (label: 'REM', value: sleep.rem, color: Brand.sleepRem),
                    (label: 'Awake', value: sleep.awake, color: Brand.awake),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    ZenLegend(
                        label: 'Deep',
                        value: durationLabel(sleep.deep),
                        color: Brand.sleepDeep),
                    ZenLegend(
                        label: 'Light',
                        value: durationLabel(sleep.light),
                        color: Brand.sleepLight),
                    ZenLegend(
                        label: 'REM',
                        value: durationLabel(sleep.rem),
                        color: Brand.sleepRem),
                    ZenLegend(
                        label: 'Awake',
                        value: durationLabel(sleep.awake),
                        color: Brand.awake),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  sleep.asleep > 0
                      ? '${sleepEfficiency != null ? '$sleepEfficiency% efficiency · ' : ''}Tap for the full stage timeline'
                      : 'No sleep stages synced yet',
                  style: AppType.caption(p.textMuted, size: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Vitals now ─────────────────────────────────────────────────
          ZenSectionHeader('Vitals', subtitle: 'Now'),
          ZenGroup(
            children: [
              _MetricRow(
                icon: Icons.favorite_border_rounded,
                label: 'Heart rate',
                value: hr.isEmpty ? null : '${hr.last}',
                unit: 'bpm',
                series: hr,
                onTap: () => open(HealthMetric.heartRate),
              ),
              _MetricRow(
                icon: Icons.water_drop_outlined,
                label: 'Blood oxygen',
                value: spo2.isEmpty ? null : '${spo2.last}',
                unit: '%',
                series: spo2,
                onTap: () => open(HealthMetric.spo2),
              ),
              _MetricRow(
                icon: Icons.bolt_outlined,
                label: 'Stress',
                value: stress.isEmpty ? null : '${stress.last}',
                unit: '',
                series: stress,
                onTap: () => open(HealthMetric.stress),
              ),
              _MetricRow(
                icon: Icons.timeline_rounded,
                label: 'HRV',
                value: hrv.isEmpty ? null : '${hrv.last}',
                unit: 'ms',
                series: hrv,
                onTap: () => open(HealthMetric.hrv),
              ),
            ],
          ),

          // ── Performance & training ─────────────────────────────────────
          ZenSectionHeader(
            'Performance',
            subtitle: 'Training analysis',
            trailing: analytics == null
                ? null
                : SizedBox(
                    width: 158,
                    child: ZenSegmentedControl<int>(
                      segments: const [
                        (value: 7, label: '7D'),
                        (value: 30, label: '30D'),
                        (value: 90, label: '90D'),
                      ],
                      selected: controller.analyticsDays,
                      onChanged: (v) => controller.setAnalyticsDays(v),
                    ),
                  ),
          ),
          if (analytics == null)
            const ZenEmpty(
              icon: Icons.insights_outlined,
              title: 'No analysis yet',
              message:
                  'Sync your band to compute readiness, load and race predictions.',
            )
          else ...[
            if (controller.pmcSnapshot != null) ...[
              ZenCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                            controller.label('Fitness & form (PMC)',
                                'Fitness & freshness'),
                            style: AppType.cardTitle(p.textPrimary)),
                        const Spacer(),
                        ZenBadge(
                          '${controller.label('TSB', 'Freshness')} '
                          '${controller.pmcSnapshot!.runTsb.toStringAsFixed(1)}',
                          color: controller.pmcSnapshot!.runTsb >= 0
                              ? p.good
                              : p.highlight,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ZenPmcChart(series: controller.pmcSnapshot!.series),
                    const SizedBox(height: 16),
                    Text('Nocturnal RHR corridor (60d SWC)',
                        style: AppType.label(p.textMuted, size: 11.5)),
                    const SizedBox(height: 8),
                    ZenCorridorChart(series: controller.pmcSnapshot!.series),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (controller.pmcSnapshot?.bmiValue != null) ...[
              const SizedBox(height: 14),
              ZenCard(
                child: Row(
                  children: [
                    Icon(Icons.monitor_weight_outlined,
                        size: 18, color: p.textSecondary),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('BMI', style: AppType.rowTitle(p.textPrimary)),
                        Text(
                          controller.pmcSnapshot!.bmiCategory == 'healthy'
                              ? 'Healthy range'
                              : '${controller.pmcSnapshot!.bmiCategory}',
                          style: AppType.caption(p.textMuted, size: 11.5),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      controller.pmcSnapshot!.bmiValue!.toStringAsFixed(1),
                      style: AppType.numeric(p.textPrimary,
                          size: 24, weight: 750),
                    ),
                  ],
                ),
              ),
            ],
            _PhysiologyCard(analytics: analytics, controller: controller),
            const SizedBox(height: 14),
            _PredictionsCard(analytics: analytics),
            const SizedBox(height: 14),
            _EventsCard(
              analytics: analytics,
              onAdd: () => _openAddEvent(context),
              onDelete: controller.deleteEvent,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openAddEvent(BuildContext context) async {
    final nameCtrl = TextEditingController(text: '10K Race');
    final distCtrl = TextEditingController(text: '10');
    final targetCtrl = TextEditingController(text: '50');
    var date = DateTime.now().add(const Duration(days: 21));
    final p = context.palette;

    await showBlurredSheet<void>(
      context,
      title: 'Add race or event',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ZenField(controller: nameCtrl, label: 'Event name'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ZenField(
                    controller: distCtrl,
                    label: 'Distance (km)',
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ZenField(
                    controller: targetCtrl,
                    label: 'Target (min)',
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Material(
              color: p.fill,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 730)),
                  );
                  if (picked != null) setLocal(() => date = picked);
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today_rounded,
                          size: 16, color: p.accent),
                      const SizedBox(width: 8),
                      Text(
                        '${date.day} ${_months[date.month - 1]} ${date.year}',
                        style:
                            AppType.numeric(p.textPrimary, size: 14, weight: 650),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  await controller.createEvent({
                    'name': nameCtrl.text.trim().isEmpty
                        ? 'Race Event'
                        : nameCtrl.text.trim(),
                    'date': date.toIso8601String().substring(0, 10),
                    'distanceKm': double.tryParse(distCtrl.text.trim()) ?? 10.0,
                    'targetMin': int.tryParse(targetCtrl.text.trim()),
                  });
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Save event'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadinessBody extends StatelessWidget {
  final HealthAnalytics analytics;
  const _ReadinessBody({required this.analytics});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final score = analytics.readinessScore;
    final hasData = score != null;
    final s = score ?? 0;
    final tone = !hasData
        ? p.textMuted
        : analytics.readinessLabel.toLowerCase() == 'low' || s < 50
            ? p.highlight
            : s >= 75
                ? p.good
                : p.accent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Readiness & recovery',
                  style: AppType.cardTitle(p.textPrimary)),
            ),
            ZenBadge(analytics.readinessLabel, color: tone),
          ],
        ),
        const SizedBox(height: 14),
        if (!hasData)
          Text(
            'Wear the band overnight to unlock readiness.',
            style: AppType.body(p.textMuted, size: 13),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ZenHero('$s', size: 38),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text('of 100', style: AppType.caption(p.textMuted)),
              ),
            ],
          ),
        const SizedBox(height: 14),
        for (final c in analytics.components.take(4))
          _ImpactRow(name: c.name, detail: c.detail, impact: c.impact),
        const SizedBox(height: 4),
        ZenDisclosure(
          embedded: true,
          initiallyOpen: false,
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Why this score', style: AppType.rowTitle(p.textPrimary)),
              const SizedBox(height: 2),
              Text('Drivers, baselines and definitions',
                  style: AppType.caption(p.textMuted, size: 12)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final ins in analytics.insights)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: ins.level == 'warn'
                                ? p.highlight
                                : ins.level == 'good'
                                    ? p.good
                                    : p.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(
                              text: '${ins.title}. ',
                              style: AppType.body(p.textPrimary, size: 13)
                                  .copyWith(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text: ins.detail,
                              style: AppType.body(p.textSecondary, size: 13),
                            ),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
              _BaselineGrid(baselines: analytics.baselines),
              const SizedBox(height: 12),
              _Definition(
                term: 'ACWR',
                text:
                    'Acute:chronic workload ratio — 7-day load divided by the 28-day average. Above 1.5 is a spike; below 0.8 is detraining.',
              ),
              _Definition(
                term: 'Readiness',
                text:
                    'Sleep, SpO2 and training load combined into one 0–100 score. Below 50 favours rest.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ImpactRow extends StatelessWidget {
  final String name;
  final String detail;
  final int impact;
  const _ImpactRow({
    required this.name,
    required this.detail,
    required this.impact,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tone = impact < 0 ? p.highlight : impact > 0 ? p.good : p.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppType.rowTitle(p.textPrimary)),
                const SizedBox(height: 1),
                Text(detail, style: AppType.caption(p.textMuted, size: 12)),
              ],
            ),
          ),
          Text(
            '${impact > 0 ? '+' : ''}$impact',
            style: AppType.numeric(tone, size: 14, weight: 700),
          ),
        ],
      ),
    );
  }
}

class _BaselineGrid extends StatelessWidget {
  final Map<String, dynamic> baselines;
  const _BaselineGrid({required this.baselines});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final entries = <({String label, String value})>[
      if (baselines['avgSteps7d'] != null)
        (label: 'Steps 7d avg', value: grouped(baselines['avgSteps7d'] as int)),
      if (baselines['avgSteps28d'] != null)
        (label: 'Steps 28d avg', value: grouped(baselines['avgSteps28d'] as int)),
      if (baselines['restingHr7d'] != null || baselines['rhr7d'] != null)
        (
          label: 'Resting HR',
          value: '${baselines['rhr7d'] ?? baselines['restingHr7d']} bpm'
        ),
      if (baselines['spo2Avg7d'] != null)
        (label: 'SpO2 7d avg', value: '${baselines['spo2Avg7d']}%'),
      if (baselines['sleepMinutes7d'] != null)
        (
          label: 'Sleep 7d total',
          value: durationLabel(baselines['sleepMinutes7d'] as int)
        ),
      if (baselines['acwr'] != null)
        (label: 'ACWR', value: '${baselines['acwr']}'),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i += 2)
            Padding(
              padding: EdgeInsets.only(bottom: i + 2 < entries.length ? 12 : 0),
              child: Row(
                children: [
                  Expanded(child: _cell(context, entries[i].label, entries[i].value)),
                  if (i + 1 < entries.length)
                    Expanded(
                      child: _cell(
                          context, entries[i + 1].label, entries[i + 1].value),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, String label, String value) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.caption(p.textMuted, size: 11.5)),
        const SizedBox(height: 2),
        Text(value, style: AppType.numeric(p.textPrimary, size: 14, weight: 650)),
      ],
    );
  }
}

class _Definition extends StatelessWidget {
  final String term;
  final String text;
  const _Definition({required this.term, required this.text});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: RichText(
        text: TextSpan(children: [
          TextSpan(
            text: '$term  ',
            style: AppType.label(p.textSecondary, size: 12),
          ),
          TextSpan(
            text: text,
            style: AppType.body(p.textMuted, size: 12.5),
          ),
        ]),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final String unit;
  final List<int> series;
  final VoidCallback onTap;

  const _MetricRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    required this.series,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: p.textSecondary),
            const SizedBox(width: 12),
            Text(label, style: AppType.rowTitle(p.textPrimary)),
            const Spacer(),
            SizedBox(
              width: 54,
              height: 20,
              child: ZenSparkline(values: series, color: p.textMuted),
            ),
            const SizedBox(width: 12),
            Text(
              value ?? '—',
              style: AppType.numeric(
                value == null ? p.textMuted : p.textPrimary,
                size: 15,
                weight: 680,
              ),
            ),
            if (value != null && unit.isNotEmpty) ...[
              const SizedBox(width: 2),
              Text(unit, style: AppType.caption(p.textMuted, size: 11.5)),
            ],
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 19, color: p.textMuted),
          ],
        ),
      ),
    );
  }
}

class _PhysiologyCard extends StatelessWidget {
  final HealthAnalytics analytics;
  final BandController controller;
  const _PhysiologyCard({required this.analytics, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ph = analytics.physiology;
    if (ph.isEmpty) {
      return const ZenEmpty(
        icon: Icons.monitor_heart_outlined,
        title: 'Not enough data',
        message: 'A few more days of heart rate and sleep unlock VO2 max and form.',
      );
    }

    final zones = [
      for (final v in (ph['karvonenZones'] as List?) ?? const [])
        (v as num).toInt(),
    ];
    final zoneMinutes =
        (ph['zoneMinutes'] as Map?)?.cast<String, dynamic>() ?? const {};
    final minutes = [
      for (final k in const ['z1', 'z2', 'z3', 'z4', 'z5'])
        (zoneMinutes[k] as num?)?.toInt() ?? 0,
    ];
    final formLabel = '${ph['formLabel'] ?? 'Optimal'}';
    final fatigued = formLabel.toLowerCase() == 'fatigued' ||
        ((ph['tsb'] as num?)?.toInt() ?? 0) < -20;

    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('VO2 max & form',
                    style: AppType.cardTitle(p.textPrimary)),
              ),
              ZenBadge(
                '$formLabel · TSB ${ph['tsb'] ?? 0}',
                color: fatigued ? p.highlight : p.accent,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ZenHero('${ph['vo2Max'] ?? '—'}', unit: 'ml/kg/min', size: 36),
              const Spacer(),
              ZenStat('${ph['rhr'] ?? '—'}', 'resting'),
              const SizedBox(width: 14),
              ZenStat('${ph['hrMax'] ?? '—'}', 'max'),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: p.fill,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(child: ZenStat('${ph['atl7d'] ?? 0}', 'ATL 7d', align: CrossAxisAlignment.start)),
                Expanded(child: ZenStat('${ph['ctl28d'] ?? 0}', 'CTL 28d', align: CrossAxisAlignment.start)),
                Expanded(
                  child: ZenStat(
                    '${ph['tsb'] ?? 0}',
                    'TSB',
                    align: CrossAxisAlignment.start,
                    valueColor: fatigued ? p.highlight : p.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ZenDisclosure(
            embedded: true,
            header: Text('What ATL, CTL and TSB mean',
                style: AppType.caption(p.textSecondary, size: 12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Definition(
                  term: 'ATL',
                  text:
                      'Acute training load — 7-day exponential average of workout load.',
                ),
                _Definition(
                  term: 'CTL',
                  text:
                      'Chronic training load — 28-day average; your fitness base.',
                ),
                _Definition(
                  term: 'TSB',
                  text:
                      'Training stress balance = CTL − ATL. Negative means fatigued; positive means fresh.',
                ),
              ],
            ),
          ),
          if (zones.length == 6) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Text('Karvonen HR zones',
                    style: AppType.caption(p.textSecondary)),
                const Spacer(),
                Text(
                  '${zones.first}–${zones.last} bpm',
                  style: AppType.caption(p.textMuted, size: 11.5),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 10,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < 5; i++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: i < 4 ? 2 : 0),
                          child: ColoredBox(color: Brand.zoneTones[i]),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < 5; i++)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Z${i + 1}',
                            style: AppType.label(p.textSecondary, size: 11.5)),
                        const SizedBox(height: 1),
                        Text(
                          '${zones[i]}–${zones[i + 1]}',
                          style: AppType.numeric(p.textMuted, size: 10.5, weight: 560),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ZenDisclosure(
              embedded: true,
              header: Text('Time in zone · 7d',
                  style: AppType.label(p.textSecondary, size: 12.5)),
              child: ZenBarChart(
                bars: [
                  for (var i = 0; i < 5; i++)
                    (label: 'Z${i + 1}', value: minutes[i]),
                ],
                colors: Brand.zoneTones,
                height: 96,
                format: (v) => '${v}m',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _applyZones(context, zones),
                icon: const Icon(Icons.upload_rounded, size: 16),
                label: const Text('Apply to band'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _applyZones(BuildContext context, List<int> zones) async {
    await controller.updateHrZones(zones);
    await controller.pushHrZones();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('HR zones applied: $zones')),
    );
  }
}

class _PredictionsCard extends StatelessWidget {
  final HealthAnalytics analytics;
  const _PredictionsCard({required this.analytics});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pr = analytics.predictions;
    if (pr.isEmpty) return const SizedBox.shrink();
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Race predictions',
                    style: AppType.cardTitle(p.textPrimary)),
              ),
              Text('Riegel · VO2',
                  style: AppType.caption(p.textMuted, size: 11.5)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _tile(context, '5K', '${pr['t5k'] ?? '—'}')),
              Expanded(child: _tile(context, '10K', '${pr['t10k'] ?? '—'}')),
              Expanded(child: _tile(context, '21.1K', '${pr['tHalf'] ?? '—'}')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, String label, String value) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.caption(p.textMuted, size: 11.5)),
        const SizedBox(height: 4),
        Text(value, style: AppType.numeric(p.textPrimary, size: 20, weight: 720)),
      ],
    );
  }
}

class _EventsCard extends StatelessWidget {
  final HealthAnalytics analytics;
  final VoidCallback onAdd;
  final Future<void> Function(String id) onDelete;

  const _EventsCard({
    required this.analytics,
    required this.onAdd,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final events = analytics.events;
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Events & races',
                    style: AppType.cardTitle(p.textPrimary)),
              ),
              ZenActionPill(
                icon: Icons.add_rounded,
                label: 'Add event',
                onPressed: onAdd,
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (events.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Add an upcoming race to see its countdown and predicted finish.',
                style: AppType.body(p.textMuted, size: 13),
              ),
            ),
          for (final ev in events)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  ZenBadge('${ev['daysLeft']}d', color: p.highlight),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${ev['name']} · ${ev['distanceKm']} km',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.rowTitle(p.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${ev['date']} · predicted ${ev['predictedTime']}'
                          '${ev['targetMin'] != null ? ' · goal ${ev['targetMin']}m' : ''}',
                          style: AppType.caption(p.textMuted, size: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close_rounded, size: 18, color: p.textMuted),
                    onPressed: () => onDelete(ev['id'].toString()),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
