import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';

/// Thin HTTP client for hua-node's health store.
///
/// The band's data lives on the server; the app only holds the current session
class HealthApi {
  /// Last non-2xx / transport failure, for the compact error banners.
  String? lastError;
  final String baseUrl;
  final String token;
  final Duration timeout;

  HealthApi({
    required this.baseUrl,
    this.token = '',
    this.timeout = const Duration(seconds: 8),
  });

  bool get enabled => baseUrl.trim().isNotEmpty;

  Uri _uri(String path, [Map<String, String>? q]) {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$base$path').replace(queryParameters: q);
  }

  Map<String, String> get _headers => {
        'content-type': 'application/json',
        if (token.isNotEmpty) 'x-huaband-token': token,
      };

  Future<Map<String, dynamic>?> _request(
    String method,
    Uri uri, {
    Object? body,
    Duration? timeoutOverride,
  }) async {
    if (!enabled) return null;
    final client = HttpClient()
      ..connectionTimeout = timeoutOverride ?? timeout;
    try {
      final req = await client
          .openUrl(method, uri)
          .timeout(timeoutOverride ?? timeout);
      _headers.forEach(req.headers.set);
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await req.close().timeout(timeoutOverride ?? timeout);
      final text =
          await res.transform(utf8.decoder).join().timeout(timeoutOverride ?? timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        lastError = '${uri.path} failed (HTTP ${res.statusCode})';
        return null;
      }
      if (text.isEmpty) return <String, dynamic>{};
      // Large payloads (samples ~300 KB, PMC ~217 KB) decode off the UI isolate.
      final Map<String, dynamic>? decoded = text.length > 65536
          ? await compute(_decodeJsonMap, text)
          : (jsonDecode(text) is Map<String, dynamic>
              ? jsonDecode(text) as Map<String, dynamic>
              : null);
      return decoded;
    } catch (e) {
      lastError = '${uri.path} failed (${e.runtimeType})';
      return null;
    } finally {
      client.close(force: true);
    }
  }

  // ---------- writes ----------
  Future<bool> uploadSamples(String device, List<StepSample> samples) async {
    if (samples.isEmpty) return true;
    final payload = {
      'device': device,
      'samples': samples
          .map((s) => {
                'ts': s.timestampSec,
                'steps': s.steps < 0 ? 0 : s.steps,
                'calories': s.calories < 0 ? 0 : s.calories,
                'distance': s.distance < 0 ? 0 : s.distance,
                'hr': s.heartRate,
                'spo2': s.spo2,
                'rhr': s.restingHeartRate,
                'updated': s.timestampSec,
              })
          .toList(),
    };
    return await _request('POST', _uri('/api/health/samples'), body: payload) !=
        null;
  }

  Future<bool> uploadSleep(String device, List<SleepFrame> frames) async {
    if (frames.isEmpty) return true;
    final rows = <Map<String, dynamic>>[];
    for (final f in frames) {
      final ts = _sleepTs(f);
      if (ts == 0) continue;
      rows.add({
        'ts': ts,
        'type': f.type,
        'raw': HuaweiCrypto.hexUpper(f.timestampBytes),
      });
    }
    if (rows.isEmpty) return true;
    return await _request('POST', _uri('/api/health/sleep'),
            body: {'device': device, 'frames': rows}) !=
        null;
  }

  Future<bool> uploadTotals(
    String device, {
    required String day,
    required int steps,
    required int calories,
    required int distance,
  }) async {
    return await _request('POST', _uri('/api/health/totals'), body: {
      'device': device,
      'day': day,
      'steps': steps,
      'calories': calories,
      'distance': distance,
      'updated': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    }) !=
        null;
  }

  Future<bool> uploadWorkouts(
    String device,
    List<WorkoutSummary> items, {
    Map<int, List<TrackPoint>> tracks = const {},
  }) async {
    if (items.isEmpty) return true;
    final payload = {
      'device': device,
      'workouts': [
        for (final w in items)
          {
            'number': w.number,
            'startTime': w.startTime,
            'endTime': w.endTime,
            'type': w.type,
            'duration': w.duration ?? w.totalTime,
            'distance': w.distance,
            'calories': w.calories,
            'stepCount': w.stepCount,
            'avgHeartRate': w.avgHeartRate,
            'maxHeartRate': w.maxHeartRate,
            'minHeartRate': w.minHeartRate,
            'elevationGain': w.elevationGain,
            'workoutLoad': w.workoutLoad,
            'aerobicEffect': w.aerobicEffect,
            'recoveryTime': w.recoveryTime,
            if (w.zoneBounds != null) 'zoneBounds': w.zoneBounds,
            if (w.zoneSeconds != null) 'zoneSeconds': w.zoneSeconds,
            'track': [
              for (final p in (tracks[w.number] ?? const <TrackPoint>[]))
                {
                  'ts': p.timestampSec,
                  'lat': p.latitude,
                  'lon': p.longitude,
                  if (p.altitude != null) 'alt': p.altitude,
                  if (p.speed != null) 'spd': p.speed,
                  if (p.heartRate != null) 'hr': p.heartRate,
                  if (p.cadence != null) 'cadence': p.cadence,
                  if (p.strideLengthMm != null) 'stride_mm': p.strideLengthMm,
                  if (p.groundContactMs != null) 'gct_ms': p.groundContactMs,
                  if (p.verticalOscillation != null) 'vert_osc': p.verticalOscillation,
                  if (p.foreFootPct != null) 'fore_pct': p.foreFootPct,
                  if (p.midFootPct != null) 'mid_pct': p.midFootPct,
                  if (p.backFootPct != null) 'back_pct': p.backFootPct,
                  if (p.impact != null) 'impact': p.impact,
                  if (p.eversionDeg != null) 'eversion': p.eversionDeg,
                }
            ],
          }
      ],
    };
    return await _request('POST', _uri('/api/health/workouts'),
            body: payload) !=
        null;
  }

  Future<bool> uploadSleepStages(
      String device, List<SleepStage> stages) async {
    if (stages.isEmpty) return true;
    return await _request('POST', _uri('/api/health/sleep_stages'), body: {
          'device': device,
          'stages': [
            for (final s in stages)
              {'ts': s.timestampSec, 'status': s.rawStatus, 'name': s.name}
          ],
        }) !=
        null;
  }

  Future<bool> uploadHrv(
    String device, {
    required int ts,
    required double rmssdMs,
    required double lnRmssd,
    required int validBeats,
    double? avgSqi,
  }) async {
    return await _request('POST', _uri('/api/health/hrv'), body: {
          'device': device,
          'ts': ts,
          'rmssd_ms': rmssdMs,
          'ln_rmssd': lnRmssd,
          'valid_beats': validBeats,
          if (avgSqi != null) 'avg_sqi': avgSqi,
        }) !=
        null;
  }

  Future<List<({WorkoutSummary summary, List<TrackPoint> track})>> workouts(
    String device, {
    int limit = 100,
  }) async {
    final m = await _request('GET',
        _uri('/api/health/workouts', {'device': device, 'limit': '$limit'}));
    final list = (m?['workouts'] as List?) ?? const [];
    return [
      for (final raw in list)
        if (raw is Map)
          (
            summary: WorkoutSummary(
              number: (raw['number'] as num?)?.toInt() ?? 0,
              startTime: (raw['startTime'] as num?)?.toInt() ?? 0,
              endTime: (raw['endTime'] as num?)?.toInt() ?? 0,
              type: (raw['type'] as num?)?.toInt(),
              duration: (raw['duration'] as num?)?.toInt(),
              distance: (raw['distance'] as num?)?.toInt(),
              calories: (raw['calories'] as num?)?.toInt(),
              stepCount: (raw['stepCount'] as num?)?.toInt(),
              avgHeartRate: (raw['avgHeartRate'] as num?)?.toInt(),
              maxHeartRate: (raw['maxHeartRate'] as num?)?.toInt(),
              minHeartRate: (raw['minHeartRate'] as num?)?.toInt(),
              elevationGain: (raw['elevationGain'] as num?)?.toInt(),
              workoutLoad: (raw['workoutLoad'] as num?)?.toInt(),
              aerobicEffect: (raw['aerobicEffect'] as num?)?.toInt(),
              recoveryTime: (raw['recoveryTime'] as num?)?.toInt(),
            ),
            track: [
              for (final p in (raw['track'] as List?) ?? const [])
                if (p is Map)
                  TrackPoint(
                    timestampSec: (p['ts'] as num?)?.toInt() ?? 0,
                    latitude: (p['lat'] as num?)?.toDouble() ?? 0,
                    longitude: (p['lon'] as num?)?.toDouble() ?? 0,
                    altitude: (p['alt'] as num?)?.toDouble(),
                    speed: (p['spd'] as num?)?.toDouble(),
                    heartRate: (p['hr'] as num?)?.toInt(),
                    cadence: (p['cadence'] as num?)?.toInt(),
                    strideLengthMm: (p['stride_mm'] as num?)?.toInt(),
                    groundContactMs: (p['gct_ms'] as num?)?.toInt(),
                    verticalOscillation: (p['vert_osc'] as num?)?.toInt(),
                    foreFootPct: (p['fore_pct'] as num?)?.toInt(),
                    midFootPct: (p['mid_pct'] as num?)?.toInt(),
                    backFootPct: (p['back_pct'] as num?)?.toInt(),
                    impact: (p['impact'] as num?)?.toInt(),
                    eversionDeg: (p['eversion'] as num?)?.toInt(),
                  ),
            ],
          ),
    ];
  }

