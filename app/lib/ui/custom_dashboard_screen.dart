import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';
import '../data/dashboard_prefs.dart';
import 'design/app_copy.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/zen_card.dart';
import 'health_metrics.dart';
import 'metric_detail_screen.dart';
import 'widgets/band_status_pill.dart';
import 'widgets/dashboard_customizer.dart';

/// The focal home tab: a calm, user-ordered summary. Every card is a doorway
/// into the full scientific view in Data or Activity.
class CustomDashboardScreen extends StatelessWidget {
  final BandController controller;
  final ValueChanged<int>? onOpenTab;
  final VoidCallback? onOpenConnection;

  const CustomDashboardScreen({
    super.key,
    required this.controller,
    this.onOpenTab,
    this.onOpenConnection,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: Listenable.merge([DashboardPrefs.instance, controller]),
      builder: (context, _) {
        final prefs = DashboardPrefs.instance;
        final rawCards = prefs.visibleCards;
        final eventsEmpty =
            (controller.healthAnalytics?.events ?? const []).isEmpty;
        final plansEmpty = controller.savedRunPlans.isEmpty;
        final collapseEmptyPlanAndEvent = eventsEmpty && plansEmpty;
        final cards = collapseEmptyPlanAndEvent
            ? [
                for (final c in rawCards)
                  if (c.id != 'event' && c.id != 'runplan') c,
              ]
            : rawCards;

        final bottomClear = 64.0 + MediaQuery.paddingOf(context).bottom + 36.0;
        final hasReadiness = cards.any((c) => c.id == 'readiness');
        final hasMergedForm =
            cards.any((c) => c.id == 'vo2') && cards.any((c) => c.id == 'races');
        // The merged Running form card already shows the next race countdown, so
        // the separate Next event card would print twincity twice on one screen.
        final dropEvent = hasMergedForm &&
            (controller.healthAnalytics?.events.isNotEmpty ?? false);
        final gridCards = [
          for (final c in cards)
            if (!(hasReadiness && c.id == 'readiness') &&
                !(hasMergedForm && (c.id == 'vo2' || c.id == 'races')) &&
                !(dropEvent && c.id == 'event'))
              c,
        ];

        return RefreshIndicator(
          color: p.accent,
          edgeOffset: 0,
          displacement: 12,
          onRefresh: () async {
            HapticFeedback.mediumImpact();
            await controller.syncNow();
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomClear),
            children: [
              ZenHeader(
                'Dashboard',
                subtitle: 'Your morning glance',
                actions: [
                  BandStatusPill(
                    controller: controller,
                    onOpenConnection: onOpenConnection,
                  ),
                  ZenActionPill(
                    icon: Icons.tune_rounded,
                    label: 'Edit',
                    onPressed: () => showDashboardCustomizer(context),
                  ),
                ],
              ),
              if (collapseEmptyPlanAndEvent) ...[
                _EmptyGoalsBar(onOpenTab: onOpenTab),
                const SizedBox(height: 12),
              ],
              if (hasReadiness) ...[
                _ReadinessHeroCard(
                  controller: controller,
                  onTap: () => onOpenTab?.call(1),
                ),
                const SizedBox(height: 14),
              ],
              if (hasMergedForm) ...[
                _RunningFormHeroCard(
                  controller: controller,
                  onTap: () => onOpenTab?.call(1),
                ),
                const SizedBox(height: 14),
              ],
              if (cards.isEmpty)
                ZenEmpty(
                  icon: Icons.dashboard_customize_outlined,
                  title: 'Nothing on your dashboard',
                  message: 'Pick the cards that matter and hide the rest.',
                )
              else if (prefs.bento)
                _Bento(
                  cards: gridCards,
                  controller: controller,
                  onOpenTab: onOpenTab,
                  onOpenConnection: onOpenConnection,
                )
              else
                for (final spec in gridCards)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _Card(
                      spec: spec,
                      controller: controller,
                      onOpenTab: onOpenTab,
                      onOpenConnection: onOpenConnection,
                    ),
                  ),
              if (cards.isNotEmpty) ...[
                const SizedBox(height: 4),
                Center(
                  child: Text(
                    '${gridCards.length} visible · ${(prefs.visibleCards.length - gridCards.length).clamp(0, 99)} merged · ${prefs.visibleCards.length} enabled · tap Edit to customize',
                    style: AppType.caption(p.textMuted, size: 11),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _EmptyGoalsBar extends StatelessWidget {
  final ValueChanged<int>? onOpenTab;
  const _EmptyGoalsBar({this.onOpenTab});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ZenActionPill(
            icon: Icons.flag_outlined,
            label: '+ Add goal race',
            onPressed: () => onOpenTab?.call(1),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ZenActionPill(
            icon: Icons.route_outlined,
            label: '+ Plan run',
            onPressed: () => onOpenTab?.call(0),
          ),
        ),
      ],
    );
  }
}

class _Bento extends StatelessWidget {
  final List<DashboardCardSpec> cards;
  final BandController controller;
  final ValueChanged<int>? onOpenTab;
  final VoidCallback? onOpenConnection;

  const _Bento({
    required this.cards,
    required this.controller,
    required this.onOpenTab,
    this.onOpenConnection,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final half = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final spec in cards)
              SizedBox(
                width: spec.wide ? constraints.maxWidth : half,
                child: _Card(
                  spec: spec,
                  controller: controller,
                  onOpenTab: onOpenTab,
                  onOpenConnection: onOpenConnection,
                  compact: !spec.wide,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  final DashboardCardSpec spec;
  final BandController controller;
  final ValueChanged<int>? onOpenTab;
  final VoidCallback? onOpenConnection;
  final bool compact;

  const _Card({
    required this.spec,
    required this.controller,
    required this.onOpenTab,
    this.onOpenConnection,
    this.compact = false,
  });

  void _go(int tab) => onOpenTab?.call(tab);

  void _openMetric(BuildContext context, HealthMetric metric) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MetricDetailScreen(controller: controller, metric: metric),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final content = _content(context, compact);
    if (content == null) return const SizedBox.shrink();

    return ZenCard(
      padding: EdgeInsets.all(compact ? 14 : 18),
      onTap: () {
        switch (spec.id) {
          case 'steps':
            _openMetric(context, HealthMetric.steps);
          case 'hr':
            _openMetric(context, HealthMetric.heartRate);
          case 'spo2':
            _openMetric(context, HealthMetric.spo2);
          case 'stress':
            _openMetric(context, HealthMetric.stress);
          case 'runplan':
          case 'workout':
            _go(0);
          case 'band':
            onOpenConnection?.call();
          default:
            _go(1);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(spec.icon, size: 15, color: p.textMuted),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  spec.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.caption(p.textMuted, size: 11.5),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 16, color: p.textMuted),
            ],
          ),
          SizedBox(height: compact ? 10 : 12),
          content,
        ],
      ),
    );
  }

  Widget? _content(BuildContext context, bool compact) {
    final p = context.palette;
    final analytics = controller.healthAnalytics;
    final big = compact ? 26.0 : 36.0;

    switch (spec.id) {
      case 'readiness':
        final score = analytics?.readinessScore;
        return _Value(
          value: score == null ? '—' : '$score',
          unit: 'of 100',
          size: big,
          footer: analytics == null
              ? Text('Sync to compute',
                  style: AppType.caption(p.textMuted, size: 11.5))
              : _badge(context, analytics.readinessLabel),
        );

      case 'steps':
        final steps = todayActivity(controller);
        final progress = (steps.steps / 8000.0).clamp(0.0, 1.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: ZenHero(grouped(steps.steps),
                        unit: 'steps', size: compact ? 26 : 32),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${(steps.metres / 1000).toStringAsFixed(2)} km · ${steps.kcal} kcal',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.numeric(p.textMuted, size: 11.5, weight: 560),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 44,
              height: 44,
              child: CustomPaint(
                painter: _RingPainter(
                  progress: progress,
                  color: p.accent,
                  track: p.fill,
                ),
                child: Center(
                  child: Text(
                    '${(progress * 100).round()}%',
                    style: AppType.numeric(p.textSecondary,
                        size: 10, weight: 700),
                  ),
                ),
              ),
            ),
          ],
        );

      case 'sleep':
        final sleep = sleepStages(controller);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: ZenHero(durationLabel(sleep.asleep),
                        size: compact ? 24 : 32),
                  ),
                ),
                if (sleep.asleep > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '${((sleep.deep / sleep.asleep) * 100).round()}% deep',
                    style: AppType.caption(p.textMuted, size: 11.5),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            ZenSegmentBar(
              height: 10,
              segments: [
                (label: 'Deep', value: sleep.deep, color: Brand.sleepDeep),
                (label: 'Light', value: sleep.light, color: Brand.sleepLight),
                (label: 'REM', value: sleep.rem, color: Brand.sleepRem),
                (label: 'Awake', value: sleep.awake, color: Brand.awake),
              ],
            ),
          ],
        );

      case 'vo2':
        final form = unifiedRunningForm(controller);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ZenHero(
              form.vo2 == null ? '—' : form.vo2!.toStringAsFixed(1),
              unit: controller.simpleMode ? '' : form.vo2Unit,
              size: big,
            ),
            const SizedBox(height: 6),
            _badge(context,
                '${form.formLabel} · ${AppCopy(controller.simpleMode).ctl} ${form.ctl} · ${AppCopy(controller.simpleMode).tsb} ${form.tsb}'),
          ],
        );

      case 'races':
        final form = unifiedRunningForm(controller);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: p.fill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(child: _mini(context, '5K', form.p5k ?? '—')),
              Expanded(child: _mini(context, '10K', form.p10k ?? '—')),
              Expanded(child: _mini(context, '21.1K', form.p21k ?? '—')),
            ],
          ),
        );

      case 'event':
        final events = analytics?.events ?? const [];
        if (events.isEmpty) {
          return Text('No race added',
              style: AppType.body(p.textMuted, size: 13));
        }
        final ev = events.first;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${ev['name']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.rowTitle(p.textPrimary),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                ZenBadge('${ev['daysLeft']}d', color: p.highlight),
                const SizedBox(width: 8),
                Text('${ev['distanceKm']} km',
                    style: AppType.caption(p.textMuted, size: 11.5)),
              ],
            ),
          ],
        );

      case 'runplan':
        final plans = controller.savedRunPlans;
        if (plans.isEmpty) {
          final evName = (analytics?.events.isNotEmpty ?? false)
              ? '${analytics!.events.first['name']}'
              : null;
          return Row(
            children: [
              Icon(Icons.add_circle_outline_rounded,
                  size: 16, color: p.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  evName != null ? 'Plan run for $evName' : 'Create run plan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.label(p.accent, size: 12.5),
                ),
              ),
            ],
          );
        }
        final plan = plans.first;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${plan['name']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.rowTitle(p.textPrimary)),
            const SizedBox(height: 3),
            Text(
              '${plan['intervals']}×${plan['workMin']}m · zone ${plan['targetZone']}',
              style: AppType.caption(p.textMuted, size: 11.5),
            ),
          ],
        );

      case 'workout':
        if (controller.workoutSummaries.isEmpty) {
          if (controller.stravaActivities.isEmpty) {
            return Text('No workouts yet',
                style: AppType.body(p.textMuted, size: 13));
          }
          final a = controller.stravaActivities.first;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(a.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.rowTitle(p.textPrimary)),
              const SizedBox(height: 3),
              Text(
                '${a.distanceM > 0 ? '${(a.distanceM / 1000).toStringAsFixed(2)} km · ' : ''}'
                '${(a.movingSec / 60).round()} min',
                style: AppType.caption(p.textMuted, size: 11.5),
              ),
            ],
          );
        }
        final w = controller.workoutSummaries.first;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(w.typeName, style: AppType.rowTitle(p.textPrimary)),
            const SizedBox(height: 3),
            Text(
              '${(w.distance ?? 0) > 0 ? '${((w.distance ?? 0) / 1000).toStringAsFixed(2)} km · ' : ''}'
              '${w.durationValue.inMinutes} min',
              style: AppType.caption(p.textMuted, size: 11.5),
            ),
          ],
        );

      case 'hr':
        final last = latestHrReading(controller);
        final series = recentHr(controller, limit: 48);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ZenHero(last == null ? '—' : '${last.value}',
                      unit: 'bpm', size: big),
                  if (last != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      last.whenLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption(p.textMuted, size: 10.5),
                    ),
                  ],
                ],
              ),
            ),
            if (series.length >= 2)
              SizedBox(
                width: 64,
                height: 28,
                child: ZenSparkline(values: series, color: Brand.z2),
              ),
          ],
        );

      case 'spo2':
        final last = latestSpo2Reading(controller);
        final series = recentSpo2(controller, limit: 48);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ZenHero(last == null ? '—' : '${last.value}',
                      unit: '%', size: big),
                  if (last != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      last.whenLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption(p.textMuted, size: 10.5),
                    ),
                  ],
                ],
              ),
            ),
            if (series.length >= 2)
              SizedBox(
                width: 64,
                height: 28,
                child: ZenSparkline(values: series, color: Brand.lifted),
              ),
          ],
        );

      case 'stress':
        final stress = recentStress(controller);
        return _Value(
          value: stress.isEmpty ? '—' : '${stress.last}',
          unit: 'score',
          size: big,
          footer: stress.isEmpty
              ? null
              : _badge(
                  context,
                  stress.last < 40
                      ? 'Calm'
                      : stress.last < 60
                          ? 'Moderate'
                          : 'Elevated',
                  tone: stress.last < 40
                      ? p.good
                      : stress.last < 60
                          ? p.accent
                          : p.highlight,
                ),
        );

      case 'band':
        final connected = controller.stage == HandshakeStage.connected;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (controller.pairedName ?? 'No band')
                  .replaceFirst(RegExp(r'^HUAWEI\s+', caseSensitive: false), '')
                  .replaceFirst(RegExp(r'-[0-9A-Fa-f]{3}$'), '')
                  .trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.rowTitle(p.textPrimary),
            ),
            const SizedBox(height: 4),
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
                  connected ? 'Connected' : 'Offline',
                  style: AppType.caption(p.textMuted, size: 11.5),
                ),
                if (controller.batteryLevel != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    '${controller.batteryLevel}%',
                    style: AppType.numeric(p.textMuted, size: 11.5, weight: 600),
                  ),
                ],
              ],
            ),
          ],
        );
    }
    return null;
  }

  Widget _badge(BuildContext context, String text, {Color? tone}) {
    return ZenBadge(text, color: tone ?? context.palette.accent);
  }

  Widget _mini(BuildContext context, String label, String value) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.caption(p.textMuted, size: 11)),
        const SizedBox(height: 2),
        Text(value, style: AppType.numeric(p.textPrimary, size: 15, weight: 680)),
      ],
    );
  }
}

