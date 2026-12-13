import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/app_clock.dart';
import '../data/band_controller.dart';
import '../data/health_api.dart';
import 'design/app_colors.dart';
import 'design/app_copy.dart';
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
    final lastHr = latestHrReading(controller);
    final lastSpo2 = latestSpo2Reading(controller);
    final stress = recentStress(controller);
    final hrv = recentHrv(controller);
    final sleep = sleepStages(controller);
    final analytics = controller.healthAnalytics;
    final sleepEfficiency =
        (analytics?.baselines['sleepEfficiency'] as num?)?.toInt();
    final now = appNow();
    final bottomClear = 64.0 + MediaQuery.paddingOf(context).bottom + 36.0;

    void open(HealthMetric m) => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MetricDetailScreen(controller: controller, metric: m),
          ),
        );

    return RefreshIndicator(
      color: p.accent,
      edgeOffset: 0,
      displacement: 12,
      onRefresh: () async {
        if (controller.stage == HandshakeStage.connected) {
          await controller.syncNow();
        } else {
          await controller.refreshFromServer();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottomClear),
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
                Row(
                  children: [
                    Text('Steps & daily activity',
                        style: AppType.cardTitle(p.textPrimary)),
                    const Spacer(),
                    if (steps.steps == 0 &&
                        (analytics?.daily.isNotEmpty ?? false))
                      ZenBadge('7D', color: p.accent),
                  ],
                ),
                const SizedBox(height: 12),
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
                const SizedBox(height: 14),
                if (steps.steps == 0 &&
                    (analytics?.daily.isNotEmpty ?? false)) ...[
                  ZenBarChart(
                    bars: () {
                      final byDay = {
                        for (final d in analytics!.daily) '${d['day']}': d
                      };
                      final anchor = DateTime.tryParse(
                              '${analytics.daily.last['day']}') ??
                          appNow();
                      final start = DateTime(anchor.year, anchor.month, anchor.day)
                          .subtract(const Duration(days: 6));
                      return [
                        for (var i = 0; i < 7; i++)
                          () {
                            final dt = start.add(Duration(days: i));
                            final ymd =
                                '${dt.year.toString().padLeft(4, '0')}-'
                                '${dt.month.toString().padLeft(2, '0')}-'
                                '${dt.day.toString().padLeft(2, '0')}';
                            return (
                              label:
                                  '${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}',
                              value: (byDay[ymd]?['steps'] as num?)?.toInt() ?? 0,
                            );
                          }(),
                      ];
                    }(),
                    height: 144,
                    color: p.accent,
                    format: (v) => grouped(v),
                  ),
                ] else ...[
                  ZenChart(
                    values: stepSeries,
                    labels: stepClock,
                    height: 152,
                    scrollable: true,
                    pointWidth: 18,
                    zeroBased: true,
                    format: (v) => '$v steps',
                    emptyLabel: 'No step readings yet today',
                  ),
                  if (peakSteps > 0) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'Peak ${grouped(peakSteps)} · $peakClock',
                        style: AppType.caption(p.textMuted, size: 11.5),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Readiness & recovery ───────────────────────────────────────
          if (analytics != null)
            ZenCard(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
              heroGlow: analytics.readinessScore == null
                  ? null
                  : (analytics.readinessScore! < 50
                      ? p.highlight
                      : analytics.readinessScore! >= 75
                          ? p.good
                          : p.accent),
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
                  sleep.asleep == 0
                      ? 'No sleep stages synced yet'
                      : sleepStagesAreStale(controller)
                          ? 'Stages from ' +
                              sleepStagesDateLabel(controller) +
                              ' - last night has not synced. Tap for the timeline.'
                          : (sleepEfficiency != null
                              ? sleepEfficiency.toString() +
                                  '% efficiency - tap for the full stage timeline'
                              : 'Tap for the full stage timeline'),
                  style: AppType.caption(p.textMuted, size: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Vitals now ─────────────────────────────────────────────────
          ZenSectionHeader('Vitals', subtitle: 'Latest & range'),
          ZenGroup(
            children: [
              _MetricRow(
                icon: Icons.favorite_border_rounded,
                label: 'Heart rate',
                subtitle: lastHr != null
                    ? '${lastHr.whenLabel}${hr.length >= 2 ? ' · ${hr.reduce((a, b) => a < b ? a : b)}–${hr.reduce((a, b) => a > b ? a : b)} bpm' : ''}'
                    : null,
                value: lastHr == null ? null : '${lastHr.value}',
                unit: 'bpm',
                series: hr,
                onTap: () => open(HealthMetric.heartRate),
              ),
              _MetricRow(
                icon: Icons.water_drop_outlined,
                label: 'Blood oxygen',
                subtitle: lastSpo2 != null
                    ? '${lastSpo2.whenLabel}${spo2.length >= 2 ? ' · Nadir ${spo2.reduce((a, b) => a < b ? a : b)}%' : ''}'
                    : null,
                value: lastSpo2 == null ? null : '${lastSpo2.value}',
                unit: '%',
                series: spo2,
                onTap: () => open(HealthMetric.spo2),
              ),
              _MetricRow(
                icon: Icons.bolt_outlined,
                label: 'Stress',
                subtitle: stress.length >= 2
                    ? '${stress.reduce((a, b) => a < b ? a : b)}–${stress.reduce((a, b) => a > b ? a : b)} · avg ${(stress.reduce((a, b) => a + b) / stress.length).round()}'
                    : null,
                value: stress.isEmpty ? null : '${stress.last}',
                unit: '',
                series: stress,
                onTap: () => open(HealthMetric.stress),
              ),
              _MetricRow(
                icon: Icons.timeline_rounded,
                label: 'HRV',
                subtitle: hrv.length >= 2
                    ? '${hrv.reduce((a, b) => a < b ? a : b)}–${hrv.reduce((a, b) => a > b ? a : b)} ms · avg ${(hrv.reduce((a, b) => a + b) / hrv.length).round()}'
                    : null,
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
                    ZenPmcChart(
                        series: controller.pmcSnapshot!.series,
                        simple: controller.simpleMode),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ZenCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                            controller.label('Nocturnal RHR corridor',
                                'Resting heart rate at night'),
                            style: AppType.cardTitle(p.textPrimary)),
                        const Spacer(),
                        ZenBadge(controller.label('60d SWC', '60d normal range'),
                            color: p.good),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ZenCorridorChart(
                        series: controller.pmcSnapshot!.series,
                        simple: controller.simpleMode),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Builder(builder: (_) {
                final series = controller.pmcSnapshot!.series;
                final rdyVals = <int>[];
                final rdyLabels = <String>[];
                final vo2Vals = <int>[];
                final vo2Labels = <String>[];
                for (final d in series) {
                  final rawDate = '${d['date'] ?? ''}';
                  final parts = rawDate.split('-');
                  final lbl = parts.length == 3
                      ? '${parts[1]}/${parts[2]}'
                      : rawDate;
                  final r = (d['readiness'] as Map?)?['score'];
                  if (r is num) {
                    rdyVals.add(r.round());
                    rdyLabels.add(lbl);
                  }
                  final v = (d['fitness'] as Map?)?['effective_vo2max_30d'];
                  if (v is num && v > 0) {
                    vo2Vals.add((v * 10).round());
                    vo2Labels.add(lbl);
                  }
                }
                if (rdyVals.length < 2 && vo2Vals.length < 2) {
                  return const SizedBox.shrink();
                }
                return Column(
                  children: [
                    if (rdyVals.length >= 2) ...[
                      ZenCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text('Readiness history',
                                    style: AppType.cardTitle(p.textPrimary)),
                                const Spacer(),
                                ZenBadge('${rdyVals.length}d', color: p.accent),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ZenChart(
                              values: rdyVals,
                              labels: rdyLabels,
                              height: 150,
                              scrollable: true,
                              color: p.accent,
                              format: (v) => '$v / 100',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (vo2Vals.length >= 2) ...[
                      ZenCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                    controller.simpleMode
                                        ? 'Running level history'
                                        : 'Effective VO2max history',
                                    style: AppType.cardTitle(p.textPrimary)),
                                const Spacer(),
                                ZenBadge('${vo2Vals.length}d',
                                    color: p.chartPace),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ZenChart(
                              values: vo2Vals,
                              labels: vo2Labels,
                              height: 150,
                              scrollable: true,
                              color: p.chartPace,
                              // Series is stored x10 so the plot keeps one
                              // decimal; label the axis in real ml/kg.
                              axisFormat: (t) => (t / 10).toStringAsFixed(1),
                              format: (v) => controller.simpleMode
                                  ? (v / 10).toStringAsFixed(1)
                                  : '${(v / 10).toStringAsFixed(1)} ml/kg',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ],
                );
              }),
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
            _PeriodComparisonCard(analytics: analytics),
            const SizedBox(height: 14),
            _PhysiologyCard(analytics: analytics, controller: controller),
            const SizedBox(height: 14),
            _PredictionsCard(analytics: analytics, controller: controller),
            const SizedBox(height: 14),
            _PercentilesCard(controller: controller),
            const SizedBox(height: 14),
            _EventsCard(
              analytics: analytics,
              controller: controller,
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
    final timeCtrl = TextEditingController();
    final paceCtrl = TextEditingController();
    var priority = 'A';
    var date = DateTime.now().add(const Duration(days: 21));
    final p = context.palette;
    final form = unifiedRunningForm(controller);

    int? parseClock(String raw) {
      final parts = raw.trim().split(':').map((x) => x.trim()).toList();
      if (parts.isEmpty || parts.any((x) => int.tryParse(x) == null)) return null;
      final nums = parts.map(int.parse).toList();
      if (nums.length == 3) return nums[0] * 3600 + nums[1] * 60 + nums[2];
      if (nums.length == 2) return nums[0] * 60 + nums[1];
      if (nums.length == 1) return nums[0] * 60;
      return null;
    }

    int? parsePace(String raw) {
      final m = RegExp(r"^(\d+)[:' ](\d{1,2})").firstMatch(raw.trim());
      if (m == null) {
        final min = int.tryParse(raw.trim());
        return min == null ? null : min * 60;
      }
      return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
    }

    double kmValue() => double.tryParse(distCtrl.text.trim()) ?? 0;

    void syncFromTime() {
      final t = parseClock(timeCtrl.text);
      final km = kmValue();
      if (t != null && km > 0) {
        paceCtrl.text = AppCopy.paceLabel((t / km).round()).replaceAll('/km', '');
      }
    }

    void syncFromPace() {
      final pace = parsePace(paceCtrl.text);
      final km = kmValue();
      if (pace != null && km > 0) {
        timeCtrl.text = AppCopy.clock((pace * km).round());
      }
    }

    String predictedHint() {
      final km = kmValue();
      final raw = km > 15
          ? form.p21k
          : km > 7
              ? form.p10k
              : form.p5k;
      if (raw == null || raw.isEmpty) return 'No fitness prediction yet';
      return 'Predicted ' + (km > 15 ? 'half ' : km > 7 ? '10K ' : '5K ') + raw;
    }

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
                    onChanged: (_) => setLocal(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ZenField(
                    controller: timeCtrl,
                    label: 'Target time (h:mm:ss)',
                    keyboardType: TextInputType.datetime,
                    onChanged: (_) => setLocal(syncFromTime),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ZenField(
              controller: paceCtrl,
              label: 'or aimed pace (6\'24\")',
              keyboardType: TextInputType.text,
              onChanged: (_) => setLocal(syncFromPace),
            ),
            const SizedBox(height: 6),
            Text(predictedHint(), style: AppType.caption(p.textMuted, size: 11)),
            const SizedBox(height: 12),
            Text('Priority', style: AppType.label(p.textSecondary, size: 12)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final pr in const ['A', 'B', 'C'])
                  ChoiceChip(
                    label: Text('$pr race',
                        style: AppType.caption(
                            priority == pr ? p.textPrimary : p.textMuted,
                            size: 11)),
                    selected: priority == pr,
                    onSelected: (_) => setLocal(() => priority = pr),
                  ),
              ],
            ),
            const SizedBox(height: 12),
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
                    lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
                  );
                  if (picked != null) setLocal(() => date = picked);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today_rounded, size: 16, color: p.accent),
                      const SizedBox(width: 8),
                      Text(
                        '${date.day} ${_months[date.month - 1]} ${date.year}',
                        style: AppType.numeric(p.textPrimary, size: 14, weight: 650),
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
                  final km = kmValue();
                  final target = parseClock(timeCtrl.text) ??
                      (parsePace(paceCtrl.text) != null && km > 0
                          ? (parsePace(paceCtrl.text)! * km).round()
                          : null);
                  await controller.createEvent({
                    'name': nameCtrl.text.trim().isEmpty
                        ? 'Race Event'
                        : nameCtrl.text.trim(),
                    'date': date.toIso8601String().substring(0, 10),
                    'distanceKm': km > 0 ? km : 10.0,
                    if (target != null && target > 0) 'target_time_s': target,
                    if (target != null && target > 0) 'targetMin': (target / 60).round(),
                    'priority': priority,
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
        else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ZenHero('$s', size: 42),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('of 100', style: AppType.caption(p.textMuted)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Horizontal gradient score bar (0 -> 100) with glowing indicator dot
          LayoutBuilder(
            builder: (_, box) {
              final frac = (s / 100.0).clamp(0.0, 1.0);
              final dotX = (frac * box.maxWidth).clamp(7.0, math.max(7.0, box.maxWidth - 7.0));
              return SizedBox(
                height: 16,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 6,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: const LinearGradient(
                          colors: [
                            Brand.coralDark,
                            Brand.goldDark,
                            Brand.tealDark,
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: dotX - 7,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: p.card,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: tone.withValues(alpha: 0.55),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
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

  final String? subtitle;

  const _MetricRow({
    required this.icon,
    required this.label,
    this.subtitle,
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppType.rowTitle(p.textPrimary)),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.numeric(p.textMuted, size: 10.5, weight: 540),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 58,
              height: 22,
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

/// Apple Health-style Highlights comparison capsules (7-day vs 28-day baseline).
class _PeriodComparisonCard extends StatelessWidget {
  final HealthAnalytics analytics;
  const _PeriodComparisonCard({required this.analytics});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final b = analytics.baselines;
    final s7 = (b['avgSteps7d'] as num?)?.toDouble();
    final s28 = (b['avgSteps28d'] as num?)?.toDouble();
    final rhr7 = (b['rhr7d'] as num?)?.toDouble();
    final rhr28 = (b['rhr28d'] as num?)?.toDouble();
    if (s7 == null && rhr7 == null) return const SizedBox.shrink();

    Widget pair(
      String title,
      double cur,
      double base,
      String unit,
      Color accent, {
      bool lowerIsBetter = false,
    }) {
      final top = (cur > base ? cur : base) * 1.18;
      final safeTop = top <= 0 ? 1.0 : top;
      final diff = cur - base;
      final good = lowerIsBetter ? diff <= 0 : diff >= 0;
      final pct = base > 0 ? ((diff / base) * 100).round() : 0;
      final isSteady = pct == 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: AppType.label(p.textSecondary, size: 12)),
              const Spacer(),
              if (base > 0)
                ZenBadge(
                  isSteady ? 'Steady · 0%' : '${diff >= 0 ? '+' : ''}$pct% vs 28d',
                  color: isSteady ? p.textMuted : (good ? p.good : p.highlight),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _capsule(context, 'Last 7d', cur, safeTop, unit, accent, true),
          const SizedBox(height: 6),
          _capsule(context, '28d avg', base, safeTop, unit, p.textMuted, false),
        ],
      );
    }

    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Highlights · 7d vs 28d',
              style: AppType.cardTitle(p.textPrimary)),
          const SizedBox(height: 12),
          if (s7 != null && s28 != null && (s7 > 0 || s28 > 0))
            pair('Daily steps', s7, s28, 'steps/d', p.accent),
          if (s7 != null &&
              s28 != null &&
              (s7 > 0 || s28 > 0) &&
              rhr7 != null &&
              rhr28 != null)
            const SizedBox(height: 16),
          if (rhr7 != null && rhr28 != null)
            pair('Resting HR', rhr7, rhr28, 'bpm', Brand.skyDark,
                lowerIsBetter: true),
        ],
      ),
    );
  }

  Widget _capsule(
    BuildContext context,
    String label,
    double value,
    double maxVal,
    String unit,
    Color color,
    bool primary,
  ) {
    final p = context.palette;
    final frac = (value / maxVal).clamp(0.08, 0.92);
    return Row(
      children: [
        SizedBox(
          width: 54,
          child: Text(label, style: AppType.caption(p.textMuted, size: 11)),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) => Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: box.maxWidth * frac,
                height: 12,
                decoration: BoxDecoration(
                  color: primary ? color : p.fill,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 84,
          child: Text(
            '${grouped(value.round())} $unit',
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.numeric(
              primary ? p.textPrimary : p.textMuted,
              size: 11.5,
              weight: primary ? 700 : 560,
            ),
          ),
        ),
      ],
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

    final form = unifiedRunningForm(controller);
    final zones = controller.hrZones.length == 6
        ? controller.hrZones
        : [
            for (final v in (ph['karvonenZones'] as List?) ?? const [])
              (v as num).toInt(),
          ];
    final zoneMinutes = ((ph['zoneMinutes7d'] ?? ph['zoneMinutes']) as Map?)
            ?.cast<String, dynamic>() ??
        const {};
    final minutes = [
      for (final k in const ['z1', 'z2', 'z3', 'z4', 'z5'])
        (zoneMinutes[k] as num?)?.toInt() ?? 0,
    ];
    final fatigued =
        form.formLabel.toLowerCase() == 'fatigued' || form.tsb < -10;
    final hrMax = zones.length == 6 ? zones.last : (ph['hrMax'] ?? '—');

    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(controller.label('VO2 max & form', 'Effort & freshness'),
                        style: AppType.cardTitle(p.textPrimary)),
                    Text(form.sourceLabel,
                        style: AppType.caption(p.textMuted, size: 11)),
                  ],
                ),
              ),
              ZenBadge(
                '${form.formLabel} · ${controller.label('TSB', 'Freshness')} ${form.tsb}',
                color: fatigued ? p.highlight : p.accent,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ZenHero(
                form.vo2 == null ? '—' : form.vo2!.toStringAsFixed(1),
                unit: controller.simpleMode ? null : form.vo2Unit,
                size: 36,
              ),
              const Spacer(),
              ZenStat('${ph['rhr'] ?? '—'}', 'resting'),
              const SizedBox(width: 14),
              ZenStat('$hrMax', 'max'),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: p.fill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                    child: ZenStat('${form.atl}', controller.label('ATL 7d', 'Fatigue'),
                        align: CrossAxisAlignment.start)),
                Expanded(
                    child: ZenStat('${form.ctl}', controller.label('CTL 28d', 'Fitness'),
                        align: CrossAxisAlignment.start)),
                Expanded(
                  child: ZenStat(
                    '${form.tsb}',
                    controller.label('TSB', 'Freshness'),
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
            header: Text(
                controller.label('What ATL, CTL and TSB mean',
                    'What these three numbers mean'),
                style: AppType.caption(p.textSecondary, size: 12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Definition(
                  term: controller.label('ATL', 'Fatigue'),
                  text: controller.label(
                      'Acute training load — 7-day exponential average of workout load.',
                      'How hard the last 7 days have been.'),
                ),
                _Definition(
                  term: controller.label('CTL', 'Fitness'),
                  text: controller.label(
                      'Chronic training load — 28-day average; your fitness base.',
                      'How much training you carry from the last 4 weeks.'),
                ),
                _Definition(
                  term: controller.label('TSB', 'Freshness'),
                  text: controller.label(
                      'Training stress balance = CTL − ATL. Negative means fatigued; positive means fresh.',
                      'Fitness minus fatigue. Negative means tired, positive means fresh.'),
                ),
              ],
            ),
          ),
          if (zones.length == 6) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Text(controller.label('Karvonen HR zones', 'Heart rate zones'),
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
              child: minutes.every((m) => m == 0)
                  ? Text(
                      'No heart-rate minutes recorded this week yet.',
                      style: AppType.caption(p.textMuted, size: 11.5),
                    )
                  : ZenBarChart(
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

/// Fitness percentile report. All percentile math runs on hua-node against
/// published reference tables (FRIEND 2015, NHMS 2023, RunRepeat deciles);
/// the app only formats the result and says where each number came from.
class _PercentilesCard extends StatefulWidget {
  final BandController controller;
  const _PercentilesCard({required this.controller});

  @override
  State<_PercentilesCard> createState() => _PercentilesCardState();
}

class _PercentilesCardState extends State<_PercentilesCard> {
  Future<Map<String, dynamic>?>? _future;
  int _seenRevision = -1;

  @override
  void initState() {
    super.initState();
    _seenRevision = widget.controller.dataRevision.value;
    widget.controller.dataRevision.addListener(_onDataRevision);
    _start();
  }

  void _onDataRevision() {
    if (!mounted) return;
    if (widget.controller.dataRevision.value == _seenRevision) return;
    _seenRevision = widget.controller.dataRevision.value;
    setState(_start);
  }

  void _start() {
    final api = widget.controller.api;
    _future = api == null
        ? null
        : api.percentiles(widget.controller.pairedMac ?? 'default');
  }

  @override
  void dispose() {
    widget.controller.dataRevision.removeListener(_onDataRevision);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ZenCard(
      child: FutureBuilder<Map<String, dynamic>?>(
        future: _future,
        builder: (context, snap) {
          final data = snap.data;
          if (snap.connectionState == ConnectionState.waiting) {
            return Text('Loading percentiles...',
                style: AppType.caption(p.textMuted, size: 12));
          }
          if (data == null) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Percentiles', style: AppType.cardTitle(p.textPrimary)),
                const SizedBox(height: 6),
                Text('Server unreachable; percentile math runs on hua-node.',
                    style: AppType.caption(p.textMuted, size: 11.5)),
              ],
            );
          }
          final demo =
              (data['demographics'] as Map?)?.cast<String, dynamic>() ?? const {};
          final metrics =
              (data['metrics'] as Map?)?.cast<String, dynamic>() ?? const {};
          final rows = <Widget>[];
          for (final entry in metrics.entries) {
            final m = (entry.value as Map?)?.cast<String, dynamic>() ?? const {};
            final intl =
                (m['international'] as Map?)?.cast<String, dynamic>() ?? const {};
            final label = switch (entry.key) {
              'vo2max' => 'VO2max',
              'bmi' => 'BMI',
              'speed_5k' => '5K speed',
              'speed_10k' => '10K speed',
              'speed_hm' => 'Half marathon',
              _ => entry.key,
            };
            final unit = (m['unit'] ?? '').toString();
            final value = m['value'];
            final simpleCard = widget.controller.simpleMode;
            final shown = unit == 's'
                ? _hhmmss((value as num?)?.toInt())
                : simpleCard
                    ? '$value'
                    : '$value $unit';
            final intlPct = intl['percentile'];
            rows.add(Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(label,
                            style: AppType.label(p.textPrimary, size: 13)),
                      ),
                      Text(shown,
                          style: AppType.numeric(p.textPrimary,
                              size: 14, weight: 700)),
                    ],
                  ),
                  if (intlPct != null) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: ZenPercentileBar(
                            fraction: (intlPct as num).clamp(0, 100) / 100,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 92,
                          child: Text(
                            '${(intlPct).round()}% ${label == 'VO2max' ? 'higher' : 'faster'}',
                            textAlign: TextAlign.right,
                            style: AppType.caption(p.textMuted, size: 10),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ));
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Percentiles',
                        style: AppType.cardTitle(p.textPrimary)),
                  ),
                  Text(
                    [
                      if (demo['age'] != null) '${demo['age']}y',
                      if (demo['sex'] != null) '${demo['sex']}',
                      if (demo['bmi'] != null) 'BMI ${demo['bmi']}',
                    ].join(' · '),
                    style: AppType.caption(p.textMuted, size: 11),
                  ),
                ],
              ),
              if (demo['height_cm'] == null || demo['weight_kg'] == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Add height, weight and birth year in Settings for full demographics.',
                    style: AppType.caption(p.textMuted, size: 11),
                  ),
                ),
              ...rows,
              const SizedBox(height: 10),
              Text(
                'Sources: FRIEND 2015 (US adults, CPX), RunRepeat deciles (race finishers), NHMS 2023 (BMI bands). '
                'No Malaysian VO2max or race-time distributions exist, so those local percentiles stay blank.',
                style: AppType.caption(p.textMuted, size: 10),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (ctx) => Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      child: Text(
                        'Percentiles compare you with different populations. '
                        'FRIEND 2015 = US adults measured by CPX. RunRepeat = race '
                        'finishers (35M results). NHMS 2023 = Malaysian adult BMI bands. '
                        'No Malaysian VO2max or race-time distribution is published, '
                        'so those local percentiles stay blank. FRIEND and VO2max maths '
                        'are peer-reviewed; RunRepeat is race data, not a lab test.',
                        style: AppType.body(p.textSecondary, size: 12.5),
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.info_outline_rounded, size: 14),
                  label: Text(widget.controller.simpleMode ? 'How this works' : 'Sources',
                      style: AppType.caption(p.textMuted, size: 10.5)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }


  String _hhmmss(int? sec) {
    if (sec == null || sec <= 0) return '—';
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _PredictionsCard extends StatelessWidget {
  final HealthAnalytics analytics;
  final BandController controller;
  const _PredictionsCard({required this.analytics, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final form = unifiedRunningForm(controller);
    if (form.p5k == null && form.p10k == null && form.p21k == null) {
      return const SizedBox.shrink();
    }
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
              Text(form.sourceLabel,
                  style: AppType.caption(p.textMuted, size: 11.5)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _tile(context, '5K', form.p5k ?? '—')),
              Expanded(child: _tile(context, '10K', form.p10k ?? '—')),
              Expanded(child: _tile(context, '15K', form.p15k ?? '—')),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            controller.label(
                'Daniels VDOT equivalents; Riegel 1.06-1.08 cross-check.',
                'Predicted race times from your recent runs.',
              ),
            style: AppType.caption(p.textMuted, size: 10.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _tile(context, '21.1K', form.p21k ?? '—')),
              Expanded(child: _tile(context, '42.2K', form.p42k ?? '—')),
              Expanded(
                child: _tile(
                  context,
                  controller.label('VDOT', 'Running level'),
                  form.vdot != null ? form.vdot!.toStringAsFixed(1) : '—',
                ),
              ),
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
  final BandController controller;
  final VoidCallback onAdd;
  final Future<void> Function(String id) onDelete;

  const _EventsCard({
    required this.analytics,
    required this.controller,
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
            () {
              final distKm = (ev['distanceKm'] as num?)?.toDouble();
              final pred = unifiedPredictionForKm(controller, distKm) ??
                  '${ev['predictedTime'] ?? '—'}';
              final targetMin = (ev['targetMin'] as num?)?.toInt();
              return Padding(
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
                            '${ev['date']} · predicted $pred'
                            '${targetMin != null ? ' · goal ${durationLabel(targetMin)}' : ''}',
                            style: AppType.caption(p.textMuted, size: 11.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: p.textMuted),
                      onPressed: () => onDelete(ev['id'].toString()),
                    ),
                  ],
                ),
              );
            }(),
        ],
      ),
    );
  }
}