  // ---------- reads ----------
  Future<ServerState?> state(String device) async {
    final m = await _request(
        'GET', _uri('/api/health/state', {'device': device}));
    if (m == null) return null;
    return ServerState.fromJson(m);
  }

  Future<List<StepSample>> samples(
    String device, {
    int? from,
    int limit = 2000,
  }) async {
    final m = await _request('GET',
        _uri('/api/health/samples', {
          'device': device,
          if (from != null) 'from': '$from',
          'limit': '$limit',
        }));
    final list = (m?['samples'] as List?) ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map((r) => StepSample(
              timestampSec: (r['ts'] as num).toInt(),
              steps: (r['steps'] as num?)?.toInt() ?? 0,
              calories: (r['calories'] as num?)?.toInt() ?? 0,
              distance: (r['distance'] as num?)?.toInt() ?? 0,
              heartRate: (r['hr'] as num?)?.toInt() ?? -1,
              spo2: (r['spo2'] as num?)?.toInt() ?? -1,
              restingHeartRate: (r['rhr'] as num?)?.toInt() ?? -1,
            ))
        .toList();
  }

  Future<HealthSummary?> summary(String device, {int days = 7}) async {
    final m = await _request('GET',
        _uri('/api/health/summary', {'device': device, 'days': '$days'}));
    if (m == null) return null;
    return HealthSummary.fromJson(m);
  }

  Future<HealthAnalytics?> analytics(String device, {int days = 30}) async {
    final m = await _request('GET',
        _uri('/api/health/analytics', {'device': device, 'days': '$days'}));
    if (m == null) return null;
    return HealthAnalytics.fromJson(m);
  }

  Future<List<Map<String, dynamic>>> pendingCommands(String device) async {
    final m = await _request(
        'GET', _uri('/api/sync/pending', {'device': device}));
    final list = (m?['commands'] as List?) ?? const [];
    return [for (final c in list) if (c is Map) c.cast<String, dynamic>()];
  }

  Future<bool> ackCommand(
    String device,
    String id,
    String status, {
    String detail = '',
  }) async {
    return await _request('POST', _uri('/api/sync/ack'), body: {
          'device': device,
          'id': id,
          'status': status,
          'detail': detail,
        }) !=
        null;
  }

  Future<bool> saveRunPlan(String device, Map<String, dynamic> plan) async {
    return await _request('POST', _uri('/api/workouts/plans'),
            body: {'device': device, ...plan}) !=
        null;
  }

  Future<List<Map<String, dynamic>>> runPlans(String device) async {
    final m = await _request(
        'GET', _uri('/api/workouts/plans', {'device': device}));
    final list = (m?['plans'] as List?) ?? const [];
    return [for (final p in list) if (p is Map) p.cast<String, dynamic>()];
  }

  Future<bool> scheduleRun(String device, Map<String, dynamic> sched) async {
    return await _request('POST', _uri('/api/workouts/schedule'),
            body: {'device': device, ...sched}) !=
        null;
  }

  Future<List<Map<String, dynamic>>> runSchedules(String device) async {
    final m = await _request(
        'GET', _uri('/api/workouts/schedule', {'device': device}));
    final list = (m?['schedules'] as List?) ?? const [];
    return [for (final s in list) if (s is Map) s.cast<String, dynamic>()];
  }

  Future<bool> saveEvent(String device, Map<String, dynamic> ev) async {
    return await _request('POST', _uri('/api/events'),
            body: {'device': device, ...ev}) !=
        null;
  }

  Future<List<SleepStage>> sleepStages(String device,
      {int limit = 10000}) async {
    final m = await _request(
        'GET',
        _uri('/api/health/sleep_stages',
            {'device': device, 'limit': '$limit'}));
    final list = (m?['stages'] as List?) ?? const [];
    // Gadgetbridge HuaweiSleepSessionProvider: 1 light, 2 rem, 3 deep, 4 awake, 5 nap(light).
    // Prefer the raw `status` byte from the band when valid (1..5) so older
    // rows written under the old shifted table self-heal on read.
    const nameToStatus = {'light': 1, 'rem': 2, 'deep': 3, 'awake': 4};
    return [
      for (final raw in list)
        if (raw is Map)
          () {
            final rawStatus = (raw['status'] as num?)?.toInt() ?? 0;
            final code = (rawStatus >= 1 && rawStatus <= 5)
                ? rawStatus
                : (nameToStatus[raw['name']?.toString()] ?? rawStatus);
            return SleepStage((raw['ts'] as num?)?.toInt() ?? 0, code);
          }(),
    ];
  }