class _Value extends StatelessWidget {
  final String value;
  final String unit;
  final double size;
  final Widget? footer;

  const _Value({
    required this.value,
    required this.unit,
    required this.size,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ZenHero(value, unit: unit, size: size),
        if (footer != null) ...[
          const SizedBox(height: 8),
          footer!,
        ],
      ],
    );
  }
}

/// Full-width Hero Morning Readiness card with 240° segmented radial arc gauge,
/// ambient status glow, concise guidance headline, and 3-stat vital strip.
class _ReadinessHeroCard extends StatelessWidget {
  final BandController controller;
  final VoidCallback? onTap;

  const _ReadinessHeroCard({required this.controller, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final analytics = controller.healthAnalytics;
    final score = analytics?.readinessScore;
    final label = analytics?.readinessLabel ?? 'No data';
    final sleep = sleepStages(controller);
    final lastSpo2 = latestSpo2Reading(controller);
    final rhr = (analytics?.baselines['rhr7d'] as num?)?.round();
    final risk = controller.riskSnapshot;

    final tone = score == null
        ? p.textMuted
        : score < 50
            ? p.highlight
            : score >= 75
                ? p.good
                : p.accent;

    String headline;
    if (risk != null && risk.safeMaxKmToday != null) {
      final ph = risk.phase.isNotEmpty
          ? '${risk.phase[0].toUpperCase()}${risk.phase.substring(1)}'
          : 'Training';
      final lvl = risk.riskLevel == 'green'
          ? 'Clear'
          : risk.riskLevel == 'amber'
              ? 'Watch'
              : 'Caution';
      headline =
          '$ph · $lvl — keep today\'s run ≤ ${risk.safeMaxKmToday!.toStringAsFixed(1)} km';
    } else if (score == null) {
      headline = 'Wear your band overnight to unlock daily readiness';
    } else if (score >= 75) {
      headline = 'Primed for quality training today';
    } else if (score >= 55) {
      headline = 'Steady recovery — keep effort controlled today';
    } else {
      headline = 'Recovery strained — prioritize easy movement or rest';
    }

    Widget dotStat(Color c, String k, String v) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(k, style: AppType.caption(p.textMuted, size: 11.5)),
            const SizedBox(width: 4),
            Text(v,
                style: AppType.numeric(p.textPrimary, size: 12, weight: 700)),
          ],
        );

