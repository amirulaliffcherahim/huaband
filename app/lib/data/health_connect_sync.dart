import 'dart:io';

import 'package:health/health.dart';
import 'package:huawei_protocol/huawei_protocol.dart' as hp;
import 'package:shared_preferences/shared_preferences.dart';

/// Unified Health Connect / Google Fit (Android) & Apple HealthKit (iOS) bridge.
/// Bidirectional: writes Band data (steps, HR, SpO2, sleep, workouts) to system
/// health (so Google Fit / Strava can read it) and reads external workouts back.
class HealthConnectSync {
  static const _kSyncedIds = 'health_connect_synced_workouts_v1';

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

  Future<({bool ok, int written, int imported, String message})> syncNow({
    required hp.FitnessTotalsResponse? totals,
    required List<hp.StepSample> samples,
    required List<hp.SleepStage> sleepStages,
    required List<hp.WorkoutSummary> workouts,
  }) async {
    if (!await _ensureConfigured()) {
      return (ok: false, written: 0, imported: 0, message: 'Unsupported platform');
    }
    final granted = await requestPermissions();
    if (!granted) {
      return (
        ok: false,
        written: 0,
        imported: 0,
        message: Platform.isAndroid
            ? 'Health Connect permission not granted'
            : 'Apple Health permission not granted',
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

    // 4. Workouts -> Health Connect / Google Fit / Apple Health
    final prefs = await SharedPreferences.getInstance();
    final synced = (prefs.getStringList(_kSyncedIds) ?? const []).toSet();
    for (final w in workouts) {
      final key = '${w.number}_${w.startTime}';
      if (synced.contains(key)) continue;
      final start = DateTime.fromMillisecondsSinceEpoch(w.startTime * 1000);
      final end = start.add(w.durationValue);
      if (!end.isAfter(start)) continue;
      final activity = switch (w.type) {
        0x01 || 0x04 || 0x0D => HealthWorkoutActivityType.RUNNING,
        0x02 || 0x05 || 0x0C => HealthWorkoutActivityType.WALKING,
        0x03 || 0x06 => HealthWorkoutActivityType.BIKING,
        0x07 || 0x08 => HealthWorkoutActivityType.SWIMMING_POOL,
        _ => HealthWorkoutActivityType.OTHER,
      };
      try {
        final ok = await _health.writeWorkoutData(
          activityType: activity,
          start: start,
          end: end,
          totalEnergyBurned: w.calories,
          totalDistance: w.distance,
        );
        if (ok) {
          synced.add(key);
          written++;
        }
      } catch (_) {}
    }
    await prefs.setStringList(_kSyncedIds, synced.toList());

    // 5. Read recent external workouts (ignore HuaBand's own writes to prevent echo loops)
    var imported = 0;
    try {
      final ext = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.WORKOUT],
        startTime: now.subtract(const Duration(days: 7)),
        endTime: now,
      );
      imported = ext
          .where((p) =>
              p.sourceId != 'com.huaband.app' &&
              !p.sourceName.toLowerCase().contains('huaband'))
          .length;
    } catch (_) {}

    final storeName = Platform.isIOS ? 'Apple Health' : 'Health Connect / Google Fit';
    return (
      ok: true,
      written: written,
      imported: imported,
      message: 'Sent $written · read $imported workouts ($storeName)',
    );
  }
}
