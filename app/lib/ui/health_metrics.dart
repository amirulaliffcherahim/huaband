import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/app_clock.dart';
import '../data/sync_freshness.dart';
import '../data/band_controller.dart';

/// Read-only rollups shared by the Data tab, Metric Detail, and Dashboard so
/// every screen always shows the exact same numbers.

String _day(StepSample s) => DateTime.fromMillisecondsSinceEpoch(
      s.timestampSec * 1000,
    ).toIso8601String().substring(0, 10);

/// Band `07/0B` minute samples store milli-kcal: the 2026-12-08 day sums to
/// 497,063 raw = 497 kcal, against `07/03` totals of 506 kcal. Always divide.
///
/// A "looks small, keep it" heuristic is unsafe in both directions — it leaves
/// the first hours of a day undivided (the running sum is still below any
/// threshold) and divides any genuinely large total.
int normalizeKcal(int raw) => raw <= 0 ? 0 : (raw / 1000).round();

/// `07/03` totals already arrive in kcal. Passthrough on purpose: dividing here
/// would turn a 600 kcal ride on a 100-step rest day into 1 kcal.
int totalsKcal(int raw) => raw <= 0 ? 0 : raw;

/// The band reports totals=0 while minute samples carry the real counts, so
/// fall back to summing today's samples.
({int steps, int kcal, int metres}) todayActivity(BandController c) {
  final todayKey = appNow().toIso8601String().substring(0, 10);
  var steps = 0, rawCal = 0, metres = 0;
  for (final s in c.stepSamples) {
    if (_day(s) != todayKey) continue;
    if (s.steps > 0) steps += s.steps;
    if (s.calories > 0) rawCal += s.calories;
    if (s.distance > 0) metres += s.distance;
  }
  final t = c.todayTotals;
  final finalSteps = (t?.totalSteps ?? 0) > 0 ? t!.totalSteps : steps;
  final finalKcal = (t?.totalCalories ?? 0) > 0
      ? totalsKcal(t!.totalCalories)
      : normalizeKcal(rawCal);
  return (
    steps: finalSteps,
    kcal: finalKcal,
    metres: (t?.totalDistance ?? 0) > 0 ? t!.totalDistance : metres,
  );
}

List<StepSample> _orderedSamples(BandController c) =>
    [...c.stepSamples]..sort((a, b) => a.timestampSec.compareTo(b.timestampSec));

/// Samples arrive server-ordered; charts always plot oldest -> newest.
List<StepSample> _recent(BandController c, int limit) {
  final list = _orderedSamples(c);
  final start = list.length > limit ? list.length - limit : 0;
  return list.sublist(start);
}

List<int> recentSteps(BandController c, {int limit = 120}) => [
      // -1 is the band's "no sample" sentinel, not a negative step count.
      for (final s in _recent(c, limit)) s.steps < 0 ? 0 : s.steps,
    ];

/// Filter valid (>0) readings across ALL stored samples before slicing so
/// early-morning / off-wrist gaps never wipe out the sparkline or latest value.
List<int> recentHr(BandController c, {int limit = 120}) {
  final valid = [
    for (final s in _orderedSamples(c))
      if (s.heartRate > 0) s.heartRate,
  ];
  return valid.length > limit ? valid.sublist(valid.length - limit) : valid;
}

List<int> recentSpo2(BandController c, {int limit = 120}) {
  final valid = [
    for (final s in _orderedSamples(c))
      if (s.spo2 > 0) s.spo2,
  ];
  return valid.length > limit ? valid.sublist(valid.length - limit) : valid;
}

({int value, int timestampSec, String whenLabel})? latestHrReading(
    BandController c) {
  final list = _orderedSamples(c);
  for (var i = list.length - 1; i >= 0; i--) {
    if (list[i].heartRate > 0) {
      return (
        value: list[i].heartRate,
        timestampSec: list[i].timestampSec,
        whenLabel: relativeTimestampLabel(list[i].timestampSec),
      );
    }
  }
  return null;
}

({int value, int timestampSec, String whenLabel})? latestSpo2Reading(
    BandController c) {
  final list = _orderedSamples(c);
  for (var i = list.length - 1; i >= 0; i--) {
    if (list[i].spo2 > 0) {
      return (
        value: list[i].spo2,
        timestampSec: list[i].timestampSec,
        whenLabel: relativeTimestampLabel(list[i].timestampSec),
      );
    }
  }
  return null;
}