    return ZenCard(
      onTap: onTap,
      heroGlow: score == null ? null : tone,
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 108,
            height: 108,
            child: CustomPaint(
              painter: _ArcGaugePainter(
                progress: score == null ? 0.0 : (score / 100.0).clamp(0.0, 1.0),
                color: tone,
                track: p.isDark ? const Color(0x17FFFFFF) : p.fill,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    score == null ? '—' : '$score',
                    style: AppType.hero(p.textPrimary, size: 36, weight: 800),
                  ),
                  const SizedBox(height: 2),
                  ZenBadge(label, color: tone),
                ],
              ),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Morning readiness',
                    style: AppType.caption(p.textMuted, size: 11.5)),
                const SizedBox(height: 6),
                Text(
                  headline,
                  style: AppType.rowTitle(p.textPrimary).copyWith(height: 1.3),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    dotStat(Brand.sleepRem, 'Sleep',
                        durationLabel(sleep.asleep)),
                    dotStat(
                        Brand.z2, 'RHR', rhr != null ? '$rhr bpm' : '—'),
                    dotStat(Brand.lifted, 'SpO2',
                        lastSpo2 != null ? '${lastSpo2.value}%' : '—'),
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

class _ArcGaugePainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color track;

  _ArcGaugePainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 6;
    const startAngle = (150 * math.pi) / 180; // 240° sweep
    const sweepTotal = (240 * math.pi) / 180;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      rect,
      startAngle,
      sweepTotal,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.5
        ..strokeCap = StrokeCap.round,
    );
    if (progress > 0) {
      canvas.drawArc(
        rect,
        startAngle,
        sweepTotal * progress,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ArcGaugePainter old) =>
      old.progress != progress || old.color != color;
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color track;

  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 3;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5,
    );
    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress || old.color != color;
}

