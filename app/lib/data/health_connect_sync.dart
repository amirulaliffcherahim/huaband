import 'dart:io';

import 'package:health/health.dart';
import 'package:huawei_protocol/huawei_protocol.dart' as hp;
import 'package:shared_preferences/shared_preferences.dart';

/// One exercise session that exists in Health Connect but not in HuaBand.
class ExternalSession {
  final DateTime start;
  final DateTime end;
  final double distanceM;
  final double kcal;
  final String source;
  final String? activityType;

  const ExternalSession({
    required this.start,
    required this.end,
    required this.distanceM,
    required this.kcal,
    required this.source,
    this.activityType,
  });

  String get label =>
      '${activityType ?? 'Workout'} · ${(distanceM / 1000).toStringAsFixed(2)} km';
}

/// Deterministic client record id: re-syncing the same band workout updates the
/// existing Health Connect session instead of adding a copy.
String workoutClientRecordId(String device, int number, int startEpochSec) {
  final mac = device.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
  return 'huaband-workout-$mac-$number-$startEpochSec';
}

String heartRateClientRecordId(String device, int number, int timestampSec) {
  final mac = device.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
  return 'huaband-hr-$mac-$number-$timestampSec';
}

/// True when `[start, end)` is the same session as one already known:
/// start within 180 s and duration within ±15%.
///
/// This is the rule that keeps a Strava-origin run (which reaches Health
/// Connect through another app) from being imported a second time.
bool isDuplicateWorkout({
  required DateTime start,
  required DateTime end,
  required Iterable<({DateTime start, DateTime end})> existing,
  Duration startTolerance = const Duration(seconds: 180),
  double durationTolerance = 0.15,
}) {
  final durationS = end.difference(start).inSeconds;
  if (durationS <= 0) return false;
  for (final e in existing) {
    final startDelta = start.difference(e.start).inSeconds.abs();
    if (startDelta > startTolerance.inSeconds) continue;
    final otherS = e.end.difference(e.start).inSeconds;
    if (otherS <= 0) continue;
    final durationDelta = (durationS - otherS).abs() / otherS;
    if (durationDelta <= durationTolerance) return true;
  }
  return false;
}

/// Unified Health Connect / Google Fit (Android) & Apple HealthKit (iOS) bridge.
///
/// Writes band data (steps, HR, SpO2, sleep) and — the part that matters for
/// interoperability — full workouts with a 1 Hz GPS route and per-point HR, so
/// another health app can read the run. Reads external exercise sessions back
/// with time-window de-duplication.
class HealthConnectSync {
  static const _kSyncedIds = 'health_connect_synced_workouts_v2';

  static const _routeBatch = 1500;

  static final _types = <HealthDataType>[
    HealthDataType.STEPS,
    HealthDataType.HEART_RATE,
    HealthDataType.BLOOD_OXYGEN,
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.SLEEP_DEEP,
    HealthDataType.SLEEP_LIGHT,
    HealthDataType.SLEEP_REM,
    HealthDataType.SLEEP_AWAKE,
    HealthDataType.WORKOUT,
    HealthDataType.DISTANCE_DELTA,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthDataType.TOTAL_CALORIES_BURNED,
  ];

  static final _permissions =
      List<HealthDataAccess>.filled(_types.length, HealthDataAccess.READ_WRITE);

  final Health _health = Health();
  bool _configured = false;