String relativeTimestampLabel(int epochSec) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
  final now = appNow();
  final today = DateTime(now.year, now.month, now.day);
  final sampleDay = DateTime(dt.year, dt.month, dt.day);
  final diffDays = today.difference(sampleDay).inDays;
  final hhmm =
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  if (diffDays == 0) return 'Today $hhmm';
  if (diffDays == 1) return 'Yesterday $hhmm';
  return '${dt.month}/${dt.day} $hhmm';
}

/// Single source of truth for VO2 / VDOT, training form, and race predictions
/// shared across Dashboard, Data, and Events so screens never disagree.
///
/// Prefers workout-derived VDOT (`pmcSnapshot.vdotCurrent`) whenever qualifying
/// runs exist; falls back to the resting-HR Uth estimate only when no runs exist.
({
  double? vo2,
  String vo2Unit,
  String sourceLabel,
  String formLabel,
  int ctl,
  int atl,
  int tsb,
  String? p5k,
  String? p10k,
  String? p21k,
  String? p15k,
  String? p42k,
  double? vdot,
}) unifiedRunningForm(BandController c) {
  final ph = c.healthAnalytics?.physiology ?? const <String, dynamic>{};
  final preds = c.healthAnalytics?.predictions ?? const <String, dynamic>{};
  final pmc = c.pmcSnapshot;

  final hasRunVdot =
      pmc != null && pmc.vdotCurrent != null && pmc.vdotCurrent! > 0;
  final phVo2 = (ph['vo2Max'] as num?)?.toDouble();
  final vo2 = hasRunVdot ? pmc.vdotCurrent : phVo2;
  final vo2Unit = hasRunVdot ? 'VDOT' : 'ml/kg/min';
  final sourceLabel = hasRunVdot ? 'Calibrated from runs' : 'Est. from RHR';

  final ctl = pmc != null
      ? pmc.runCtl.round()
      : (ph['ctl28d'] as num?)?.round() ?? (ph['ctl'] as num?)?.round() ?? 0;
  final atl = pmc != null
      ? pmc.runAtl.round()
      : (ph['atl7d'] as num?)?.round() ?? (ph['atl'] as num?)?.round() ?? 0;
  final tsb = pmc != null
      ? pmc.runTsb.round()
      : (ph['tsb'] as num?)?.round() ?? 0;
  final formLabel = tsb >= 5
      ? 'Fresh'
      : tsb >= -10
          ? 'Optimal'
          : 'Fatigued';

  String? fmtSec(int? sec) {
    if (sec == null || sec <= 0) return null;
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final r = sec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
    }
    return '$m:${r.toString().padLeft(2, '0')}';
  }

  final pmcPreds = pmc?.predictionsSec ?? const <String, int>{};
  final p5kSec = pmcPreds['5k'];
  final p10kSec = pmcPreds['10k'];
  var p21kSec = pmcPreds['hm'] ?? pmcPreds['21.1k'] ?? pmcPreds['21k'];
  if (p21kSec == null && p10kSec != null && p10kSec > 0) {
    // Riegel formula from 10k -> 21.0975 km: (21.0975/10)^1.06 = 2.2089
    p21kSec = (p10kSec * 2.2089).round();
  }

  final p5k = hasRunVdot
      ? (fmtSec(p5kSec) ?? (preds['t5k'] as String?) ?? (preds['5k'] as String?))
      : ((preds['t5k'] as String?) ?? (preds['5k'] as String?) ?? fmtSec(p5kSec));
  final p10k = hasRunVdot
      ? (fmtSec(p10kSec) ?? (preds['t10k'] as String?) ?? (preds['10k'] as String?))
      : ((preds['t10k'] as String?) ?? (preds['10k'] as String?) ?? fmtSec(p10kSec));
  final p21k = hasRunVdot
      ? (fmtSec(p21kSec) ?? (preds['tHalf'] as String?) ?? (preds['21k'] as String?))
      : ((preds['tHalf'] as String?) ?? (preds['21k'] as String?) ?? fmtSec(p21kSec));
  // PMc detail first (Daniels + Riegel pair), then the analytics fallback.
  final p15k = fmtSec(pmcPreds['15k']) ?? (preds['t15k'] as String?);
  final p42k = fmtSec(pmcPreds['fm']) ??
      (preds['tMarathon'] as String?) ??
      (preds['t42k'] as String?);

  return (
    vo2: vo2,
    vo2Unit: vo2Unit,
    sourceLabel: sourceLabel,
    formLabel: formLabel,
    ctl: ctl,
    atl: atl,
    tsb: tsb,
    p5k: p5k,
    p10k: p10k,
    p21k: p21k,
    p15k: p15k,
    p42k: p42k,
    vdot: pmc?.vdotCurrent,
  );
}