/// Full-width Running Form & Race Readiness card (merges VO2/VDOT + Race
/// predictions into one balanced 2-column card, eliminating the orphan card).
class _RunningFormHeroCard extends StatelessWidget {
  final BandController controller;
  final VoidCallback? onTap;

  const _RunningFormHeroCard({required this.controller, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final form = unifiedRunningForm(controller);
    final events = controller.healthAnalytics?.events ?? const [];
    final nextEv = events.isNotEmpty ? events.first : null;

    Widget predCol(String dist, String val) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(dist, style: AppType.caption(p.textMuted, size: 11)),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  val,
                  style: AppType.numeric(p.textPrimary, size: 17, weight: 740),
                ),
              ),
            ],
          ),
        );

    return ZenCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (_, box) {
          final wide = box.maxWidth >= 560;
          final left = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Running form',
                      style: AppType.caption(p.textMuted, size: 11.5)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '· ${form.sourceLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption(p.textMuted, size: 10.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  ZenHero(
                    form.vo2 == null ? '—' : form.vo2!.toStringAsFixed(1),
                    unit: controller.simpleMode ? '' : form.vo2Unit,
                    size: 32,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ZenBadge(
                      '${form.formLabel} · ${AppCopy(controller.simpleMode).ctl} ${form.ctl} · ${AppCopy(controller.simpleMode).tsb} ${form.tsb}',
                      color: form.tsb >= -10 ? p.accent : p.highlight,
                    ),
                  ),
                ],
              ),
              if (nextEv != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    ZenBadge('${nextEv['daysLeft']}d', color: p.highlight),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '${nextEv['name']} · ${nextEv['distanceKm']} km',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption(p.textSecondary, size: 11.5),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );

          Widget divider() => Container(
                width: 1,
                height: 28,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: p.isDark ? const Color(0x14FFFFFF) : p.cardBorder,
              );

          final right = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: p.fill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                predCol('5K', form.p5k ?? '—'),
                divider(),
                predCol('10K', form.p10k ?? '—'),
                divider(),
                predCol('15K', form.p15k ?? '—'),
                divider(),
                predCol('21.1K', form.p21k ?? '—'),
                divider(),
                predCol('42.2K', form.p42k ?? '—'),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 2),
                child: Text(
                  controller.simpleMode
                      ? 'Predicted times from your recent runs'
                      : 'Daniels equivalents · Riegel 1.06-1.08 check',
                  style: AppType.caption(p.textMuted, size: 9.5),
                ),
              ),
            ],
          );

          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 6, child: left),
                const SizedBox(width: 16),
                Expanded(flex: 5, child: right),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              left,
              const SizedBox(height: 12),
              right,
            ],
          );
        },
      ),
    );
  }
}
