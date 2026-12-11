// Run chart series coverage.
//
// The run detail shows one shared chart with a tap-to-toggle legend. These tests
// lock the data model the chart depends on: every stream the toggle offers must
// parse from the server payload, and a run without gait data must still render
// the cardio/elevation series.
import 'dart:convert';

import 'package:app/data/health_api.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> scrubPoint({
  double? pace,
  double? gap,
  double? hr,
  double? alt,
  int? cadence,
  int? stride,
  int? vert,
  int? gct,
  int? fore,
  int? back,
}) =>
    {
      't_s': 1796724603,
      'dist_m': 120,
      'pace_sec_per_km': pace,
      'gap_sec_per_km': gap,
      'hr_bpm': hr,
      'alt_m': alt,
      'cadence_spm': cadence,
      'stride_mm': stride,
      'gct_ms': gct,
      'vert_osc_mm': vert,
      'fore_pct': fore,
      'back_pct': back,
      'hr_suspect': false,
    };

void main() {
  test('cardio + elevation series parse (the Dec 8 shape, no gait)', () {
    final p = RunScrubPoint.fromJson(scrubPoint(
      pace: 430.9,
      gap: 429.1,
      hr: 168,
      alt: 42.5,
      cadence: 156,
    ));
    expect(p.paceSecPerKm, closeTo(430.9, 0.01));
    expect(p.gapSecPerKm, closeTo(429.1, 0.01));
    expect(p.hrBpm, 168);
    expect(p.altM, closeTo(42.5, 0.01));
    expect(p.cadenceSpm, 156);
    expect(p.strideMm, isNull);
    expect(p.vertOscMm, isNull);
    expect(p.forePct, isNull);
  });

  test('running-dynamics series parse when 17/0A supplied them', () {
    final p = RunScrubPoint.fromJson(scrubPoint(
      hr: 172,
      cadence: 170,
      stride: 1320,
      vert: 78,
      gct: 236,
      fore: 22,
      back: 18,
    ));
    expect(p.strideMm, 1320);
    expect(p.vertOscMm, 78);
    expect(p.gctMs, 236);
    expect(p.forePct, 22);
    expect(p.backPct, 18);
  });

  test('full analytics payload with mixed series parses end to end', () {
    final payload = {
      'analytics': {
        'canonical_id': 'w_1_run',
        'summary': {'avg_hr_bpm': 160.5, 'max_hr_bpm': 181},
        'quality': {'hr_coverage_pct': 100, 'hr_source': 'band_minute_samples'},
        'load': {'trimp': 100},
        'physiology': {'efficiency_factor_gap': 0.9},
        'scrub_series': {
          'bucket_s': 13,
          'points': [
            scrubPoint(pace: 400, gap: 395, hr: 150, cadence: 168),
            scrubPoint(pace: 410, gap: 402, hr: 158, cadence: 170, stride: 1300, vert: 80),
            scrubPoint(pace: 420, gap: 410, hr: 166, cadence: 172, stride: 1310, vert: 76),
          ],
        },
        'track_points': const [],
      },
    };
    final sci = RunDeepDive.fromJson(
        jsonDecode(jsonEncode(payload)) as Map<String, dynamic>);
    expect(sci.scrubPoints.length, 3);
    expect(sci.scrubPoints.where((p) => p.hrBpm != null).length, 3);
    expect(sci.scrubPoints.where((p) => p.cadenceSpm != null).length, 3);
    // Only 2 points carry stride/vert -> the chart marks that series as partial
    expect(sci.scrubPoints.where((p) => p.strideMm != null).length, 2);
    expect(sci.avgHrBpm, closeTo(160.5, 0.01));
  });
}
