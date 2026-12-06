import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';
import '../data/dashboard_prefs.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/zen_card.dart';
import 'health_metrics.dart';
import 'metric_detail_screen.dart';
import 'widgets/dashboard_customizer.dart';

/// The focal home tab: a calm, user-ordered summary. Every card is a doorway
/// into the full scientific view in Data or Activity.
class CustomDashboardScreen extends StatelessWidget {
  final BandController controller;
  final ValueChanged<int>? onOpenTab;

  const CustomDashboardScreen({
    super.key,
    required this.controller,
    this.onOpenTab,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: DashboardPrefs.instance,
      builder: (context, _) {
        final prefs = DashboardPrefs.instance;
        final cards = prefs.visibleCards;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
          children: [
            ZenHeader(
              'Dashboard',
              subtitle: 'Your morning glance',
              actions: [
                ZenActionPill(
                  icon: Icons.tune_rounded,
                  label: 'Customize',
                  onPressed: () => showDashboardCustomizer(context),
                ),
              ],
            ),
            if (cards.isEmpty)
              ZenEmpty(
                icon: Icons.dashboard_customize_outlined,
                title: 'Nothing on your dashboard',
                message: 'Pick the cards that matter and hide the rest.',
              )
            else if (prefs.bento)
              _Bento(cards: cards, controller: controller, onOpenTab: onOpenTab)
            else
              for (final spec in cards)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _Card(
                    spec: spec,
                    controller: controller,
                    onOpenTab: onOpenTab,
                  ),
                ),
            if (cards.isNotEmpty) ...[
              const SizedBox(height: 4),
              Center(
                child: Text(
                  '${cards.length} of ${dashboardCards.length} cards · edit with Customize',
                  style: AppType.caption(p.textMuted, size: 11),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Bento extends StatelessWidget {
  final List<DashboardCardSpec> cards;
  final BandController controller;
  final ValueChanged<int>? onOpenTab;

  const _Bento({
    required this.cards,
    required this.controller,
    required this.onOpenTab,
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
  final bool compact;

  const _Card({
    required this.spec,
    required this.controller,
    required this.onOpenTab,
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
            _go(4);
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
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ZenHero(grouped(steps.steps), unit: 'steps', size: compact ? 26 : 32),
            const Spacer(),
            ZenStat((steps.metres / 1000).toStringAsFixed(2), 'km'),
            const SizedBox(width: 14),
            ZenStat('${steps.kcal}', 'kcal'),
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
                ZenHero(durationLabel(sleep.asleep), size: compact ? 26 : 32),
                const Spacer(),
                if (sleep.asleep > 0)
                  Text(
                    '${((sleep.deep / sleep.asleep) * 100).round()}% deep',
                    style: AppType.caption(p.textMuted, size: 11.5),
                  ),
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
        final ph = analytics?.physiology ?? const {};
        final form = '${ph['formLabel'] ?? '—'}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ZenHero('${ph['vo2Max'] ?? '—'}', unit: 'VO2', size: big),
            const SizedBox(height: 6),
            if (ph.isNotEmpty) _badge(context, '$form · TSB ${ph['tsb'] ?? 0}'),
          ],
        );

      case 'races':
        final pr = analytics?.predictions ?? const {};
        return Row(
          children: [
            Expanded(child: _mini(context, '5K', '${pr['t5k'] ?? '—'}')),
            Expanded(child: _mini(context, '10K', '${pr['t10k'] ?? '—'}')),
            Expanded(child: _mini(context, '21.1K', '${pr['tHalf'] ?? '—'}')),
          ],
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
          return Text('No run plan yet',
              style: AppType.body(p.textMuted, size: 13));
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
          return Text('No workouts yet',
              style: AppType.body(p.textMuted, size: 13));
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
        final hr = recentHr(controller);
        return _Value(
          value: hr.isEmpty ? '—' : '${hr.last}',
          unit: 'bpm',
          size: big,
        );

      case 'spo2':
        final spo2 = recentSpo2(controller);
        return _Value(
          value: spo2.isEmpty ? '—' : '${spo2.last}',
          unit: '%',
          size: big,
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
              controller.pairedName ?? 'No band',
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
