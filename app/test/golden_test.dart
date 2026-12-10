// Design-preview golden screenshots — renders the real screens to PNG with no
// device, so UI work can be reviewed directly.
//
//   flutter test test/golden_test.dart --update-goldens
//   → test/goldens/*.png
//
// Fonts are loaded from the Flutter SDK so text renders as real glyphs instead
// of the Ahem placeholder boxes.
import 'dart:io';
import 'dart:typed_data';

import 'package:app/data/app_clock.dart';
import 'package:app/data/band_controller.dart';
import 'package:app/data/dashboard_prefs.dart';
import 'package:app/data/health_api.dart';
import 'package:app/ui/connection_screen.dart';
import 'package:app/ui/custom_dashboard_screen.dart';
import 'package:app/ui/dashboard_screen.dart';
import 'package:app/ui/metric_detail_screen.dart';
import 'package:app/ui/settings_screen.dart';
import 'package:app/ui/theme.dart';
import 'package:app/ui/workouts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fontDir =
    r'C:\Users\amiru\tools\flutter\bin\cache\artifacts\material_fonts';

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final p = File('$_fontDir\\$f');
    if (!p.existsSync()) continue;
    loader.addFont(Future.value(ByteData.sublistView(p.readAsBytesSync())));
  }
  await loader.load();
}

Future<void> _bootFonts() async {
  await _loadFont('Roboto', [
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
  ]);
  await _loadFont('MaterialIcons', ['materialicons-regular.otf']);
  // Nunito ships with the app; register it so previews use real glyphs even
  // though google_fonts cannot fetch in a test environment.
  final nunito = File('assets/fonts/Nunito-VariableFont_wght.ttf');
  if (nunito.existsSync()) {
    final loader = FontLoader('Nunito');
    loader.addFont(Future.value(ByteData.sublistView(nunito.readAsBytesSync())));
    await loader.load();
  }
}

