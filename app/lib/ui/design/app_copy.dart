import '../../data/band_controller.dart';

/// One dictionary for the two language modes.
///
/// Simple answers "what does this mean for me today"; Complete keeps the
/// sports-science names and formulas. Screens ask AppCopy instead of
/// hard-coding either vocabulary.
class AppCopy {
  final bool simple;
  const AppCopy(this.simple);

  factory AppCopy.of(BandController controller) => AppCopy(controller.simpleMode);

  String call(String technical, String plain) => simple ? plain : technical;

  // Metrics
  String get vdot => call('VDOT', 'Running level');
  String get ctl => call('CTL', 'Fitness');
  String get atl => call('ATL', 'Fatigue');
  String get tsb => call('TSB', 'Freshness');
  String get trimp => call('TRIMP', 'Effort score');
  String get gap => call('GAP', 'Flat-ground pace');
  String get ef => call('EF', 'Running economy');
  String get decoupling =>
      call('Pa:Hr decoupling', 'Endurance change');
  String get economy => call('Efficiency Factor (EF)', 'Running economy');
  String get mix => call('Seiler 3-zone', 'Effort mix');
  String get karvonen => call('Karvonen HR zones', 'Heart rate zones');
  String get monotony => call('monotony', 'training mix');
  String get variety => call('variety', 'training mix');
  String get vo2 => call('VO2 at pace', 'Effort level');
  String get pctVo2 => call('%VO2max', 'of max');
  String get raceModel => call(
        'Daniels VDOT equivalents; Riegel 1.06-1.08 cross-check.',
        'Predicted race times from your recent runs.',
      );

  String decouplingLabel(double pct) {
    if (pct < -1) {
      return call('Pa:Hr decoupling · neg split', 'Stronger 2nd half');
    }
    if (pct > 1) return call('Cardiac drift', 'Endurance fade');
    return decoupling;
  }

  // Planner
  String planSource(String source) {
    if (source == 'deepseek' || source == 'deepseek-flash') return 'AI plan · DeepSeek';
    return call('Guardrail plan', 'Smart safety plan');
  }

  String get aimedPace => call('Aimed pace', 'Target pace');
  String get predictedFinish => call('Predicted finish', 'Expected finish');

  /// "2:20:00" / "50:00" from seconds.
  static String clock(int? sec) {
    if (sec == null || sec <= 0) return '—';
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '${m}:${s.toString().padLeft(2, '0')}';
  }

  /// "6'38\"/km" from seconds per km.
  static String paceLabel(int? secPerKm) {
    if (secPerKm == null || secPerKm <= 0) return '—';
    return "${secPerKm ~/ 60}'${(secPerKm % 60).toString().padLeft(2, '0')}\"/km";
  }

  /// One compact line for the calendar strip above the month grid.
  String nextEventLine(Map<String, dynamic> e) {
    final km = e['distance_km'];
    final phase = (e['block_phase'] ?? '').toString();
    final aim = (e['aimed_pace_s_km'] as num?)?.toInt() ??
        (e['predicted_pace_s_km'] as num?)?.toInt();
    final parts = <String>[
      (e['name'] ?? 'Race').toString(),
      if (km != null) '$km km',
      shortDate((e['date'] ?? '').toString()),
      if (aim != null) '$aimedPace ${paceLabel(aim)}',
      if (phase.isNotEmpty)
        phase[0].toUpperCase() + phase.substring(1).replaceAll('_', ' '),
    ];
    return parts.join(' · ');
  }

  String guardrail(String raw) {
    final s = raw.toLowerCase();
    if (s.contains('weekly cap')) {
      final km = RegExp(r'[\d.]+').firstMatch(raw)?.group(0) ?? '';
      return simple ? 'Max $km km this week' : raw;
    }
    if (s.contains('single-run')) {
      final km = RegExp(r'[\d.]+').firstMatch(raw)?.group(0) ?? '';
      return simple ? 'Longest run $km km' : raw;
    }
    if (s.contains('easy only')) return simple ? 'Easy running only' : raw;
    if (s.contains('achilles')) return simple ? 'Achilles protection' : raw;
    if (s.contains('deload: sleep_debt')) {
      return simple ? 'Recovery week (low sleep)' : 'Deload · sleep debt';
    }
    if (s.contains('deload: tsb')) {
      return simple ? 'Recovery week (high fatigue)' : 'Deload · TSB below -15';
    }
    return raw;
  }

  String get plannerFootnote => call(
        'Deterministic guardrails first: volume cap, single-run cap, intensity gate, exact VDOT pace bands.',
        'Plans automatically respect your safe limits for volume, sleep and soreness.',
      );

  String infoNote(String technical, String plainHelp) =>
      simple ? plainHelp : technical;

  static const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const days = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
  ];

  /// "Mon, Dec 14" from ISO.
  static String humanDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
  }

  /// "Dec 7" — compact axis label shared by the charts.
  static String shortDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return '${months[d.month - 1]} ${d.day}';
  }

  /// Bar widths for band zone rows. <Z1 and Z1..Z5 share one denominator so
  /// 9m can never render as wide as 34m.
  static List<double> zoneFractions(int belowZ1S, List<int> seconds) {
    var maxSec = belowZ1S > 0 ? belowZ1S : 0;
    for (final v in seconds) {
      if (v > maxSec) maxSec = v;
    }
    if (maxSec <= 0) return [for (var i = 0; i <= seconds.length; i++) 0.0];
    return [
      belowZ1S / maxSec,
      for (final v in seconds) v / maxSec,
    ];
  }
}