  Future<bool> _ensureConfigured() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    if (!_configured) {
      await _health.configure();
      _configured = true;
    }
    return true;
  }

  Future<bool> requestPermissions() async {
    if (!await _ensureConfigured()) return false;
    if (Platform.isAndroid) {
      final status = await _health.getHealthConnectSdkStatus();
      if (status != HealthConnectSdkStatus.sdkAvailable) {
        return false;
      }
    }
    final has = await _health.hasPermissions(_types, permissions: _permissions);
    if (has == true) return true;
    return await _health.requestAuthorization(_types, permissions: _permissions);
  }

  static HealthWorkoutActivityType _activityType(int? bandType) =>
      switch (bandType) {
        0x01 || 0x04 || 0x0D => HealthWorkoutActivityType.RUNNING,
        0x02 || 0x05 || 0x0C => HealthWorkoutActivityType.WALKING,
        0x03 || 0x06 || 0x17 => HealthWorkoutActivityType.BIKING,
        0x0A || 0x0B => HealthWorkoutActivityType.SWIMMING_POOL,
        _ => HealthWorkoutActivityType.OTHER,
      };

  /// Writes one workout session (+ 1 Hz route + per-point HR) under a stable
  /// client record id.
  ///
  /// Health Connect stores the session's distance and total energy as separate
  /// records derived from this one call (ids `<cid>:distance` and
  /// `<cid>:calories`), so writing those types by hand would duplicate them.
  Future<String?> _writeWorkout({
    required hp.WorkoutSummary w,
    required String device,
    required List<hp.TrackPoint> track,
    required List<hp.StepSample> samples,
    required DateTime start,
    required DateTime end,
  }) async {
    final cid = workoutClientRecordId(device, w.number, w.startTime);
    final uuid = await _health.writeWorkoutDataUUID(
      activityType: _activityType(w.type),
      start: start,
      end: end,
      totalEnergyBurned: (w.calories ?? 0) > 0 ? w.calories : null,
      totalDistance: (w.distance ?? 0) > 0 ? w.distance : null,
      title: w.typeName,
      clientRecordId: cid,
      clientRecordVersion: 1,
      recordingMethod: RecordingMethod.automatic,
    );
    if (uuid == null || uuid.isEmpty) return null;

    if (track.length >= 2) {
      String? builder;
      try {
        builder = await _health.startWorkoutRoute();
        var batch = <WorkoutRouteLocation>[];
        for (final p in track) {
          batch.add(WorkoutRouteLocation(
            latitude: p.latitude,
            longitude: p.longitude,
            timestamp: DateTime.fromMillisecondsSinceEpoch(
              p.timestampSec * 1000,
              isUtc: true,
            ),
            altitude: p.altitude,
            speed: p.speed,
          ));
          if (batch.length >= _routeBatch) {
            await _health.insertWorkoutRouteData(
                builderId: builder, locations: batch);
            batch = <WorkoutRouteLocation>[];
          }
        }
        if (batch.isNotEmpty) {
          await _health.insertWorkoutRouteData(
              builderId: builder, locations: batch);
        }
        await _health.finishWorkoutRoute(builderId: builder, workoutUuid: uuid);
      } catch (_) {
        if (builder != null) {
          try {
            await _health.discardWorkoutRoute(builder);
          } catch (_) {}
        }
      }
    }

    // Minute HR for the run window, idempotent per reading.
    final endS = w.startTime + w.durationValue.inSeconds;
    for (final s in samples) {
      if (s.timestampSec < w.startTime || s.timestampSec > endS) continue;
      if (s.heartRate < 30 || s.heartRate > 220) continue;
      final ts = DateTime.fromMillisecondsSinceEpoch(s.timestampSec * 1000);
      try {
        await _health.writeHealthData(
          value: s.heartRate.toDouble(),
          type: HealthDataType.HEART_RATE,
          startTime: ts,
          endTime: ts.add(const Duration(seconds: 1)),
          clientRecordId:
              heartRateClientRecordId(device, w.number, s.timestampSec),
          clientRecordVersion: 1,
        );
      } catch (_) {}
    }
    return uuid;
  }

  Future<
      ({
        bool ok,
        int written,
        int imported,
        int skipped,
        String message,
        List<ExternalSession> external,
      })> syncNow({
    required hp.FitnessTotalsResponse? totals,
    required List<hp.StepSample> samples,
    required List<hp.SleepStage> sleepStages,
    required List<hp.WorkoutSummary> workouts,
    Map<int, List<hp.TrackPoint>> tracks = const {},
    String device = 'unknown',
  }) async {
    if (!await _ensureConfigured()) {
      return (
        ok: false,
        written: 0,
        imported: 0,
        skipped: 0,
        message: 'Unsupported platform',
        external: const <ExternalSession>[],
      );
    }
    final granted = await requestPermissions();
    if (!granted) {
      return (
        ok: false,
        written: 0,
        imported: 0,
        skipped: 0,
        message: Platform.isAndroid
            ? 'Health Connect permission not granted'
            : 'Apple Health permission not granted',
        external: const <ExternalSession>[],
      );
    }

    var written = 0;
    final now = DateTime.now();

    // 1. Today's step count (midnight -> now)
    if (totals != null && totals.totalSteps > 0) {
      final midnight = DateTime(now.year, now.month, now.day);
      try {
        final ok = await _health.writeHealthData(
          value: totals.totalSteps.toDouble(),
          type: HealthDataType.STEPS,
          startTime: midnight,
          endTime: now,
        );
        if (ok) written++;
      } catch (_) {}
    }

    // 2. Recent HR & SpO2 samples (last 24 samples to keep writes fast)
    for (final s in samples.reversed.take(24)) {
      final ts = DateTime.fromMillisecondsSinceEpoch(s.timestampSec * 1000);
      if (s.heartRate >= 30 && s.heartRate <= 220) {
        try {
          if (await _health.writeHealthData(
            value: s.heartRate.toDouble(),
            type: HealthDataType.HEART_RATE,
            startTime: ts,
            endTime: ts.add(const Duration(seconds: 1)),
          )) {
            written++;
          }
        } catch (_) {}
      }
      if (s.spo2 >= 70 && s.spo2 <= 100) {
        try {
          if (await _health.writeHealthData(
            value: s.spo2.toDouble(),
            type: HealthDataType.BLOOD_OXYGEN,
            startTime: ts,
            endTime: ts.add(const Duration(seconds: 1)),
          )) {
            written++;
          }
        } catch (_) {}
      }
    }

    // 3. Sleep stages (each SleepStage is a 1-minute epoch)
    for (final st in sleepStages.take(120)) {
      final sTime = DateTime.fromMillisecondsSinceEpoch(st.timestampSec * 1000);
      final eTime = sTime.add(const Duration(minutes: 1));
      final type = switch (st.name) {
        'deep' => HealthDataType.SLEEP_DEEP,
        'light' => HealthDataType.SLEEP_LIGHT,
        'rem' => HealthDataType.SLEEP_REM,
        'awake' => HealthDataType.SLEEP_AWAKE,
        _ => HealthDataType.SLEEP_ASLEEP,
      };
      try {
        if (await _health.writeHealthData(
          value: 1,
          type: type,
          startTime: sTime,
          endTime: eTime,
        )) {
          written++;
        }
      } catch (_) {}
    }

    // 4. Workouts -> Health Connect, with a 1 Hz route and per-point HR.
    final prefs = await SharedPreferences.getInstance();
    final synced = (prefs.getStringList(_kSyncedIds) ?? const []).toSet();
    var rewritten = 0;
    for (final w in workouts) {
      final start = DateTime.fromMillisecondsSinceEpoch(w.startTime * 1000);
      final end = start.add(w.durationValue);
      if (!end.isAfter(start)) continue;
      try {
        final uuid = await _writeWorkout(
          w: w,
          device: device,
          track: tracks[w.number] ?? const [],
          samples: samples,
          start: start,
          end: end,
        );
        if (uuid != null) {
          written++;
          final cid = workoutClientRecordId(device, w.number, w.startTime);
          if (!synced.add(cid)) rewritten++;
        }
      } catch (_) {}
    }
    await prefs.setStringList(_kSyncedIds, synced.toList());

    // 5. Read external exercise sessions (30 days) and drop the ones we already
    //    hold, including our own writes (echo guard).
    final external = <ExternalSession>[];
    var skipped = 0;
    try {
      final bandWindows = <({DateTime start, DateTime end})>[
        for (final w in workouts)
          (
            start: DateTime.fromMillisecondsSinceEpoch(w.startTime * 1000),
            end: DateTime.fromMillisecondsSinceEpoch(w.startTime * 1000)
                .add(w.durationValue),
          ),
      ];
      final ext = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.WORKOUT],
        startTime: now.subtract(const Duration(days: 30)),
        endTime: now,
      );
      for (final p in ext) {
        final src = '${p.sourceId} ${p.sourceName}'.toLowerCase();
        if (src.contains('huaband')) {
          skipped++;
          continue;
        }
        if (isDuplicateWorkout(
          start: p.dateFrom,
          end: p.dateTo,
          existing: bandWindows,
        )) {
          skipped++;
          continue;
        }
        external.add(ExternalSession(
          start: p.dateFrom,
          end: p.dateTo,
          distanceM: p.workoutSummary?.totalDistance.toDouble() ?? 0,
          kcal: p.workoutSummary?.totalEnergyBurned.toDouble() ?? 0,
          source: p.sourceName,
          activityType: p.workoutSummary?.workoutType,
        ));
      }
    } catch (_) {}

    final storeName = Platform.isIOS ? 'Apple Health' : 'Health Connect';
    return (
      ok: true,
      written: written,
      imported: external.length,
      skipped: skipped,
      message: 'Sent $written · $storeName has ${external.length} new, '
          '$skipped already known${rewritten > 0 ? ' ($rewritten updated)' : ''}',
      external: external,
    );
  }
}
