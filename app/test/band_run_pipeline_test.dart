// Regression: the 2026-12-08 10:10Z band-synced run.
//
// The band's 2C GPS blob carries only ts/lat/lon, so the stored track had no
// heart rate and the workout detail sheet showed "No time-series stream". HR
// now comes from the band's own minute samples (quality.hr_source =
// band_minute_samples, 100% coverage) and cadence from steps/duration.
//
// The payload below is the unedited server response for that run, with the
// scrub series thinned to every 20th point and the track to every 40th.
import 'dart:convert';

import 'package:app/data/health_api.dart';
import 'package:app/ui/design/app_theme.dart';
import 'package:app/ui/design/zen_charts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _dec8Response = r'''{"analytics":{"schema_version":1,"science_version":4,"canonical_id":"w_1796724602_run","quality":{"gps_points_raw":2594,"gps_outliers_removed":1,"hr_coverage_pct":100,"hr_source":"band_minute_samples","cadence_lock_s":0,"cadence_lock_pct":0,"cadence_lock_windows_s":[],"usable_for_vo2max":true,"usable_for_decoupling":false,"exclusion_reasons":[]},"summary":{"title":"run","distance_m":6020,"moving_s":2594,"elapsed_s":2594,"elev_gain_m":0,"elev_loss_m":0,"avg_speed_mps":2.321,"avg_pace_sec_per_km":430.9,"avg_gap_mps":2.331,"avg_gap_sec_per_km":429.1,"avg_ghap_mps":2.331,"avg_ghap_sec_per_km":429.1,"avg_hr_bpm":167.7,"max_hr_bpm":191,"avg_hrr_pct":80.6,"avg_cadence_spm":156.7},"load":{"trimp":113.4,"load_source":"trimp","hr_zones_5_s":[560,72,104,1043,815],"seiler_zones_s":{"z1_easy":629,"z2_moderate":584,"z3_hard":1381}},"physiology":{"efficiency_factor_gap":0.834,"decoupling":{"pa_hr_pct":null,"rating":null}},"scrub_series":{"bucket_s":13,"points":[{"t_s":1796724603,"dist_m":0,"pace_sec_per_km":null,"gap_sec_per_km":null,"hr_bpm":116.5,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796724862,"dist_m":445,"pace_sec_per_km":721.4,"gap_sec_per_km":721.4,"hr_bpm":133.16666666666666,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796725121,"dist_m":883,"pace_sec_per_km":764.6,"gap_sec_per_km":764.6,"hr_bpm":136,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796725381,"dist_m":1450,"pace_sec_per_km":394.9,"gap_sec_per_km":394.9,"hr_bpm":173.03333333333333,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796725640,"dist_m":2136,"pace_sec_per_km":344.8,"gap_sec_per_km":344.8,"hr_bpm":179.33333333333334,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796725900,"dist_m":2752,"pace_sec_per_km":555.7,"gap_sec_per_km":555.7,"hr_bpm":171,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796726159,"dist_m":3375,"pace_sec_per_km":413.5,"gap_sec_per_km":413.5,"hr_bpm":182.95,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796726418,"dist_m":4080,"pace_sec_per_km":355.7,"gap_sec_per_km":355.7,"hr_bpm":181.3,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796726678,"dist_m":4727,"pace_sec_per_km":1151.6,"gap_sec_per_km":1151.6,"hr_bpm":175.9,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796726937,"dist_m":5307,"pace_sec_per_km":403.1,"gap_sec_per_km":403.1,"hr_bpm":187.8,"alt_m":null,"cadence_spm":null,"hr_suspect":false},{"t_s":1796727196,"dist_m":6038,"pace_sec_per_km":345.7,"gap_sec_per_km":345.7,"hr_bpm":174.13333333333333,"alt_m":null,"cadence_spm":null,"hr_suspect":false}]},"track_points":[[3.12472,101.77612,1796724603,0,null,117],[3.1248,101.77139,1796725121,883,764.6,136],[3.12507,101.77329,1796725640,2136,344.8,179],[3.12534,101.77127,1796726159,3375,413.5,183],[3.1259,101.77107,1796726678,4727,1151.6,176],[3.12561,101.77242,1796727196,6038,345.7,174]]}}''';

void main() {
  final sci = RunDeepDive.fromJson(
      jsonDecode(_dec8Response) as Map<String, dynamic>);

  test('Dec 8 band run parses into a real HR time series', () {
    expect(sci.scrubPoints.length, greaterThanOrEqualTo(2));
    expect(sci.scrubPoints.where((p) => p.hrBpm != null).length,
        sci.scrubPoints.length,
        reason: 'every scrub point must carry HR once the minute samples join');
    expect(sci.avgHrBpm, closeTo(167.7, 0.1));
    expect(sci.maxHrBpm, 191);
    expect(sci.trimp, closeTo(113.4, 0.1));
    expect(sci.avgGapSecPerKm, closeTo(429.1, 0.1));
  });

  test('track points carry gap and heart rate for map + scrub', () {
    expect(sci.trackPoints.length, greaterThanOrEqualTo(2));
    expect(sci.trackPoints.any((p) => p.hrBpm != null), isTrue);
    expect(sci.trackPoints.any((p) => p.gapSecPerKm != null), isTrue);
  });

  testWidgets('scrub chart renders the run instead of the empty state',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // A bare Theme + Directionality is enough for the palette, and avoids the
    // pending system-font relayout frame a MaterialApp leaves at teardown.
    await tester.pumpWidget(Theme(
      data: AppTheme.dark(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ZenRunScrubChart(points: sci.scrubPoints),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('No time-series stream'), findsNothing);
    expect(find.text('HR'), findsOneWidget);
    expect(find.text('GAP'), findsOneWidget);
    // The test binding delivers a system-font message during the test; drain
    // the relayout frame it schedules so teardown has nothing pending.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  });
}