  Future<Uint8List?> createAndFetchWatchface({
    required String name,
    required String bgColor,
    required String accentColor,
    String style = 'chalkboard',
    int? readiness,
    String? readinessLabel,
    int? avgHr,
    double? ctl,
    double? tsb,
  }) async {
    final res = await _request('POST', _uri('/api/watchfaces/create'), body: {
      'name': name,
      'style': style,
      'bgColor': bgColor,
      'accentColor': accentColor,
      if (readiness != null) 'readiness': readiness,
      if (readinessLabel != null) 'readinessLabel': readinessLabel,
      if (avgHr != null) 'avgHr': avgHr,
      if (ctl != null) 'ctl': ctl,
      if (tsb != null) 'tsb': tsb,
    });
    final fn = res?['fileName']?.toString();
    if (fn == null || fn.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client
          .getUrl(_uri('/api/watchfaces/${Uri.encodeComponent(fn)}'))
          .timeout(timeout);
      final r = await req.close().timeout(timeout);
      if (r.statusCode != 200) return null;
      final builder = BytesBuilder();
      await for (final chunk in r) {
        builder.add(chunk);
      }
      return builder.toBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Names of `.hwt` faces already sitting in the server's watchface library.
  Future<List<String>> listServerWatchfaces() async {
    final m = await _request('GET', _uri('/api/watchfaces'));
    if (m == null) return const [];
    final list = (m['watchfaces'] as List?) ?? const [];
    return [
      for (final e in list)
        if ((e as Map)['fileName'] != null) e['fileName'].toString(),
    ];
  }

  /// Raw `.hwt` bytes for a named face in the server library.
  Future<Uint8List?> fetchWatchfaceBytes(String fileName) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client
          .getUrl(_uri('/api/watchfaces/${Uri.encodeComponent(fileName)}'))
          .timeout(timeout);
      final r = await req.close().timeout(timeout);
      if (r.statusCode != 200) return null;
      final builder = BytesBuilder();
      await for (final chunk in r) {
        builder.add(chunk);
      }
      return builder.toBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<StravaStatsSnapshot?> stravaStats() async {
    final m = await _request('GET', _uri('/api/strava/stats'));
    if (m == null) return null;
    return StravaStatsSnapshot.fromJson(m);
  }

  Future<List<StravaActivity>> stravaActivities({
    int limit = 100,
    int offset = 0,
    String sport = '',
  }) async {
    final q = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (sport.isNotEmpty) 'sport': sport,
    };
    final m = await _request('GET', _uri('/api/strava/activities', q));
    final list = (m?['activities'] as List?) ?? const [];
    return [
      for (final raw in list)
        if (raw is Map) StravaActivity.fromJson(raw.cast<String, dynamic>()),
    ];
  }

  Future<StravaActivityDetail?> stravaActivityDetail(String id) async {
    final clean = id.replaceFirst('strava:', '');
    final m = await _request(
        'GET', _uri('/api/strava/activities/${Uri.encodeComponent(clean)}'));
    if (m == null) return null;
    return StravaActivityDetail.fromJson(m);
  }

  Future<bool> triggerStravaSync() async {
    final m = await _request('POST', _uri('/api/strava/sync'), body: const {});
    return m?['ok'] == true;
  }

  Future<PmcSnapshot?> pmc(String device, {int days = 90}) async {
    final m = await _request(
        'GET', _uri('/api/analytics/pmc', {'device': device, 'days': '$days'}));
    if (m == null) return null;
    return PmcSnapshot.fromJson(m);
  }

  Future<HeatPacesSnapshot?> heatPaces(
    String device, {
    double? tempC,
    double? rhPct,
  }) async {
    final q = <String, String>{
      'device': device,
      if (tempC != null) 'temp_c': tempC.toStringAsFixed(1),
      if (rhPct != null) 'rh_pct': rhPct.toStringAsFixed(0),
    };
    final m = await _request('GET', _uri('/api/analytics/paces', q));
    if (m == null) return null;
    return HeatPacesSnapshot.fromJson(m);
  }

  /// Every workout hua-node holds (band + synced Strava history), newest first.
  Future<List<ServerWorkout>> workoutList(
    String device, {
    int limit = 200,
    String sport = 'all',
  }) async {
    final m = await _request(
        'GET',
        _uri('/api/workouts/list', {
          'device': device,
          'limit': '$limit',
          'sport': sport,
        }));
    final list = (m?['workouts'] as List?) ?? const [];
    return [
      for (final raw in list)
        if (raw is Map) ServerWorkout.fromJson(raw.cast<String, dynamic>()),
    ];
  }

/// numbers directly instead of aggregating samples itself.

  Future<MetricSeries?> metricSeries(
    String device, {
    required String metric,
    required String period,
  }) async {
    final m = await _request(
        'GET',
        _uri('/api/metrics/series', {
          'device': device,
          'metric': metric,
          'period': period,
        }));
    if (m == null) return null;
    return MetricSeries.fromJson(m);
  }

  Future<RunDeepDive?> runAnalytics(String id, {String device = 'default'}) async {
    final clean = id.replaceFirst('strava:', '');
    final m = await _request(
      'GET',
      _uri('/api/analytics/run/${Uri.encodeComponent(clean)}', {'device': device}),
    );
    if (m == null) return null;
    return RunDeepDive.fromJson(m);
  }

  Future<bool> annotateWorkout(Map<String, dynamic> payload) async {
    final m = await _request('POST', _uri('/api/workouts/annotate'), body: payload);
    return m?['ok'] == true;
  }

  Future<Uint8List?> fetchWorkoutFitBytes(String canonicalId) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(
          _uri('/api/workouts/fit/${Uri.encodeComponent(canonicalId)}'));
      _headers.forEach(req.headers.set);
      final res = await req.close().timeout(timeout);
      if (res.statusCode >= 300) return null;
      final chunks = <int>[];
      await for (final c in res) {
        chunks.addAll(c);
      }
      return Uint8List.fromList(chunks);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>?> fetchFitMeta(String canonicalId) async {
    return _request('GET', _uri('/api/workouts/fit/${Uri.encodeComponent(canonicalId)}', {'meta': '1'}));
  }

  Future<({bool ok, String message})> pushWorkoutToStrava(
    String canonicalId, {
    String device = 'default',
  }) async {
    final m = await _request(
      'POST',
      _uri('/api/strava/push/${Uri.encodeComponent(canonicalId)}',
          {'device': device}),
      body: const {},
    );
    if (m == null) return (ok: false, message: 'Server unreachable');
    if (m['ok'] == true) {
      return (
        ok: true,
        message: m['status'] == 'already_synced'
            ? 'Already synced to Strava'
            : 'Pushed to Strava (${m['status']})',
      );
    }
    return (
      ok: false,
      message: m['error']?.toString() ?? 'Strava push failed',
    );
  }

  Future<List<ShoeItem>> shoes(String device) async {
    final m = await _request('GET', _uri('/api/shoes', {'device': device}));
    final list = (m?['shoes'] as List?) ?? const [];
    return [
      for (final raw in list)
        if (raw is Map) ShoeItem.fromJson(raw.cast<String, dynamic>()),
    ];
  }

  Future<OverviewSnapshot?> overview(
    String device, {
    String granularity = 'week',
    String range = '3M',
    String sport = 'run',
  }) async {
    final m = await _request(
      'GET',
      _uri('/api/analytics/overview', {
        'device': device,
        'granularity': granularity,
        'range': range,
        'sport': sport,
      }),
    );
    if (m == null) return null;
    return OverviewSnapshot.fromJson(m);
  }

  Future<Map<String, dynamic>?> patchProfile(Map<String, dynamic> patch) async {
    return _request('PATCH', _uri('/api/profile'), body: patch);
  }

  /// Fitness percentiles (VO2max, BMI, race speeds) from server reference tables.
  Future<Map<String, dynamic>?> percentiles(String device) async {
    return _request(
      'GET',
      _uri('/api/analytics/percentiles', {'device': device}),
      timeoutOverride: const Duration(seconds: 20),
    );
  }

  /// Calendar month: runs, manual marks, events, plans and schedules.
  Future<Map<String, dynamic>?> calendar(
    String device, {
    required String from,
    required String to,
  }) async {
    return _request(
      'GET',
      _uri('/api/calendar', {'device': device, 'from': from, 'to': to}),
    );
  }

  /// Mark a day as run (or explicitly not run) and/or attach a note.
  Future<bool> markCalendarDay(
    String device, {
    required String date,
    bool? ran,
    String? note,
  }) async {
    final out = await _request('POST', _uri('/api/calendar/mark'), body: {
      'device': device,
      'date': date,
      'ran': ran,
      'note': note,
    });
    return out != null;
  }

  // ---- Weekly AI planner ----
  Future<Map<String, dynamic>?> plannerPrefs(String device) async =>
      await _request('GET', _uri('/api/planner/prefs', {'device': device}));

  Future<bool> plannerSavePrefs(
      String device, Map<String, dynamic> prefs) async {
    return await _request('POST', _uri('/api/planner/prefs'),
            body: {'device': device, 'prefs': prefs}) !=
        null;
  }

  Future<Map<String, dynamic>?> plannerLatest(String device) async =>
      await _request('GET', _uri('/api/planner/latest', {'device': device}));

  Future<Map<String, dynamic>?> plannerGenerate(String device,
      {bool force = false}) async {
    return await _request(
      'POST',
      _uri('/api/planner/generate'),
      body: {'device': device, 'force': force},
      timeoutOverride: const Duration(seconds: 60),
    );
  }

  Future<bool> plannerSessionDone(
    String device, {
    required String date,
    required String title,
    String? sessionId,
    bool done = true,
  }) async {
    return await _request('POST', _uri('/api/planner/session/done'), body: {
      'device': device,
      'date': date,
      'title': title,
      if (sessionId != null) 'session_id': sessionId,
      'done': done,
    }) !=
        null;
  }

  Future<bool> plannerAccept(String device) async =>
      await _request('POST', _uri('/api/planner/accept'), body: {'device': device}) !=
      null;

  Future<bool> plannerDismiss(String device) async =>
      await _request('POST', _uri('/api/planner/dismiss'), body: {'device': device}) !=
      null;

  Future<RiskSnapshot?> risk(String device) async {
    final m = await _request('GET', _uri('/api/analytics/risk', {'device': device}));
    if (m == null) return null;
    return RiskSnapshot.fromJson(m);
  }

  Future<RecordsSnapshot?> records(String device) async {
    final m = await _request(
        'GET', _uri('/api/analytics/records', {'device': device}));
    if (m == null) return null;
    return RecordsSnapshot.fromJson(m);
  }

  Future<AchievementsSnapshot?> achievements(String device) async {
    final m = await _request(
        'GET', _uri('/api/analytics/achievements', {'device': device}));
    if (m == null) return null;
    return AchievementsSnapshot.fromJson(m);
  }

  static int _sleepTs(SleepFrame f) {
    final b = f.timestampBytes;
    if (b.length >= 4) {
      final v = (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
      if (v > 1000000000 && v < 4102444800) return v;
    }
    return 0;
  }
}

/// Server-computed bucket series for one metric. The app renders these
/// numbers directly instead of aggregating samples itself.
class MetricSeries {
  final String metric;
  final String period;
  final List<({String label, String detail, int min, int avg, int max, int value})> buckets;
  final Map<String, dynamic> totals;

  const MetricSeries({
    required this.metric,
    required this.period,
    required this.buckets,
    required this.totals,
  });

  factory MetricSeries.fromJson(Map<String, dynamic> m) => MetricSeries(
        metric: m['metric']?.toString() ?? '',
        period: m['period']?.toString() ?? '',
        buckets: [
          for (final raw in (m['buckets'] as List?) ?? const [])
            if (raw is Map)
              (
                label: raw['label']?.toString() ?? '',
                detail: raw['detail']?.toString() ?? '',
                min: (raw['min'] as num?)?.toInt() ?? 0,
                avg: (raw['avg'] as num?)?.toInt() ?? 0,
                max: (raw['max'] as num?)?.toInt() ?? 0,
                value: (raw['value'] as num?)?.toInt() ?? 0,
              ),
        ],
        totals: ((m['totals'] as Map?) ?? const {}).cast<String, dynamic>(),
      );
}

class ServerState {
  final int lastSampleTs;
  final int sampleCount;
  final FitnessTotalsResponse? latestTotals;

  ServerState({
    required this.lastSampleTs,
    required this.sampleCount,
    this.latestTotals,
  });

  factory ServerState.fromJson(Map<String, dynamic> m) {
    final t = m['latestTotals'];
    return ServerState(
      lastSampleTs: (m['lastSampleTs'] as num?)?.toInt() ?? 0,
      sampleCount: (m['sampleCount'] as num?)?.toInt() ?? 0,
      latestTotals: t is Map<String, dynamic>
          ? FitnessTotalsResponse(
              totalSteps: (t['steps'] as num?)?.toInt() ?? 0,
              totalCalories: (t['calories'] as num?)?.toInt() ?? 0,
              totalDistance: (t['distance'] as num?)?.toInt() ?? 0,
            )
          : null,
    );
  }
}

class DailyRollup {
  final String day;
  final int steps;
  final int calories;
  final int distance;
  final int hrAvg;
  final int hrMin;
  final int hrMax;

  DailyRollup({
    required this.day,
    required this.steps,
    required this.calories,
    required this.distance,
    required this.hrAvg,
    required this.hrMin,
    required this.hrMax,
  });
}

class HealthSummary {
  final List<DailyRollup> daily;
  final FitnessTotalsResponse? latestTotals;
  final int sampleCount;

  HealthSummary({
    required this.daily,
    this.latestTotals,
    required this.sampleCount,
  });

  factory HealthSummary.fromJson(Map<String, dynamic> m) {
    final daily = ((m['daily'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((d) => DailyRollup(
              day: d['day'] as String? ?? '',
              steps: (d['steps'] as num?)?.toInt() ?? 0,
              calories: (d['calories'] as num?)?.toInt() ?? 0,
              distance: (d['distance'] as num?)?.toInt() ?? 0,
              hrAvg: (d['hrAvg'] as num?)?.toInt() ?? -1,
              hrMin: (d['hrMin'] as num?)?.toInt() ?? -1,
              hrMax: (d['hrMax'] as num?)?.toInt() ?? -1,
            ))
        .toList();
    final t = m['latestTotals'];
    return HealthSummary(
      daily: daily,
      sampleCount: (m['sampleCount'] as num?)?.toInt() ?? 0,
      latestTotals: t is Map<String, dynamic>
          ? FitnessTotalsResponse(
              totalSteps: (t['steps'] as num?)?.toInt() ?? 0,
              totalCalories: (t['calories'] as num?)?.toInt() ?? 0,
              totalDistance: (t['distance'] as num?)?.toInt() ?? 0,
            )
          : null,
    );
  }
}

class HealthAnalytics {
  final int days;
  final int? readinessScore;
  final String readinessLabel;
  final List<({String name, int impact, String detail})> components;
  final Map<String, dynamic> baselines;
  final Map<String, int> sleepBreakdown;
  final Map<String, dynamic> physiology;
  final Map<String, dynamic> predictions;
  final List<Map<String, dynamic>> events;
  final List<Map<String, dynamic>> daily;
  final List<({String level, String title, String detail})> insights;

  HealthAnalytics({
    this.days = 30,
    required this.readinessScore,
    required this.readinessLabel,
    required this.components,
    required this.baselines,
    required this.sleepBreakdown,
    this.physiology = const {},
    this.predictions = const {},
    this.events = const [],
    required this.daily,
    required this.insights,
  });

  factory HealthAnalytics.fromJson(Map<String, dynamic> m) {
    final r = (m['readiness'] as Map?)?.cast<String, dynamic>() ?? {};
    final comps = ((r['components'] as List?) ?? const [])
        .whereType<Map>()
        .map((c) => (
              name: c['name']?.toString() ?? '',
              impact: (c['impact'] as num?)?.toInt() ?? 0,
              detail: c['detail']?.toString() ?? '',
            ))
        .toList();
    final sbRaw = (m['sleepBreakdown'] as Map?) ?? {};
    final ins = ((m['insights'] as List?) ?? const [])
        .whereType<Map>()
        .map((i) => (
              level: i['level']?.toString() ?? 'info',
              title: i['title']?.toString() ?? '',
              detail: i['detail']?.toString() ?? '',
            ))
        .toList();
    return HealthAnalytics(
      days: (m['days'] as num?)?.toInt() ?? 30,
      readinessScore: (r['score'] as num?)?.toInt(),
      readinessLabel: r['label']?.toString() ?? 'Ready',
      components: comps,
      baselines: (m['baselines'] as Map?)?.cast<String, dynamic>() ?? {},
      sleepBreakdown: {
        for (final e in sbRaw.entries)
          e.key.toString(): (e.value as num?)?.toInt() ?? 0,
      },
      physiology: (m['physiology'] as Map?)?.cast<String, dynamic>() ?? {},
      predictions: (m['predictions'] as Map?)?.cast<String, dynamic>() ?? {},
      events: ((m['events'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      daily: ((m['daily'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      insights: ins,
    );
  }
}

class StravaAthlete {
  final String id;
  final String name;
  final String city;
  final String sex;
  final double? weightKg;

  const StravaAthlete({
    required this.id,
    required this.name,
    this.city = '',
    this.sex = '',
    this.weightKg,
  });

  factory StravaAthlete.fromJson(Map<String, dynamic> m) {
    final first = m['firstname']?.toString() ?? '';
    final last = m['lastname']?.toString() ?? '';
    final full = '$first $last'.trim();
    return StravaAthlete(
      id: m['id']?.toString() ?? '',
      name: full.isEmpty ? (m['username']?.toString() ?? 'Athlete') : full,
      city: m['city']?.toString() ?? '',
      sex: m['sex']?.toString() ?? '',
      weightKg: (m['weight'] as num?)?.toDouble(),
    );
  }
}

class StravaGear {
  final String id;
  final String name;
  final String brand;
  final String model;
  final double distanceM;
  final bool primary;
  final String activityType;

  const StravaGear({
    required this.id,
    required this.name,
    this.brand = '',
    this.model = '',
    this.distanceM = 0,
    this.primary = false,
    this.activityType = 'Run',
  });

  factory StravaGear.fromJson(Map<String, dynamic> m) => StravaGear(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        brand: m['brand_name']?.toString() ?? '',
        model: m['model_name']?.toString() ?? '',
        distanceM: (m['distance'] as num?)?.toDouble() ?? 0,
        primary: m['primary_gear'] == true,
        activityType: m['activity_type']?.toString() ?? 'Run',
      );
}

class StravaBestEffort {
  final String name;
  final double distanceM;
  final int elapsedSec;
  final int movingSec;
  final String? startDate;
  final int? prRank;
  final String activityId;

  const StravaBestEffort({
    required this.name,
    required this.distanceM,
    required this.elapsedSec,
    required this.movingSec,
    this.startDate,
    this.prRank,
    this.activityId = '',
  });

  factory StravaBestEffort.fromJson(Map<String, dynamic> m) => StravaBestEffort(
        name: m['name']?.toString() ?? '',
        distanceM: (m['distance_m'] as num?)?.toDouble() ?? 0,
        elapsedSec: (m['elapsed_time'] as num?)?.toInt() ?? 0,
        movingSec: (m['moving_time'] as num?)?.toInt() ?? 0,
        startDate: m['start_date']?.toString(),
        prRank: (m['pr_rank'] as num?)?.toInt(),
        activityId: m['activity_id']?.toString() ?? '',
      );
}

class StravaActivity {
  final String id;
  final String name;
  final String sportType;
  final DateTime? startDate;
  final double distanceM;
  final int movingSec;
  final int elapsedSec;
  final double elevationGainM;
  final double? avgSpeed;
  final double? avgHr;
  final double? maxHr;
  final double? avgCadence;
  final double? calories;
  final String? deviceName;
  final String? gearId;
  final int prCount;
  final bool hasGps;

  const StravaActivity({
    required this.id,
    required this.name,
    required this.sportType,
    this.startDate,
    this.distanceM = 0,
    this.movingSec = 0,
    this.elapsedSec = 0,
    this.elevationGainM = 0,
    this.avgSpeed,
    this.avgHr,
    this.maxHr,
    this.avgCadence,
    this.calories,
    this.deviceName,
    this.gearId,
    this.prCount = 0,
    this.hasGps = false,
  });

  int get startEpochSec =>
      startDate == null ? 0 : startDate!.millisecondsSinceEpoch ~/ 1000;

  factory StravaActivity.fromJson(Map<String, dynamic> m) => StravaActivity(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? 'Workout',
        sportType: m['sport_type']?.toString() ?? m['type']?.toString() ?? 'Run',
        startDate: DateTime.tryParse(m['start_date']?.toString() ?? ''),
        distanceM: (m['distance'] as num?)?.toDouble() ?? 0,
        movingSec: (m['moving_time'] as num?)?.toInt() ?? 0,
        elapsedSec: (m['elapsed_time'] as num?)?.toInt() ?? 0,
        elevationGainM: (m['total_elevation_gain'] as num?)?.toDouble() ?? 0,
        avgSpeed: (m['average_speed'] as num?)?.toDouble(),
        avgHr: (m['average_heartrate'] as num?)?.toDouble(),
        maxHr: (m['max_heartrate'] as num?)?.toDouble(),
        avgCadence: (m['average_cadence'] as num?)?.toDouble(),
        calories: (m['calories'] as num?)?.toDouble(),
        deviceName: m['device_name']?.toString(),
        gearId: m['gear_id']?.toString(),
        prCount: (m['pr_count'] as num?)?.toInt() ?? 0,
        hasGps: m['has_gps_stream'] == true,
      );
}

class StravaActivityDetail {
  final StravaActivity activity;
  final List<Map<String, dynamic>> laps;
  final List<StravaBestEffort> bestEfforts;
  final List<Map<String, dynamic>> segmentEfforts;

  const StravaActivityDetail({
    required this.activity,
    this.laps = const [],
    this.bestEfforts = const [],
    this.segmentEfforts = const [],
  });

  factory StravaActivityDetail.fromJson(Map<String, dynamic> m) =>
      StravaActivityDetail(
        activity: StravaActivity.fromJson(
            (m['activity'] as Map?)?.cast<String, dynamic>() ?? const {}),
        laps: ((m['laps'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList(),
        bestEfforts: ((m['best_efforts'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => StravaBestEffort.fromJson(e.cast<String, dynamic>()))
            .toList(),
        segmentEfforts: ((m['segment_efforts'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList(),
      );
}

class StravaStatsSnapshot {
  final String source;
  final StravaAthlete? athlete;
  final int allRunCount;
  final double allRunDistM;
  final int allRunTimeSec;
  final int ytdRunCount;
  final double ytdRunDistM;
  final int recentRunCount;
  final double recentRunDistM;
  final List<StravaGear> gear;
  final List<StravaBestEffort> bestEffortsPr;
  final int totalActivities;

  const StravaStatsSnapshot({
    required this.source,
    this.athlete,
    this.allRunCount = 0,
    this.allRunDistM = 0,
    this.allRunTimeSec = 0,
    this.ytdRunCount = 0,
    this.ytdRunDistM = 0,
    this.recentRunCount = 0,
    this.recentRunDistM = 0,
    this.gear = const [],
    this.bestEffortsPr = const [],
    this.totalActivities = 0,
  });

  factory StravaStatsSnapshot.fromJson(Map<String, dynamic> m) {
    final st = (m['stats'] as Map?)?.cast<String, dynamic>() ?? const {};
    final allRun =
        (st['all_run_totals'] as Map?)?.cast<String, dynamic>() ?? const {};
    final ytdRun =
        (st['ytd_run_totals'] as Map?)?.cast<String, dynamic>() ?? const {};
    final recRun =
        (st['recent_run_totals'] as Map?)?.cast<String, dynamic>() ?? const {};
    final counts = (m['counts'] as Map?)?.cast<String, dynamic>() ?? const {};
    final athRaw = (m['athlete'] as Map?)?.cast<String, dynamic>();
    return StravaStatsSnapshot(
      source: m['source']?.toString() ?? 'unknown',
      athlete: athRaw != null ? StravaAthlete.fromJson(athRaw) : null,
      allRunCount: (allRun['count'] as num?)?.toInt() ?? 0,
      allRunDistM: (allRun['distance'] as num?)?.toDouble() ?? 0,
      allRunTimeSec: (allRun['moving_time'] as num?)?.toInt() ?? 0,
      ytdRunCount: (ytdRun['count'] as num?)?.toInt() ?? 0,
      ytdRunDistM: (ytdRun['distance'] as num?)?.toDouble() ?? 0,
      recentRunCount: (recRun['count'] as num?)?.toInt() ?? 0,
      recentRunDistM: (recRun['distance'] as num?)?.toDouble() ?? 0,
      gear: ((m['gear'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => StravaGear.fromJson(e.cast<String, dynamic>()))
          .toList(),
      bestEffortsPr: ((m['best_efforts_pr'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => StravaBestEffort.fromJson(e.cast<String, dynamic>()))
          .toList(),
      totalActivities: (counts['activities'] as num?)?.toInt() ?? 0,
    );
  }
}

class PmcSnapshot {
  final double runCtl;
  final double runAtl;
  final double runTsb;
  final double monotony7d;
  final bool monotonyFlag;
  final double? vdotCurrent;
  final double? effectiveVo2max30d;
  final double? hmShapePct;
  final double? marathonShapePct;
  final Map<String, int> predictionsSec;
  final ({double? z1, double? z2, double? z3}) tid30dPct;
  final List<String> multiSignalFlags;
  final List<Map<String, dynamic>> series;
  final double? bmiValue;
  final String? bmiCategory;

  const PmcSnapshot({
    this.runCtl = 0,
    this.runAtl = 0,
    this.runTsb = 0,
    this.monotony7d = 0,
    this.monotonyFlag = false,
    this.vdotCurrent,
    this.effectiveVo2max30d,
    this.hmShapePct,
    this.marathonShapePct,
    this.predictionsSec = const {},
    this.tid30dPct = (z1: null, z2: null, z3: null),
    this.multiSignalFlags = const [],
    this.series = const [],
    this.bmiValue,
    this.bmiCategory,
  });

  factory PmcSnapshot.fromJson(Map<String, dynamic> m) {
    final latest = (m['latest_day'] as Map?)?.cast<String, dynamic>() ?? const {};
    final pmc = (latest['pmc'] as Map?)?.cast<String, dynamic>() ?? const {};
    final fit = (latest['fitness'] as Map?)?.cast<String, dynamic>() ?? const {};
    final rdy = (latest['readiness'] as Map?)?.cast<String, dynamic>() ?? const {};
    final predsRaw = (fit['predictions_s'] as Map?) ?? const {};
    final tidWin = (m['tid_windows'] as Map?)?.cast<String, dynamic>() ?? const {};
    final t30 = ((tidWin['30d'] as Map?)?['pct'] as Map?) ?? const {};
    return PmcSnapshot(
      runCtl: (pmc['run_ctl'] as num?)?.toDouble() ?? 0,
      runAtl: (pmc['run_atl'] as num?)?.toDouble() ?? 0,
      runTsb: (pmc['run_tsb'] as num?)?.toDouble() ?? 0,
      monotony7d: (pmc['monotony_7d'] as num?)?.toDouble() ?? 0,
      monotonyFlag: pmc['monotony_flag'] == true,
      vdotCurrent: (fit['vdot_current'] as num?)?.toDouble(),
      effectiveVo2max30d: (fit['effective_vo2max_30d'] as num?)?.toDouble(),
      hmShapePct: (fit['hm_shape_pct'] as num?)?.toDouble(),
      marathonShapePct: (fit['marathon_shape_pct'] as num?)?.toDouble(),
      predictionsSec: {
        for (final e in predsRaw.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      },
      tid30dPct: (
        z1: (t30['z1_easy'] as num?)?.toDouble(),
        z2: (t30['z2_moderate'] as num?)?.toDouble(),
        z3: (t30['z3_hard'] as num?)?.toDouble(),
      ),
      multiSignalFlags: ((rdy['multi_signal_flags'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      series: ((m['series'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      bmiValue: ((latest['recovery'] as Map?)?['bmi'] as Map?)?['value'] is num
          ? (((latest['recovery'] as Map)['bmi'] as Map)['value'] as num).toDouble()
          : null,
      bmiCategory: ((latest['recovery'] as Map?)?['bmi'] as Map?)?['category']
          ?.toString(),
    );
  }
}

class PaceZoneBand {
  final List<int> baseSecPerKm;
  final List<int> adjustedSecPerKm;

  const PaceZoneBand({
    required this.baseSecPerKm,
    required this.adjustedSecPerKm,
  });

  factory PaceZoneBand.fromJson(Map<String, dynamic> m) => PaceZoneBand(
        baseSecPerKm: ((m['base_sec_per_km'] as List?) ?? const [0, 0])
            .map((e) => (e as num).toInt())
            .toList(),
        adjustedSecPerKm: ((m['adjusted_sec_per_km'] as List?) ?? const [0, 0])
            .map((e) => (e as num).toInt())
            .toList(),
      );
}

class HeatPacesSnapshot {
  final double baseVdot;
  final double? tempC;
  final double? rhPct;
  final double? dewPointC;
  final double heatPenaltyPct;
  final Map<String, PaceZoneBand> zones;

  const HeatPacesSnapshot({
    required this.baseVdot,
    this.tempC,
    this.rhPct,
    this.dewPointC,
    this.heatPenaltyPct = 0,
    this.zones = const {},
  });

  factory HeatPacesSnapshot.fromJson(Map<String, dynamic> m) {
    final wx = (m['weather_applied'] as Map?)?.cast<String, dynamic>();
    final zRaw = (m['zones'] as Map?) ?? const {};
    return HeatPacesSnapshot(
      baseVdot: (m['base_vdot'] as num?)?.toDouble() ?? 30,
      tempC: (wx?['temp_c'] as num?)?.toDouble(),
      rhPct: (wx?['rh_pct'] as num?)?.toDouble(),
      dewPointC: (wx?['dew_point_c'] as num?)?.toDouble(),
      heatPenaltyPct: (wx?['heat_penalty_pct'] as num?)?.toDouble() ?? 0,
      zones: {
        for (final e in zRaw.entries)
          if (e.value is Map)
            e.key.toString():
                PaceZoneBand.fromJson((e.value as Map).cast<String, dynamic>()),
      },
    );
  }
}

class RunScrubPoint {
  final int tSec;
  final int distM;
  final double? paceSecPerKm;
  final double? gapSecPerKm;
  final double? hrBpm;
  final double? altM;
  final int? cadenceSpm;
  /// Running dynamics from 17/0A (null when the band did not report them).
  final int? strideMm;
  final int? gctMs;
  final int? vertOscMm;
  final int? forePct;
  final int? midPct;
  final int? backPct;
  final bool hrSuspect;

  const RunScrubPoint({
    required this.tSec,
    required this.distM,
    this.paceSecPerKm,
    this.gapSecPerKm,
    this.hrBpm,
    this.altM,
    this.cadenceSpm,
    this.strideMm,
    this.gctMs,
    this.vertOscMm,
    this.forePct,
    this.midPct,
    this.backPct,
    this.hrSuspect = false,
  });

  factory RunScrubPoint.fromJson(Map<String, dynamic> m) => RunScrubPoint(
        tSec: (m['t_s'] as num?)?.toInt() ?? 0,
        distM: (m['dist_m'] as num?)?.toInt() ?? 0,
        paceSecPerKm: (m['pace_sec_per_km'] as num?)?.toDouble(),
        gapSecPerKm: (m['gap_sec_per_km'] as num?)?.toDouble(),
        hrBpm: (m['hr_bpm'] as num?)?.toDouble(),
        altM: (m['alt_m'] as num?)?.toDouble(),
        cadenceSpm: (m['cadence_spm'] as num?)?.toInt(),
        strideMm: (m['stride_mm'] as num?)?.toInt(),
        gctMs: (m['gct_ms'] as num?)?.toInt(),
        vertOscMm: (m['vert_osc_mm'] as num?)?.toInt(),
        forePct: (m['fore_pct'] as num?)?.toInt(),
        midPct: (m['mid_pct'] as num?)?.toInt(),
        backPct: (m['back_pct'] as num?)?.toInt(),
        hrSuspect: m['hr_suspect'] == true,
      );
}

class RunDeepDive {
  final String canonicalId;
  final double? avgGapSecPerKm;
  final double? avgGhapSecPerKm;
  final double? elevGainM;
  /// Where the elevation profile came from: band, or srtm30m terrain.
  final String? elevSource;
  final double? trimp;
  final double? avgHrBpm;
  /// Distance of the run this effort was found inside.
  final double? runDistanceKm;
  final bool insideLongerRun;
  final double? maxHrBpm;
  final double? efGap;
  final double? decouplingPct;
  final String? decouplingRating;
  final double cadenceLockPct;
  final double? dewPointC;
  final double? heatPenaltyPct;
  final List<RunScrubPoint> scrubPoints;
  final List<RunGpsPoint> trackPoints;
  final Map<String, dynamic>? annotation;
  /// Running dynamics from 17/0A (null when the band did not report them).
  final RunningForm? form;
  /// Oxygen/pace model outputs (Daniels 1979 + Friel EF).
  final RunningEfficiency? efficiency;
  /// Per-km splits cut from the band's measured distance/time stream.
  final List<RunSplit> splits;
  /// Zone time the band itself computed (17/08 tags 0x50-0x5A).
  final BandZones? bandZones;

  const RunDeepDive({
    required this.canonicalId,
    this.avgGapSecPerKm,
    this.avgGhapSecPerKm,
    this.elevGainM,
    this.elevSource,
    this.trimp,
    this.avgHrBpm,
    this.runDistanceKm,
    this.insideLongerRun = false,
    this.maxHrBpm,
    this.efGap,
    this.decouplingPct,
    this.decouplingRating,
    this.cadenceLockPct = 0,
    this.dewPointC,
    this.heatPenaltyPct,
    this.scrubPoints = const [],
    this.trackPoints = const [],
    this.annotation,
    this.form,
    this.efficiency,
    this.splits = const [],
    this.bandZones,
  });

  factory RunDeepDive.fromJson(Map<String, dynamic> m) {
    final a = (m['analytics'] as Map?)?.cast<String, dynamic>() ?? const {};
    final sum = (a['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    final q = (a['quality'] as Map?)?.cast<String, dynamic>() ?? const {};
    final ld = (a['load'] as Map?)?.cast<String, dynamic>() ?? const {};
    final phy = (a['physiology'] as Map?)?.cast<String, dynamic>() ?? const {};
    final dec = (phy['decoupling'] as Map?)?.cast<String, dynamic>() ?? const {};
    final sc = (a['scrub_series'] as Map?)?.cast<String, dynamic>() ?? const {};
    final wx = (m['weather'] as Map?)?.cast<String, dynamic>();
    final tpRaw = (a['track_points'] as List?) ?? const [];
    return RunDeepDive(
      canonicalId: a['canonical_id']?.toString() ?? '',
      avgGapSecPerKm: (sum['avg_gap_sec_per_km'] as num?)?.toDouble(),
      avgGhapSecPerKm: (sum['avg_ghap_sec_per_km'] as num?)?.toDouble(),
      elevGainM: (sum['elev_gain_m'] as num?)?.toDouble(),
      elevSource: sum['elev_source']?.toString(),
      trimp: (ld['trimp'] as num?)?.toDouble(),
      avgHrBpm: (sum['avg_hr_bpm'] as num?)?.toDouble(),
      maxHrBpm: (sum['max_hr_bpm'] as num?)?.toDouble(),
      efGap: (phy['efficiency_factor_gap'] as num?)?.toDouble(),
      decouplingPct: (dec['pa_hr_pct'] as num?)?.toDouble(),
      decouplingRating: dec['rating']?.toString(),
      cadenceLockPct: (q['cadence_lock_pct'] as num?)?.toDouble() ?? 0,
      dewPointC: (wx?['dew_point_c'] as num?)?.toDouble(),
      heatPenaltyPct: (wx?['heat_penalty_pct'] as num?)?.toDouble(),
      scrubPoints: ((sc['points'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => RunScrubPoint.fromJson(e.cast<String, dynamic>()))
          .toList(),
      trackPoints: [
        for (final row in tpRaw)
          if (row is List && row.length >= 4) RunGpsPoint.fromList(row),
      ],
      annotation: (m['annotation'] as Map?)?.cast<String, dynamic>(),
      form: (a['form'] as Map?) == null
          ? null
          : RunningForm.fromJson((a['form'] as Map).cast<String, dynamic>()),
      splits: ((sum['splits'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => RunSplit.fromJson(e.cast<String, dynamic>()))
          .toList(),
      bandZones: sum['band_zones'] is Map
          ? BandZones.fromJson(
              (sum['band_zones'] as Map).cast<String, dynamic>())
          : null,
      efficiency: (a['efficiency'] as Map?) == null
          ? null
          : RunningEfficiency.fromJson(
              (a['efficiency'] as Map).cast<String, dynamic>()),
    );
  }
}

/// One kilometre split from the band's measured distance/time stream.
class RunSplit {
  final int km;
  final bool partial;
  final int distanceM;
  final int seconds;
  final double? paceSecPerKm;
  final double? avgHrBpm;
  final double? elevGainM;
  final double? elevLossM;
  final double? avgCadenceSpm;

  const RunSplit({
    required this.km,
    this.partial = false,
    required this.distanceM,
    required this.seconds,
    this.paceSecPerKm,
    this.avgHrBpm,
    this.elevGainM,
    this.elevLossM,
    this.avgCadenceSpm,
  });

  factory RunSplit.fromJson(Map<String, dynamic> m) => RunSplit(
        km: (m['km'] as num?)?.toInt() ?? 0,
        partial: m['partial'] == true,
        distanceM: (m['distance_m'] as num?)?.toInt() ?? 0,
        seconds: (m['seconds'] as num?)?.toInt() ?? 0,
        paceSecPerKm: (m['pace_s_per_km'] as num?)?.toDouble(),
        avgHrBpm: (m['avg_hr_bpm'] as num?)?.toDouble(),
        elevGainM: (m['elev_gain_m'] as num?)?.toDouble(),
        elevLossM: (m['elev_loss_m'] as num?)?.toDouble(),
        avgCadenceSpm: (m['avg_cadence_spm'] as num?)?.toDouble(),
      );
}

/// Zone model the band used itself: six bounds plus five closed-zone seconds.
class BandZones {
  final String mode;
  final List<int> bounds;
  final List<int> seconds;
  /// Seconds in the run that sit slower than the first bound.
  final int belowZ1S;
  final int totalS;

  const BandZones({
    required this.mode,
    required this.bounds,
    required this.seconds,
    this.belowZ1S = 0,
    this.totalS = 0,
  });

  factory BandZones.fromJson(Map<String, dynamic> m) => BandZones(
        mode: m['mode']?.toString() ?? 'bpm',
        bounds: [
          for (final v in (m['bounds'] as List?) ?? const []) (v as num).toInt(),
        ],
        seconds: [
          for (final v in (m['seconds'] as List?) ?? const []) (v as num).toInt(),
        ],
        belowZ1S: (m['below_z1_s'] as num?)?.toInt() ?? 0,
        totalS: (m['total_s'] as num?)?.toInt() ?? 0,
      );
}

/// One averaged running-dynamics statistic with its literature reference range.
class FormStat {
  final int n;
  final double avg;
  final double min;
  final double max;
  final double? low;
  final double? high;
  final String? ref;

  const FormStat({
    required this.n,
    required this.avg,
    required this.min,
    required this.max,
    this.low,
    this.high,
    this.ref,
  });

  factory FormStat.fromJson(Map<String, dynamic> m) {
    final r = (m['reference'] as Map?)?.cast<String, dynamic>() ?? const {};
    final typical = (r['typical'] as List?) ?? const [];
    return FormStat(
      n: (m['n'] as num?)?.toInt() ?? 0,
      avg: (m['avg'] as num?)?.toDouble() ?? 0,
      min: (m['min'] as num?)?.toDouble() ?? 0,
      max: (m['max'] as num?)?.toDouble() ?? 0,
      low: (r['low'] as num?)?.toDouble() ??
          (typical.isNotEmpty ? (typical.first as num).toDouble() : null),
      high: (r['high'] as num?)?.toDouble() ??
          (typical.length > 1 ? (typical.last as num).toDouble() : null),
      ref: r['ref']?.toString(),
    );
  }

  /// True when the average sits inside the cited reference window.
  bool? get inRange {
    if (low == null || high == null) return null;
    return avg >= low! && avg <= high!;
  }
}

class RunningForm {
  final int samples;
  final FormStat? cadence;
  final FormStat? groundContact;
  final FormStat? verticalOscillation;
  final FormStat? strideLength;
  final double? forePct;
  final double? midPct;
  final double? backPct;
  final String? provenance;

  const RunningForm({
    required this.samples,
    this.cadence,
    this.groundContact,
    this.verticalOscillation,
    this.strideLength,
    this.forePct,
    this.midPct,
    this.backPct,
    this.provenance,
  });

  factory RunningForm.fromJson(Map<String, dynamic> m) {
    FormStat? stat(String key) {
      final v = m[key];
      return v is Map ? FormStat.fromJson(v.cast<String, dynamic>()) : null;
    }

    final fs = (m['foot_strike'] as Map?)?.cast<String, dynamic>();
    return RunningForm(
      samples: (m['samples'] as num?)?.toInt() ?? 0,
      cadence: stat('cadence'),
      groundContact: stat('ground_contact'),
      verticalOscillation: stat('vertical_oscillation'),
      strideLength: stat('stride_length'),
      forePct: (fs?['fore_pct'] as num?)?.toDouble(),
      midPct: (fs?['mid_pct'] as num?)?.toDouble(),
      backPct: (fs?['back_pct'] as num?)?.toDouble(),
      provenance: (m['provenance'] as Map?)?['ref']?.toString(),
    );
  }

  bool get isEmpty =>
      cadence == null &&
      groundContact == null &&
      verticalOscillation == null &&
      strideLength == null;
}

class RunningEfficiency {
  final double? vo2AtPace;
  final double? pctVo2maxUsed;
  final double? efficiencyFactor;
  final double? cardiacDriftPct;

  const RunningEfficiency({
    this.vo2AtPace,
    this.pctVo2maxUsed,
    this.efficiencyFactor,
    this.cardiacDriftPct,
  });

  factory RunningEfficiency.fromJson(Map<String, dynamic> m) => RunningEfficiency(
        vo2AtPace: (m['vo2_at_pace_ml_kg_min'] as num?)?.toDouble(),
        pctVo2maxUsed: (m['pct_vo2max_used'] as num?)?.toDouble(),
        efficiencyFactor: (m['efficiency_factor'] as num?)?.toDouble(),
        cardiacDriftPct: (m['cardiac_drift_pct'] as num?)?.toDouble(),
      );

  bool get isEmpty =>
      vo2AtPace == null && pctVo2maxUsed == null && efficiencyFactor == null;
}

class RunGpsPoint {
  final double lat;
  final double lon;
  final int tSec;
  final int distM;
  final double? gapSecPerKm;
  final int? hrBpm;

  const RunGpsPoint({
    required this.lat,
    required this.lon,
    required this.tSec,
    required this.distM,
    this.gapSecPerKm,
    this.hrBpm,
  });

  factory RunGpsPoint.fromList(List row) => RunGpsPoint(
        lat: (row[0] as num).toDouble(),
        lon: (row[1] as num).toDouble(),
        tSec: (row[2] as num).toInt(),
        distM: (row[3] as num).toInt(),
        gapSecPerKm: row.length > 4 && row[4] is num
            ? (row[4] as num).toDouble()
            : null,
        hrBpm: row.length > 5 && row[5] is num ? (row[5] as num).toInt() : null,
      );
}

class ShoeItem {
  final String shoeId;
  final String name;
  final int loggedDistanceM;
  final int maxDistanceM;
  final bool active;

  const ShoeItem({
    required this.shoeId,
    required this.name,
    this.loggedDistanceM = 0,
    this.maxDistanceM = 700000,
    this.active = true,
  });

  factory ShoeItem.fromJson(Map<String, dynamic> m) => ShoeItem(
        shoeId: m['shoe_id']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        loggedDistanceM: (m['logged_distance_m'] as num?)?.toInt() ?? 0,
        maxDistanceM: (m['max_distance_m'] as num?)?.toInt() ?? 700000,
        active: m['active'] != false,
      );
}

class OverviewSnapshot {
  final String granularity;
  final String range;
  final int allSportStreakWeeks;
  final int longestStreakWeeks;
  final int runStreakWeeks;
  final int eddingtonKm;
  final int eddingtonNeeded;
  final int eddingtonNextKm;
  final List<Map<String, dynamic>> currentWeek;
  final List<Map<String, dynamic>> weeklyBars;
  final int elevActualM;
  final int elevEquivalentM;
  final CumulativeCurve? cumulative;
  final List<Map<String, dynamic>> heatmap;

  const OverviewSnapshot({
    this.granularity = 'week',
    this.range = '3M',
    this.allSportStreakWeeks = 0,
    this.longestStreakWeeks = 0,
    this.runStreakWeeks = 0,
    this.eddingtonKm = 0,
    this.eddingtonNeeded = 0,
    this.eddingtonNextKm = 1,
    this.currentWeek = const [],
    this.weeklyBars = const [],
    this.elevActualM = 0,
    this.elevEquivalentM = 0,
    this.cumulative,
    this.heatmap = const [],
  });

  factory OverviewSnapshot.fromJson(Map<String, dynamic> m) {
    final st = (m['streaks'] as Map?)?.cast<String, dynamic>() ?? const {};
    final all = (st['all_sport'] as Map?)?.cast<String, dynamic>() ?? const {};
    final run = (st['running'] as Map?)?.cast<String, dynamic>() ?? const {};
    final ed = (m['eddington'] as Map?)?.cast<String, dynamic>() ?? const {};
    final cum = (m['cumulative'] as Map?)?.cast<String, dynamic>();
    final elev = (m['elevation'] as Map?)?.cast<String, dynamic>() ?? const {};
    return OverviewSnapshot(
      granularity: m['granularity']?.toString() ?? 'week',
      range: m['range']?.toString() ?? '3M',
      allSportStreakWeeks: (all['current_weeks'] as num?)?.toInt() ?? 0,
      longestStreakWeeks: (all['longest_weeks'] as num?)?.toInt() ?? 0,
      runStreakWeeks: (run['current_weeks'] as num?)?.toInt() ?? 0,
      eddingtonKm: (ed['number_km'] as num?)?.toInt() ?? 0,
      eddingtonNeeded: (ed['runs_needed_for_next'] as num?)?.toInt() ?? 0,
      eddingtonNextKm: (ed['next_target_km'] as num?)?.toInt() ?? 1,
      currentWeek: ((m['current_week'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      weeklyBars: ((m['weekly_bars'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      elevActualM: (elev['actual_m'] as num?)?.toInt() ?? 0,
      elevEquivalentM: (elev['equivalent_m'] as num?)?.toInt() ?? 0,
      cumulative: cum != null ? CumulativeCurve.fromJson(cum) : null,
      heatmap: ((m['heatmap'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
    );
  }
}

class CumulativeCurve {
  final String mode;
  final String currentLabel;
  final String previousLabel;
  final int totalDays;
  final int todayDay;
  final List<double> currentKm;
  final List<double> previousKm;
  final double deltaKm;

  const CumulativeCurve({
    required this.mode,
    required this.currentLabel,
    required this.previousLabel,
    required this.totalDays,
    required this.todayDay,
    required this.currentKm,
    required this.previousKm,
    required this.deltaKm,
  });

  factory CumulativeCurve.fromJson(Map<String, dynamic> m) => CumulativeCurve(
        mode: m['mode']?.toString() ?? 'ytd',
        currentLabel: m['current_label']?.toString() ?? '',
        previousLabel: m['previous_label']?.toString() ?? '',
        totalDays: (m['total_days'] as num?)?.toInt() ?? 365,
        todayDay: (m['today_day'] as num?)?.toInt() ?? 1,
        currentKm: ((m['current_km'] as List?) ?? const [])
            .map((e) => (e as num).toDouble())
            .toList(),
        previousKm: ((m['previous_km'] as List?) ?? const [])
            .map((e) => (e as num).toDouble())
            .toList(),
        deltaKm: (m['delta_km'] as num?)?.toDouble() ?? 0,
      );
}

class RecordEffort {
  final int rank;
  final String canonicalId;
  final String? stravaId;
  final String title;
  final String date;
  final int distanceM;
  final int elapsedSec;
  final double paceSecPerKm;
  final double speedKmh;
  final double? avgHrBpm;
  /// Distance of the run this effort was found inside.
  final double? runDistanceKm;
  final bool insideLongerRun;

  const RecordEffort({
    required this.rank,
    required this.canonicalId,
    this.stravaId,
    required this.title,
    required this.date,
    required this.distanceM,
    required this.elapsedSec,
    required this.paceSecPerKm,
    required this.speedKmh,
    this.avgHrBpm,
    this.runDistanceKm,
    this.insideLongerRun = false,
  });

  factory RecordEffort.fromJson(Map<String, dynamic> m) => RecordEffort(
        rank: (m['rank'] as num?)?.toInt() ?? 1,
        canonicalId: m['canonical_id']?.toString() ?? '',
        stravaId: m['strava_id']?.toString(),
        title: m['title']?.toString() ?? 'Run',
        date: m['date']?.toString() ?? '',
        distanceM: (m['distance_m'] as num?)?.toInt() ?? 0,
        elapsedSec: (m['elapsed_s'] as num?)?.toInt() ?? 0,
        paceSecPerKm: (m['pace_sec_per_km'] as num?)?.toDouble() ?? 0,
        speedKmh: (m['speed_kmh'] as num?)?.toDouble() ?? 0,
        avgHrBpm: (m['avg_hr_bpm'] as num?)?.toDouble(),
        runDistanceKm: (m['run_distance_km'] as num?)?.toDouble(),
        insideLongerRun: m['inside_longer_run'] == true,
      );
}

/// One workout as hua-node knows it (band, Strava history already synced in,
/// or both merged into one canonical entry). No live Strava API call.
class ServerWorkout {
  final String canonicalId;
  final String source; // band | strava | both | unknown
  final String sportFamily;
  final String title;
  final String date;
  final int distanceM;
  final int movingS;
  final double elevGainM;
  final double? avgHrBpm;
  final double? maxHrBpm;
  final String? gearId;
  final int? bandNumber;
  final bool hasGps;

  const ServerWorkout({
    required this.canonicalId,
    required this.source,
    required this.sportFamily,
    required this.title,
    required this.date,
    required this.distanceM,
    required this.movingS,
    this.elevGainM = 0,
    this.avgHrBpm,
    this.maxHrBpm,
    this.gearId,
    this.bandNumber,
    this.hasGps = false,
  });

  factory ServerWorkout.fromJson(Map<String, dynamic> m) => ServerWorkout(
        canonicalId: m['canonical_id']?.toString() ?? '',
        source: m['source']?.toString() ?? 'unknown',
        sportFamily: m['sport_family']?.toString() ?? 'other',
        title: m['title']?.toString() ?? 'Workout',
        date: m['date']?.toString() ?? '',
        distanceM: (m['distance_m'] as num?)?.toInt() ?? 0,
        movingS: (m['moving_s'] as num?)?.toInt() ?? 0,
        elevGainM: (m['elev_gain_m'] as num?)?.toDouble() ?? 0,
        avgHrBpm: (m['avg_hr_bpm'] as num?)?.toDouble(),
        maxHrBpm: (m['max_hr_bpm'] as num?)?.toDouble(),
        gearId: m['gear_id']?.toString(),
        bandNumber: (m['band_number'] as num?)?.toInt(),
        hasGps: m['has_gps'] == true,
      );
}

class RiskFlag {
  final String id;
  final String grade;
  final String title;
  final String detail;
  final String evidence;

  const RiskFlag({
    required this.id,
    required this.grade,
    required this.title,
    required this.detail,
    required this.evidence,
  });

  factory RiskFlag.fromJson(Map<String, dynamic> m) => RiskFlag(
        id: m['id']?.toString() ?? '',
        grade: m['grade']?.toString() ?? 'amber',
        title: m['title']?.toString() ?? '',
        detail: m['detail']?.toString() ?? '',
        evidence: m['evidence']?.toString() ?? '',
      );
}

class RiskSnapshot {
  final String asOf;
  final String phase;
  final String riskLevel;
  final List<RiskFlag> flags;
  final double? safeMaxKmToday;
  final double? ctl;
  final double? tsb;
  final String? taperStatus;
  final int? daysToRace;

  const RiskSnapshot({
    required this.asOf,
    required this.phase,
    required this.riskLevel,
    this.flags = const [],
    this.safeMaxKmToday,
    this.ctl,
    this.tsb,
    this.taperStatus,
    this.daysToRace,
  });

  factory RiskSnapshot.fromJson(Map<String, dynamic> m) {
    final inputs = (m['inputs'] as Map?)?.cast<String, dynamic>() ?? const {};
    final taper = (m['taper'] as Map?)?.cast<String, dynamic>();
    return RiskSnapshot(
      asOf: m['as_of']?.toString() ?? '',
      phase: m['phase']?.toString() ?? 'maintenance',
      riskLevel: m['risk_level']?.toString() ?? 'green',
      flags: ((m['flags'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => RiskFlag.fromJson(e.cast<String, dynamic>()))
          .toList(),
      safeMaxKmToday: (m['safe_max_km_today'] as num?)?.toDouble(),
      ctl: (inputs['ctl'] as num?)?.toDouble(),
      tsb: (inputs['tsb'] as num?)?.toDouble(),
      taperStatus: taper?['status']?.toString(),
      daysToRace: (m['days_to_race'] as num?)?.toInt(),
    );
  }
}

class RecordsSnapshot {
  final List<String> distances;
  final Map<String, List<RecordEffort>> records;

  const RecordsSnapshot({
    this.distances = const [],
    this.records = const {},
  });

  factory RecordsSnapshot.fromJson(Map<String, dynamic> m) {
    final recRaw = (m['records'] as Map?) ?? const {};
    return RecordsSnapshot(
      distances: ((m['distances'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      records: {
        for (final e in recRaw.entries)
          e.key.toString(): ((e.value as List?) ?? const [])
              .whereType<Map>()
              .map((x) => RecordEffort.fromJson(x.cast<String, dynamic>()))
              .toList(),
      },
    );
  }
}

class AchievementsSnapshot {
  final List<Map<String, dynamic>> trophies;
  final Map<String, List<Map<String, dynamic>>> runMedals;

  const AchievementsSnapshot({
    this.trophies = const [],
    this.runMedals = const {},
  });

  factory AchievementsSnapshot.fromJson(Map<String, dynamic> m) {
    final rmRaw = (m['run_medals'] as Map?) ?? const {};
    return AchievementsSnapshot(
      trophies: ((m['trophies'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      runMedals: {
        for (final e in rmRaw.entries)
          e.key.toString(): ((e.value as List?) ?? const [])
              .whereType<Map>()
              .map((x) => x.cast<String, dynamic>())
              .toList(),
      },
    );
  }
}

Map<String, dynamic>? _decodeJsonMap(String raw) {
  final decoded = jsonDecode(raw);
  return decoded is Map<String, dynamic> ? decoded : null;
}
