import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';

/// Read-only rollups shared by the Data tab and the customizable dashboard so
/// both always show the same numbers.

String _day(StepSample s) => DateTime.fromMillisecondsSinceEpoch(
      s.timestampSec * 1000,
    ).toIso8601String().substring(0, 10);

/// The band reports totals=0 while minute samples carry the real counts, so
/// fall back to summing today's samples.
({int steps, int kcal, int metres}) todayActivity(BandController c) {
  final todayKey = DateTime.now().toIso8601String().substring(0, 10);
  var steps = 0, kcal = 0, metres = 0;
  for (final s in c.stepSamples) {
    if (_day(s) != todayKey) continue;
    if (s.steps > 0) steps += s.steps;
    if (s.calories > 0) kcal += s.calories;
    if (s.distance > 0) metres += s.distance;
  }
  final t = c.todayTotals;
  return (
    steps: (t?.totalSteps ?? 0) > 0 ? t!.totalSteps : steps,
    kcal: (t?.totalCalories ?? 0) > 0 ? t!.totalCalories : kcal,
    metres: (t?.totalDistance ?? 0) > 0 ? t!.totalDistance : metres,
  );
}

/// Samples arrive server-ordered; charts always plot oldest -> newest.
List<StepSample> _recent(BandController c, int limit) {
  final list = [...c.stepSamples]
    ..sort((a, b) => a.timestampSec.compareTo(b.timestampSec));
  final start = list.length > limit ? list.length - limit : 0;
  return list.sublist(start);
}

List<int> recentSteps(BandController c, {int limit = 120}) => [
      // -1 is the band's "no sample" sentinel, not a negative step count.
      for (final s in _recent(c, limit)) s.steps < 0 ? 0 : s.steps,
    ];

List<int> recentHr(BandController c, {int limit = 120}) => [
      for (final s in _recent(c, limit))
        if (s.heartRate > 0) s.heartRate,
    ];

List<int> recentSpo2(BandController c, {int limit = 120}) => [
      for (final s in _recent(c, limit))
        if (s.spo2 > 0) s.spo2,
    ];

List<int> recentStress(BandController c, {int limit = 120}) => [
      for (final e in c.decodedStress.take(limit)) e.score,
    ];

List<int> recentHrv(BandController c, {int limit = 120}) => [
      for (final v in c.decodedSamples.take(limit))
        if (v != null && v > 0) v,
    ];

List<String> sampleClockLabels(BandController c, {int limit = 120}) => [
      for (final s in _recent(c, limit))
        DateTime.fromMillisecondsSinceEpoch(s.timestampSec * 1000)
            .toIso8601String()
            .substring(11, 16),
    ];

({int deep, int light, int rem, int awake, int asleep}) sleepStages(
  BandController c,
) {
  final s = c.decodedSleepStages;
  final deep = s.where((e) => e.isDeep).length;
  final light = s.where((e) => e.isLight).length;
  final rem = s.where((e) => e.isRem).length;
  final awake = s.where((e) => e.isAwake).length;
  return (deep: deep, light: light, rem: rem, awake: awake, asleep: deep + light + rem);
}

/// 208 → "3h 28m". Never "208m asleep".
String durationLabel(int minutes) {
  if (minutes <= 0) return '—';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  if (m == 0) return '${h}h';
  return '${h}h ${m}m';
}

/// 1_293_000 → "1,293". Keeps long numbers readable in stat strips.
String grouped(int value) {
  final s = value.abs().toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return value < 0 ? '-$out' : out.toString();
}