BandController _fakeController() {
  final c = BandController(headless: true);
  c.stage = HandshakeStage.connected;
  c.pairedMac = 'AA:BB:CC:DD:EE:FF';
  c.pairedName = 'HUAWEI Band 11 Pro-877';
  c.batteryLevel = 74;
  c.todayTotals = FitnessTotalsResponse(
    totalSteps: 8241,
    totalCalories: 312,
    totalDistance: 6180,
  );

  final base = 1796336000;
  c.stepSamples = [
    for (var i = 0; i < 90; i++)
      StepSample(
        timestampSec: base + i * 60,
        steps: (i % 7 == 0) ? 40 + i % 30 : 6 + i % 9,
        calories: 2,
        distance: 14,
        heartRate: 62 + (i % 11) * 3,
        spo2: i % 5 == 0 ? 96 + i % 3 : -1,
        restingHeartRate: i % 10 == 0 ? 52 : -1,
      ),
  ];

  c.decodedSleepStages = [
    for (var i = 0; i < 82; i++) SleepStage(base + i * 60, 4), // rem-ish
    for (var i = 0; i < 115; i++) SleepStage(base + (82 + i) * 60, 3), // deep
    for (var i = 0; i < 71; i++) SleepStage(base + (197 + i) * 60, 2), // light
    for (var i = 0; i < 22; i++) SleepStage(base + (268 + i) * 60, 1), // awake
  ];

  c.decodedStress = [
    for (var i = 0; i < 24; i++)
      StressEntry(
        startTimeSec: base + i * 1800,
        endTimeSec: base + i * 1800 + 1800,
        algorithm: 7,
        score: 22 + (i % 6) * 9,
        level: 2,
        flag: 0,
        type: 1,
      ),
  ];

  c.decodedSamples = [for (var i = 0; i < 48; i++) 38 + (i % 9) * 3];

  c.healthAnalytics = HealthAnalytics(
    readinessScore: 58,
    readinessLabel: 'Moderate',
    components: const [
      (name: 'Sleep', impact: -12, detail: '3h 28m (72% eff)'),
      (name: 'SpO2', impact: 5, detail: 'avg 98% (min 98%)'),
      (name: 'Training Load', impact: -10, detail: 'ACWR 3.82 (7d load 42)'),
    ],
    baselines: const {
      'avgSteps7d': 8241,
      'avgSteps28d': 7610,
      'hrAvg7d': 74,
      'hrMin7d': 51,
      'hrMax7d': 148,
      'rhr7d': 52,
      'rhr28d': 54,
      'spo2Avg7d': 98,
      'spo2Min7d': 94,
      'sleepMinutes7d': 208,
      'sleepEfficiency': 72,
      'workoutCount7d': 2,
      'workoutDist7d': 6180,
      'acwr': 3.82,
    },
    sleepBreakdown: const {'deep': 115, 'light': 71, 'rem': 22, 'awake': 82},
    physiology: const {
      'vo2Max': 55.5,
      'hrMax': 185,
      'rhr': 51,
      'karvonenZones': [118, 131, 145, 158, 172, 185],
      'zoneMinutes': {'z1': 42, 'z2': 28, 'z3': 18, 'z4': 9, 'z5': 3},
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
    events: const [
      {
        'id': 'ev1',
        'name': 'KL 10K Run',
        'date': '2026-12-25',
        'distanceKm': 10,
        'targetMin': 45,
        'daysLeft': 21,
        'predictedTime': '41:38',
      },
    ],
    daily: [
      for (var i = 0; i < 7; i++)
        {
          'day': '2026-12-0${i + 1}',
          'steps': 6400 + i * 420,
          'calories': 260 + i * 12,
          'distance': 4800 + i * 300,
          'hrAvg': 70 + i,
          'hrMin': 50 + i,
          'hrMax': 140 + i,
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
      (
        level: 'info',
        title: 'Daily Activity: 8,241 steps/day',
        detail: '+631 steps/day vs 30d average (7,610).'
      ),
      (
        level: 'warn',
        title: 'High Training Spike',
        detail: 'ACWR 3.82 (>1.5). Mix in an easy recovery day.'
      ),
    ],
  );

  c.workoutSummaries = [
    WorkoutSummary(
      number: 4,
      startTime: 1796312023,
      endTime: 1796313890,
      type: 0x01,
      duration: 1863,
      distance: 100,
      calories: 36,
      stepCount: 2210,
      avgHeartRate: 51,
      maxHeartRate: 68,
    ),
    WorkoutSummary(
      number: 2,
      startTime: 1796304028,
      endTime: 1796304687,
      type: 0x03,
      duration: 656,
      distance: 4310,
      calories: 118,
      stepCount: 0,
      avgHeartRate: 63,
      maxHeartRate: 85,
    ),
  ];
  c.savedRunPlans = [
    {
      'name': 'Outdoor 5K',
      'warmupMin': 5,
      'intervals': 4,
      'workMin': 3,
      'restMin': 2,
      'cooldownMin': 5,
      'targetZone': 3,
    },
  ];
  c.savedRunSchedules = [
    {'name': 'Morning 5K', 'hour': 6, 'minute': 30},
  ];

  c.alarms = [
    EventAlarm(
      index: 1,
      enabled: true,
      startHour: 6,
      startMinute: 30,
      repeat: 0x15,
      name: 'Morning 5K',
    ),
    EventAlarm(
      index: 2,
      enabled: false,
      startHour: 22,
      startMinute: 15,
      repeat: 0,
      name: 'Wind down',
    ),
  ];

  c.trueSleep = true;
  c.continuousHr = true;
  c.autoSpo2 = true;
  c.highHrAlert = true;
  c.highHrThreshold = 175;
  c.lowSpo2Alert = true;
  c.lowSpo2Threshold = 90;
  c.raiseToWake = true;
  c.use24h = true;
  c.standReminder = true;
  c.autoSyncMinutes = 2;
  c.agnssUrl = 'https://your-huanode-host.example/api/agnss/rtcm33';
  c.watchfaces = [
    const InstalledWatchface(
        fileName: '2182746813', version: '2.9', type: 0x0B),
    const InstalledWatchface(
        fileName: '2187232793', version: '2.1.1', type: 0x0F),
    const InstalledWatchface(
        fileName: 'Arctic Rays', version: '2.9.5', type: 0x03),
  ];
  return c;
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget screen, {
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.dark(),
      home: screen is Scaffold ? screen : Scaffold(body: screen),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  // Pin the UI clock so "today", the 7-day buckets and relative labels render
  // the same pixels on any date. Without this every golden drifts by a few
  // hundred pixels just because the calendar moved.
  appNow = () => DateTime(2026, 12, 10, 9, 30);

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await DashboardPrefs.instance.load();
    await _bootFonts();
  });

  testWidgets('dashboard', (t) async {
    await _shoot(t, '01-dashboard', DashboardScreen(controller: _fakeController()));
  });

  testWidgets('activity', (t) async {
    await _shoot(t, '02-activity', WorkoutsScreen(controller: _fakeController()));
  });

  testWidgets('band settings', (t) async {
    await _shoot(t, '03-band', SettingsScreen(controller: _fakeController()));
  });

  testWidgets('metric detail sleep', (t) async {
    await _shoot(
      t,
      '04-metric-sleep',
      MetricDetailScreen(
        controller: _fakeController(),
        metric: HealthMetric.sleep,
      ),
    );
  });

  testWidgets('metric detail heart rate', (t) async {
    await _shoot(
      t,
      '05-metric-hr',
      MetricDetailScreen(
        controller: _fakeController(),
        metric: HealthMetric.heartRate,
      ),
    );
  });

  testWidgets('dashboard light', (t) async {
    await _shoot(
      t,
      '06-dashboard-light',
      DashboardScreen(controller: _fakeController()),
      theme: AppTheme.light(),
    );
  });

  testWidgets('custom dashboard', (t) async {
    await _shoot(
      t,
      '07-home-dashboard',
      CustomDashboardScreen(controller: _fakeController()),
    );
  });

  testWidgets('connection', (t) async {
    await _shoot(t, '08-connection', ConnectionScreen(controller: _fakeController()));
  });

  testWidgets('connection light', (t) async {
    await _shoot(
      t,
      '09-connection-light',
      ConnectionScreen(controller: _fakeController()),
      theme: AppTheme.light(),
    );
  });

  testWidgets('outdoor run maker sheet', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: Scaffold(
          body: WorkoutsScreen(controller: _fakeController()),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Plan run'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Outdoor Run Maker'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/10-run-maker.png'),
    );
  });

  testWidgets('metric detail steps', (t) async {
    await _shoot(
      t,
      '12-metric-steps',
      MetricDetailScreen(
        controller: _fakeController(),
        metric: HealthMetric.steps,
      ),
    );
  });

  testWidgets('metric detail spo2', (t) async {
    await _shoot(
      t,
      '13-metric-spo2',
      MetricDetailScreen(
        controller: _fakeController(),
        metric: HealthMetric.spo2,
      ),
    );
  });

  testWidgets('dashboard customizer sheet', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: Scaffold(
          body: CustomDashboardScreen(controller: _fakeController()),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Edit'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Customize dashboard'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/11-customizer.png'),
    );
  });
}
