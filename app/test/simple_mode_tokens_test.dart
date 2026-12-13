// Simple mode is a promise: no coaching jargon on screen. These tests render
// the real screens with `simpleMode = true` and fail on any banned token.
import 'package:app/data/band_controller.dart';
import 'package:app/data/health_api.dart';
import 'package:app/ui/dashboard_screen.dart';
import 'package:app/ui/run_detail_screen.dart';
import 'package:app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Words Simple mode must never show.
const _banned = [
  'VDOT',
  'CTL',
  'ATL',
  'TSB',
  'SWC',
  'TRIMP',
  'GAP',
  'ml/kg',
  'kg/m2',
  'Moore 2016',
];

HealthAnalytics _analytics() => HealthAnalytics(
      readinessScore: 58,
      readinessLabel: 'Moderate',
      components: const [
        (name: 'Sleep', impact: -12, detail: '3h 28m (72% eff)'),
      ],
      baselines: const {
        'avgSteps7d': 8241,
        'avgSteps28d': 7610,
        'rhr7d': 52,
        'rhr28d': 54,
        'hrAvg7d': 74,
        'hrMin7d': 51,
        'hrMax7d': 148,
        'spo2Avg7d': 98,
        'spo2Min7d': 94,
        'sleepMinutes7d': 208,
        'sleepEfficiency': 72,
        'workoutCount7d': 2,
        'workoutDist7d': 6180,
        'acwr': 1.1,
      },
      sleepBreakdown: const {'deep': 115, 'light': 71, 'rem': 22, 'awake': 82},
      physiology: const {
        'vo2Max': 55.5,
        'hrMax': 185,
        'rhr': 51,
        'karvonenZones': [118, 131, 145, 158, 172, 185],
        'zoneMinutes7d': {'z1': 42, 'z2': 28, 'z3': 18, 'z4': 9, 'z5': 3},
        'atl7d': 42,
        'ctl28d': 36,
        'tsb': -6,
        'formLabel': 'Optimal',
      },
      predictions: const {
        'pace5kSec': 1198,
        't5k': '19:58',
        't10k': '41:38',
        'tHalf': '1:31:51',
      },
      daily: const [
        {
          'day': '2026-12-01',
          'steps': 6400,
          'calories': 260,
          'distance': 4800,
          'hrAvg': 70,
          'hrMin': 50,
          'hrMax': 140,
          'spo2Avg': 97,
          'spo2Min': 94,
        },
        {
          'day': '2026-12-02',
          'steps': 6900,
          'calories': 272,
          'distance': 5100,
          'hrAvg': 72,
          'hrMin': 51,
          'hrMax': 142,
          'spo2Avg': 97,
          'spo2Min': 94,
        },
      ],
      insights: const [
        (
          level: 'good',
          title: 'Healthy Blood Oxygen',
          detail: '7d SpO2 averages 98% (min 94%).'
        ),
      ],
    );

Future<BandController> _controller({required bool simple}) async {
  final c = BandController(headless: true);
  // _loadSaved() re-applies stored prefs (simpleMode default true) after the
  // constructor; set ours only when it has settled.
  await c.ready;
  c.simpleMode = simple;
  c.healthAnalytics = _analytics();
  c.pmcSnapshot = PmcSnapshot(
    runCtl: 33,
    runAtl: 21,
    runTsb: 12,
    series: [
      for (var i = 0; i < 5; i++)
        {
          'date': '2026-12-0${i + 1}',
          'pmc': {
            'run_ctl': 30.0 + i,
            'run_atl': 20.0 + i,
            'run_tsb': 10.0 - i,
          },
          'readiness': {'score': 70 + i},
          'fitness': {'effective_vo2max_30d': 27.3 + i * 0.2},
          'recovery': {
            'nocturnal_rhr_bpm': 52.0 + i * 0.5,
            'rhr_60d_mean': 53.0,
            'rhr_60d_sd': 2.0,
          },
        },
    ],
  );
  return c;
}

Future<void> _pump(WidgetTester tester, Widget screen) async {
  // The Data tab is a long list; a phone-sized viewport would lazily skip the
  // Performance cards and prove nothing.
  tester.view.physicalSize = const Size(1200, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    home: Scaffold(body: screen),
  ));
  await tester.pump(const Duration(milliseconds: 200));
  // Same font-bookkeeping drain as widget_test.dart: a scheduled relayout
  // must not outlive the test tree.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await tester.pump(const Duration(milliseconds: 50));
}

void _expectNoBannedTokens() {
  for (final token in _banned) {
    expect(
      find.textContaining(token, findRichText: true),
      findsNothing,
      reason: 'Simple mode leaked "$token"',
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Data -> Performance shows no jargon in Simple mode',
      (tester) async {
    final c = await _controller(simple: true);
    await _pump(tester, DashboardScreen(controller: c));
    _expectNoBannedTokens();
    expect(find.text('Effort & freshness'), findsOneWidget);
    expect(find.text('Fatigue'), findsWidgets);
    expect(find.text('Fitness'), findsWidgets);
    expect(find.text('Freshness'), findsWidgets);
    // PMC + corridor charts are the jargon hotspots; both must be plain.
    expect(find.text('Running level history'), findsOneWidget);
    expect(find.textContaining('Typical'), findsWidgets);
  });

  testWidgets('Data -> Performance keeps the technical names in Complete mode',
      (tester) async {
    final c = await _controller(simple: false);
    await _pump(tester, DashboardScreen(controller: c));
    expect(find.text('VO2 max & form'), findsOneWidget);
    expect(find.textContaining('TSB'), findsWidgets);
  });

  testWidgets('Run Detail shows no jargon in Simple mode', (tester) async {
    final c = await _controller(simple: true);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: RunDetailScreen(
        controller: c,
        canonicalId: 'w_test_run',
        title: 'Outdoor run',
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    _expectNoBannedTokens();
    expect(find.text('Flat-ground pace'), findsOneWidget);
    expect(find.text('Effort score'), findsOneWidget);
  });

  testWidgets('percentile bar keeps non-zero dimensions', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 200,
            child: ZenPercentileBar(fraction: 0.34),
          ),
        ),
      ),
    ));
    final bar = tester.getSize(find.byType(ZenPercentileBar));
    expect(bar.width, 200);
    expect(bar.height, greaterThan(0));
    final boxes = find.descendant(
      of: find.byType(ZenPercentileBar),
      matching: find.byType(ColoredBox),
    );
    expect(boxes, findsNWidgets(2));
    final track = tester.getSize(boxes.first);
    final fill = tester.getSize(boxes.last);
    expect(track.height, greaterThan(0));
    expect(fill.width, closeTo(68, 1));
    expect(fill.height, greaterThan(0));
  });

  testWidgets('percentile bar at 0 still draws its track', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 200,
            child: ZenPercentileBar(fraction: 0.0),
          ),
        ),
      ),
    ));
    final bar = tester.getSize(find.byType(ZenPercentileBar));
    expect(bar.width, 200);
    expect(bar.height, greaterThan(0));
    expect(
      find.descendant(
        of: find.byType(ZenPercentileBar),
        matching: find.byType(ColoredBox),
      ),
      findsOneWidget,
    );
  });
}