/// Match an event's distance to the exact unified prediction string so Events
/// and Race Predictions never drift by 1 second or different models.
String? unifiedPredictionForKm(BandController c, double? distanceKm) {
  if (distanceKm == null || distanceKm <= 0) return null;
  final form = unifiedRunningForm(c);
  if ((distanceKm - 5.0).abs() <= 0.5) return form.p5k;
  if ((distanceKm - 10.0).abs() <= 0.6) return form.p10k;
  if ((distanceKm - 21.1).abs() <= 1.0) return form.p21k;
  return null;
}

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

/// Newest stage minute (epoch s) currently held, 0 when none.
int newestSleepStageSec(BandController c) =>
    newestStageSecOf(c.decodedSleepStages.map((s) => s.timestampSec));

/// True when the stages on screen are not from last night. The band stopped
/// uploading on 2026-12-06 and the card showed that night as "today", which is
/// exactly the wrong thing to show.
bool sleepStagesAreStale(BandController c, {int maxAgeHours = 36}) =>
    needsSleepStageFetch(
      newestSleepStageSec(c),
      appNow().millisecondsSinceEpoch ~/ 1000,
      maxAgeHours: maxAgeHours,
    );

/// "Dec 6" for the night the stages belong to.
String sleepStagesDateLabel(BandController c) {
  final newest = newestSleepStageSec(c);
  if (newest <= 0) return "-";
  final d = DateTime.fromMillisecondsSinceEpoch(newest * 1000);
  const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  return months[d.month - 1] + ' ' + d.day.toString();
}

/// One contiguous sleep session (night or nap), grouped by gaps > 90 min.
typedef SleepNight = ({
  String dateLabel,
  int startSec,
  int endSec,
  List<SleepStage> stages,
  int deep,
  int light,
  int rem,
  int awake,
  int asleep,
});

/// Splits all stored [SleepStage] minutes into chronological sessions
/// (oldest -> newest) so the UI can both show last night on summary cards and
/// rewind through every historical night in detail view.
List<SleepNight> groupSleepNights(List<SleepStage> all) {
  if (all.isEmpty) return const <SleepNight>[];
  final byTs = <int, SleepStage>{
    for (final s in all)
      if (s.timestampSec > 0) s.timestampSec: s,
  };
  if (byTs.isEmpty) return const <SleepNight>[];
  final sorted = byTs.values.toList()
    ..sort((a, b) => a.timestampSec.compareTo(b.timestampSec));

  final runs = <List<SleepStage>>[];
  for (final s in sorted) {
    if (runs.isNotEmpty &&
        s.timestampSec - runs.last.last.timestampSec <= 90 * 60) {
      runs.last.add(s);
    } else {
      runs.add([s]);
    }
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return [
    for (final r in runs)
      () {
        final deep = r.where((e) => e.isDeep).length;
        final light = r.where((e) => e.isLight).length;
        final rem = r.where((e) => e.isRem).length;
        final awake = r.where((e) => e.isAwake).length;
        final wake = DateTime.fromMillisecondsSinceEpoch(
            (r.last.timestampSec + 60) * 1000);
        return (
          dateLabel: '${months[wake.month - 1]} ${wake.day}',
          startSec: r.first.timestampSec,
          endSec: r.last.timestampSec,
          stages: r,
          deep: deep,
          light: light,
          rem: rem,
          awake: awake,
          asleep: deep + light + rem,
        );
      }(),
  ];
}

/// The most recent night only.
///
/// `decodedSleepStages` holds every night the server returned (several days),
/// and summary cards must show last night (not the sum of all nights).
List<SleepStage> lastNightStages(List<SleepStage> all) {
  final nights = groupSleepNights(all);
  return nights.isEmpty ? const <SleepStage>[] : nights.last.stages;
}

({int deep, int light, int rem, int awake, int asleep}) sleepStages(
  BandController c,
) {
  final nights = groupSleepNights(c.decodedSleepStages);
  if (nights.isEmpty) {
    return (deep: 0, light: 0, rem: 0, awake: 0, asleep: 0);
  }
  final n = nights.last;
  return (
    deep: n.deep,
    light: n.light,
    rem: n.rem,
    awake: n.awake,
    asleep: n.asleep,
  );
}

/// 208 -> "3h 28m". Uses a non-breaking space so the minutes can never wrap
/// alone onto the next line inside a text row.
String durationLabel(int minutes) {
  if (minutes <= 0) return '—';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  if (m == 0) return '${h}h';
  return '${h}h\u00A0${m}m';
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
