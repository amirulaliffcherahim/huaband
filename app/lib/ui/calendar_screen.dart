import 'package:flutter/material.dart';

import '../data/band_controller.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/blurred_sheet.dart';
import 'design/zen_card.dart';
import 'design/app_copy.dart';
import 'run_detail_screen.dart';

/// Month calendar of training: runs (detected), manual run marks, planned
/// sessions, race events and notes. All data comes from hua-node.
class CalendarScreen extends StatefulWidget {
  final BandController controller;
  const CalendarScreen({super.key, required this.controller});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _month; // first day of the visible month
  Map<String, dynamic>? _data;
  Map<String, dynamic>? _planner;
  String _device = '';
  bool _loading = true;
  int _loadGen = 0;

  BandController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    c.calendarRevision.addListener(_onCalendarRevision);
    _load();
  }

  void _onCalendarRevision() {
    if (mounted) _load();
  }

  @override
  void dispose() {
    c.calendarRevision.removeListener(_onCalendarRevision);
    super.dispose();
  }

  String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    final api = c.api;
    if (api == null) {
      setState(() => _loading = false);
      return;
    }
    final first = DateTime(_month.year, _month.month, 1);
    final last = DateTime(_month.year, _month.month + 1, 0);
    setState(() => _loading = true);
    final gen = ++_loadGen;
    _device = c.serverDevice;
    final data = await api.calendar(
      _device,
      from: _iso(first),
      to: _iso(last),
    );
    final planner = await api.plannerLatest(_device);
    if (!mounted || gen != _loadGen) return;
    setState(() {
      _data = data;
      _planner = (planner?['plan'] as Map?)?.cast<String, dynamic>();
      _loading = false;
    });
  }

  List<Map<String, dynamic>> _list(String key) => [
        for (final v in (_data?[key] as List?) ?? const [])
          if (v is Map) v.cast<String, dynamic>(),
      ];

  List<Map<String, dynamic>> _runsOn(String date) =>
      _list('runs').where((r) => r['date'] == date).toList();

  Map<String, dynamic>? _markOn(String date) {
    for (final m in _list('marks')) {
      if (m['date'] == date) return m;
    }
    return null;
  }

  List<Map<String, dynamic>> _eventsOn(String date) =>
      _list('events').where((e) => e['date'] == date).toList();

  List<Map<String, dynamic>> _painOn(String date) =>
      _list('pain').where((e) => e['date'] == date).toList();

  String _painLabel(Map<String, dynamic> e) {
    final site = (e['site'] ?? 'pain').toString();
    final s = e['soreness'];
    final cap = site[0].toUpperCase() + site.substring(1);
    return s == null ? cap : '$cap soreness · $s/5';
  }

  List<Map<String, dynamic>> _scheduledFor(DateTime day) {
    // repeat is a Mon..Sun bitfield (bit 0 = Monday).
    final bit = 1 << (day.weekday - 1);
    return _list('schedules')
        .where((s) => s['enabled'] != false)
        .where((s) => ((s['repeat'] as num?)?.toInt() ?? 0) & bit != 0)
        .toList();
  }

  void _shiftMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    // The band MAC arrives after bonding/auto-connect; without it the server
    // has no device bucket and every day looks empty.
    final dev = c.serverDevice;
    if (dev.isNotEmpty && dev != _device) {
      _device = dev;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final p = context.palette;
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = first.weekday - 1; // Monday-first grid
    final today = DateTime.now();
    final todayIso = _iso(today);
    final monthLabel = '${_monthNames[_month.month - 1]} ${_month.year}';

    return RefreshIndicator(
      color: p.accent,
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16,
            96 + MediaQuery.paddingOf(context).bottom),
        children: [
          ZenHeader(
            'Calendar',
            subtitle: 'Runs, plans, races and notes',
            actions: [
              IconButton(
                onPressed: () => _shiftMonth(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              IconButton(
                onPressed: () => _shiftMonth(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          Row(
            children: [
              Text(monthLabel, style: AppType.cardTitle(p.textPrimary)),
              const Spacer(),
              if (_loading)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: p.accent),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_planner != null && _planner!['status'] == 'draft') ...[
            ZenCard(
              onTap: _openReview,
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, size: 20, color: p.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Next week\x27s plan ready',
                            style: AppType.rowTitle(p.textPrimary)),
                        const SizedBox(height: 2),
                        Text(
                          _planSummary(),
                          style: AppType.caption(p.textMuted, size: 11),
                        ),
                      ],
                    ),
                  ),
                  Text('Review',
                      style: AppType.caption(p.accent, size: 11.5)),
                  Icon(Icons.chevron_right_rounded,
                      size: 18, color: p.accent),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if ((_data?['next_event'] as Map?) != null) ...[
            Builder(builder: (ctx) {
              final ev = (_data!['next_event'] as Map).cast<String, dynamic>();
              final copy = AppCopy(c.simpleMode);
              return ZenCard(
                onTap: () async {
                  final iso = (ev['date'] ?? '').toString();
                  final day = DateTime.tryParse(iso);
                  if (day == null) return;
                  setState(() => _month = DateTime(day.year, day.month));
                  await _load();
                  if (!mounted) return;
                  await _openDay(day, iso);
                },
                child: Row(
                  children: [
                    Icon(Icons.flag_rounded, size: 18, color: p.chartWarn),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(copy.nextEventLine(ev),
                          style: AppType.body(p.textPrimary, size: 12.5)),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: p.textMuted),
                  ],
                ),
              );
            }),
            const SizedBox(height: 12),
          ],
          ZenCard(
            child: Column(
              children: [
                Row(
                  children: [
                    for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                      Expanded(
                        child: Center(
                          child: Text(d,
                              style:
                                  AppType.caption(p.textMuted, size: 11)),
                        ),
                      ),
                    SizedBox(
                      width: 38,
                      child: Center(
                        child: Text('Wk',
                            style: AppType.caption(p.textMuted, size: 10)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (var week = 0;
                    week * 7 < leading + daysInMonth;
                    week++)
                  Row(
                    children: [
                      for (var slot = 0; slot < 7; slot++)
                        Expanded(
                          child: _dayCell(
                            p,
                            dayNumber: week * 7 + slot - leading + 1,
                            daysInMonth: daysInMonth,
                            todayIso: todayIso,
                          ),
                        ),
                      SizedBox(
                        width: 38,
                        child: _weekKm(p, week * 7 - leading + 1, daysInMonth),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                _legend(p),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _monthSummary(p),
        ],
      ),
    );
  }

  Widget _dayCell(
    AppPalette p, {
    required int dayNumber,
    required int daysInMonth,
    required String todayIso,
  }) {
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox(height: 46);
    }
    final day = DateTime(_month.year, _month.month, dayNumber);
    final iso = _iso(day);
    final runs = _runsOn(iso);
    final mark = _markOn(iso);
    final events = _eventsOn(iso);
final planned = _scheduledFor(day).isNotEmpty || _sessionsOn(iso).isNotEmpty;
    final ran = runs.isNotEmpty || mark?['ran'] == true;
    final isToday = iso == todayIso;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _openDay(day, iso),
      child: Container(
        height: 46,
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: isToday ? p.accent.withValues(alpha: 0.12) : null,
          borderRadius: BorderRadius.circular(10),
          border: isToday
              ? Border.all(color: p.accent.withValues(alpha: 0.55))
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('$dayNumber',
                style: AppType.numeric(
                    ran ? p.textPrimary : p.textMuted,
                    size: 12.5,
                    weight: ran ? 700 : 500)),
            const SizedBox(height: 3),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Adherence without extra labels: past planned + not run is a
                // hollow ring; future planned is blue; done is filled teal.
                if (planned && ran) _dot(kRan),
                if (planned && !ran && iso.compareTo(todayIso) >= 0)
                  _dot(kPlanned),
                if (planned && !ran && iso.compareTo(todayIso) < 0)
                  _ring(kPlanned),
                if (!planned && ran) _dot(kRan),
                if (_painOn(iso).isNotEmpty) _dot(kPain),
                if (events.isNotEmpty) _dot(kEvent),
                if (mark?['note'] != null &&
                    (mark!['note'] as String).isNotEmpty)
                  _dot(p.textMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Fixed semantic colours: teal ran, sky planned, gold event, coral pain.
  static const kRan = Color(0xFF2DD4BF);
  static const kPlanned = Color(0xFF60A5FA);
  static const kEvent = Color(0xFFF59E0B);
  static const kPain = Color(0xFFFB7185);

  Widget _dot(Color color) => Container(
        width: 5,
        height: 5,
        margin: const EdgeInsets.symmetric(horizontal: 1.2),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );

  Widget _ring(Color color) => Container(
        width: 5,
        height: 5,
        margin: const EdgeInsets.symmetric(horizontal: 1.2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color.withValues(alpha: 0.65), width: 1),
        ),
      );

  /// Total run km for the Monday-Sunday row starting at [firstDayNumber].
  Widget _weekKm(AppPalette p, int firstDayNumber, int daysInMonth) {
    var metres = 0.0;
    for (var d = firstDayNumber; d < firstDayNumber + 7; d++) {
      if (d < 1 || d > daysInMonth) continue;
      final iso = _iso(DateTime(_month.year, _month.month, d));
      metres += _runsOn(iso)
          .fold<double>(0, (a, r) => a + ((r['distance_m'] as num?) ?? 0));
    }
    final km = metres / 1000;
    return Center(
      child: Text(
        km > 0 ? '${km.toStringAsFixed(1)}k' : '—',
        style: AppType.numeric(km > 0 ? p.textSecondary : p.textMuted,
            size: 10.5, weight: 600),
      ),
    );
  }



  Widget _legend(AppPalette p) => Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          _legendItem(p, kRan, 'Ran'),
          _legendItem(p, kPlanned, 'Planned'),
          _legendItem(p, kEvent, 'Event'),
          _legendItem(p, kPain, 'Pain'),
          _legendItem(p, p.textMuted, 'Note'),
        ],
      );

  Widget _legendItem(AppPalette p, Color color, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _dot(color),
          const SizedBox(width: 4),
          Text(label, style: AppType.caption(p.textMuted, size: 10.5)),
        ],
      );

  Widget _monthSummary(AppPalette p) {
    final runs = _list('runs');
    final km = runs.fold<double>(
        0, (a, r) => a + ((r['distance_m'] as num?)?.toDouble() ?? 0));
    final seconds = runs.fold<int>(
        0, (a, r) => a + ((r['moving_s'] as num?)?.toInt() ?? 0));
    return ZenCard(
      child: Row(
        children: [
          Expanded(
            child: _stat(p, '${runs.length}', 'runs'),
          ),
          Expanded(
            child: _stat(p, '${(km / 1000).toStringAsFixed(1)} km', 'distance'),
          ),
          Expanded(
            child: _stat(
                p, '${seconds ~/ 3600}h${(seconds % 3600) ~/ 60}m', 'time'),
          ),
        ],
      ),
    );
  }

  Widget _stat(AppPalette p, String value, String label) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style: AppType.numeric(p.textPrimary, size: 18, weight: 720)),
          Text(label, style: AppType.caption(p.textMuted, size: 11)),
        ],
      );

  String _planSummary() {
    if (_planner == null) return '';
    final plan = (_planner!['plan'] as Map?)?.cast<String, dynamic>() ?? const {};
    final days = (plan['days'] as List?) ?? const [];
    var runs = 0;
    var km = 0.0;
    var cal = 0;
    for (final d in days) {
      if (d is! Map) continue;
      for (final s in (d['sessions'] as List?) ?? const []) {
        if (s is! Map) continue;
        final t = s['type']?.toString();
        if (t == 'run') {
          runs++;
          km += (s['distance_km'] as num?)?.toDouble() ?? 0;
        } else if (t == 'calisthenics') {
          cal++;
        }
      }
    }
    final src = _planner!['source']?.toString() ?? 'plan';
    return '$runs runs (${km.toStringAsFixed(1)} km) · $cal calisthenics · '
        '${AppCopy(c.simpleMode).planSource(src)}';
  }

  Future<void> _openReview() async {
    if (_planner == null) return;
    final plan = (_planner!['plan'] as Map?)?.cast<String, dynamic>() ?? const {};
    final days = (plan['days'] as List?) ?? const [];
    final copy = AppCopy(c.simpleMode);
    final phase = plan['block_phase']?.toString() ?? '';
    final target = (plan['target_event'] as Map?)?.cast<String, dynamic>();
    final aim = (plan['aimed_race_pace'] as Map?)?.cast<String, dynamic>();
    final aimS = (aim?['s_per_km'] as num?)?.toInt();
    final wave = (plan['wave'] as Map?)?.cast<String, dynamic>();
    final iq = (plan['running_iq'] as Map?)?.cast<String, dynamic>();
    final iqLast = (iq?['last_outcome'] as Map?)?.cast<String, dynamic>();
    final waveWeek = (wave?['wave_week'] as num?)?.toInt();
    final waveLoad = (wave?['load_weeks'] as num?)?.toInt();
    final wavePattern = wave?['wave_pattern']?.toString() ?? '';
    final iqProtocol = iqLast?['protocol']?.toString();
    final iqOutcome = iqLast?['outcome']?.toString();
    final phaseBits = <String>[
      if (phase.isNotEmpty)
        phase[0].toUpperCase() + phase.substring(1).replaceAll('_', ' '),
      if (target != null && target['name'] != null) target['name'].toString(),
      if (aimS != null) '${copy.aimedPace} ${AppCopy.paceLabel(aimS)}',
      if (wave != null && waveWeek != null)
        'Wave ${waveWeek}/${waveLoad ?? '?'} · ${wavePattern}',
      if (wave != null && wave['is_valley_week'] == true)
        copy.call('Valley (absorption week)', 'Easy recovery week'),
      if (iqProtocol != null)
        'IQ: ${iqProtocol} · ${iqOutcome ?? ''}',
    ];
    final chips = <String>{
      for (final raw in (plan['guardrails_applied'] as List?) ?? const [])
        copy.guardrail(raw.toString()),
    };
    final action = await showBlurredSheet<String>(
      context,
      title: 'Next week · review',
      builder: (ctx) {
        final px = ctx.palette;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              plan['coach_summary']?.toString() ?? '',
              style: AppType.body(px.textSecondary, size: 12.5),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final g in chips)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: px.fill,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(g,
                        style: AppType.caption(px.textMuted, size: 10)),
                  ),
              ],
            ),
            if (((plan['active_overrides'] as List?) ?? const []).isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: px.highlight.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  ((plan['active_overrides'] as List?) ?? const [])
                      .map((e) => e.toString())
                      .join(' · '),
                  style: AppType.caption(px.highlight, size: 11),
                ),
              ),
            ],
            if (((plan['rule_checks'] as List?) ?? const []).isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in plan['rule_checks'] as List)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: px.fill,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(c.toString(),
                          style: AppType.caption(px.textSecondary, size: 10)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            if (phaseBits.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.stacked_line_chart_rounded,
                        size: 15, color: px.accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(phaseBits.join(' · '),
                          style: AppType.caption(px.accent, size: 11.5)),
                    ),
                  ],
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final d in days)
                    if (d is Map)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppCopy.humanDate(d['date']?.toString() ?? ''),
                              style: AppType.label(px.textPrimary, size: 12),
                            ),
                            if (d['day_intensity'] == 'rest')
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Row(
                                  children: [
                                    Icon(Icons.bedtime_outlined,
                                        size: 14, color: px.textMuted),
                                    const SizedBox(width: 6),
                                    Text('Full rest',
                                        style: AppType.caption(px.textMuted,
                                            size: 11.5)),
                                  ],
                                ),
                              )
                            else
                              for (final s in (d['sessions'] as List?) ?? const [])
                                if (s is Map)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(_sessionIcon(s['type']?.toString()),
                                            size: 14, color: px.textMuted),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            '${_slotLabel(s['slot'])}'
                                            '${s['title']}'
                                            '${s['distance_km'] != null ? ' · ${s['distance_km']} km' : ''}'
                                            '${s['pace_band'] != null ? ' · ${s['pace_band']}' : ''}'
                                            '${s['finish_by'] != null ? ' · finish by ${s['finish_by']}' : ''}'
                                            '${s['fueling_cue'] != null ? ' · ' + (copy.simple ? 'fuel on long runs' : s['fueling_cue'].toString()) : ''}',
                                            style: AppType.body(px.textSecondary,
                                                size: 11.5),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop('dismiss'),
                  child: const Text('Dismiss'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop('regen'),
                  child: const Text('Regenerate'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop('accept'),
                  child: const Text('Accept week'),
                ),
              ],
            ),
          ],
        );
      },
    );
    final api = c.api;
    if (api == null || action == null) return;
    final dev = c.serverDevice;
    if (action == 'accept') {
      await api.plannerAccept(dev);
    } else if (action == 'regen') {
      await api.plannerGenerate(dev, force: true);
    } else if (action == 'dismiss') {
      await api.plannerDismiss(dev);
    }
    await _load();
  }

  /// 'AM · ' / 'PM · ' prefix; empty when the plan has no split.
  String _slotLabel(Object? slot) {
    if (slot == 'morning') return 'AM · ';
    if (slot == 'evening') return 'PM · ';
    return '';
  }

  IconData _sessionIcon(String? type) {
    switch (type) {
      case 'calisthenics':
        return Icons.sports_gymnastics;
      case 'mobility':
        return Icons.self_improvement;
      case 'stretch':
        return Icons.accessibility_new;
      case 'run':
        return Icons.directions_run;
      default:
        return Icons.circle_outlined;
    }
  }

  List<Map<String, dynamic>> _sessionsOn(String date) =>
      _list('sessions').where((e) => e['date'] == date).toList();

  /// Label/value row used by the race card.
  Widget _eventRow(AppPalette px, String label, String value) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          children: [
            Text(label,
                style: AppType.caption(px.textMuted, size: 11.5)),
            const Spacer(),
            Text(value,
                style:
                    AppType.numeric(px.textPrimary, size: 12.5, weight: 640)),
          ],
        ),
      );

  Future<void> _openDay(DateTime day, String iso) async {
    final runs = _runsOn(iso);
    final events = _eventsOn(iso);
    final scheduled = _scheduledFor(day);
    final mark = _markOn(iso);
    final noteCtrl = TextEditingController(
        text: (mark?['note'] as String?) ?? '');
    var ran = runs.isNotEmpty || mark?['ran'] == true;
    final autoRan = runs.isNotEmpty;

    final doneSet = {
      for (final r in _list('session_done'))
        (r['session_id'] ?? '${r['date']}|${r['title']}').toString(),
    };
    final saved = await showBlurredSheet<bool>(
      context,
      title: '${_dayNames[day.weekday - 1]}, ${day.day} ${_monthNames[day.month - 1]}',
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            final px = ctx.palette;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in runs)
                  InkWell(
                    onTap: () {
                      Navigator.of(ctx).pop(false);
                      Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => RunDetailScreen(
                          controller: c,
                          canonicalId: r['id'].toString(),
                          title: r['title']?.toString() ?? 'Run',
                          subtitle: '${(((r['distance_m'] as num?) ?? 0) / 1000).toStringAsFixed(2)} km',
                          distanceM:
                              (r['distance_m'] as num?)?.toDouble(),
                          movingS: (r['moving_s'] as num?)?.toInt(),
                        ),
                      ));
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(Icons.directions_run_rounded,
                              size: 16, color: px.chartGood),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${r['title']} · ${(((r['distance_m'] as num?) ?? 0) / 1000).toStringAsFixed(2)} km',
                              style:
                                  AppType.body(px.textPrimary, size: 13),
                            ),
                          ),
                          Text('${r['source']}',
                              style:
                                  AppType.caption(px.textMuted, size: 10)),
                          const Icon(Icons.chevron_right_rounded, size: 16),
                        ],
                      ),
                    ),
                  ),
                for (final e in events)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ZenCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.flag_rounded,
                                  size: 18, color: px.chartWarn),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  (e['name'] ?? 'Race').toString(),
                                  style: AppType.rowTitle(px.textPrimary),
                                ),
                              ),
                              ZenBadge(
                                '${e['priority'] ?? 'A'} race',
                                color: px.chartWarn,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _eventRow(px, 'Distance',
                              '${e['distance_km'] ?? e['distanceKm'] ?? '—'} km'),
                          _eventRow(px, 'Target time',
                              AppCopy.clock((e['target_time_s'] as num?)?.toInt() ??
                                  (((e['targetMin'] as num?)?.toInt() ?? 0) * 60))),
                          _eventRow(
                            px,
                            AppCopy(c.simpleMode).aimedPace,
                            AppCopy.paceLabel(
                              (e['aimed_pace_s_km'] as num?)?.toInt() ??
                                  (e['predicted_pace_s_km'] as num?)?.toInt(),
                            ),
                          ),
                          _eventRow(px,
                              AppCopy(c.simpleMode).predictedFinish,
                              AppCopy.clock(
                                  (e['predicted_time_s'] as num?)?.toInt())),
                        ],
                      ),
                    ),
                  ),
                for (final e in _painOn(iso))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(Icons.healing_rounded,
                            size: 16, color: px.highlight),
                        const SizedBox(width: 8),
                        Text(
                          _painLabel(e),
                          style: AppType.body(px.textPrimary, size: 13),
                        ),
                      ],
                    ),
                  ),
                for (final s in _sessionsOn(iso))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(_sessionIcon(s['type']?.toString()),
                            size: 16, color: px.accent),
                        Checkbox(
                          value: doneSet.contains(
                              '${s['session_id'] ?? '$iso|${s['title']}'}'),
                          visualDensity: VisualDensity.compact,
                          onChanged: (v) async {
                            final api = c.api;
                            if (api == null) return;
                            await api.plannerSessionDone(
                              c.serverDevice,
                              date: iso,
                              title: s['title'].toString(),
                              sessionId: s['session_id']?.toString(),
                              done: v ?? false,
                            );
                            if (!mounted) return;
                            await _load();
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop(false);
                          },
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_slotLabel(s['slot'])}'
                                '${s['title']}'
                                '${s['distance_km'] != null ? ' · ${s['distance_km']} km' : ''}'
                                '${s['duration_min'] != null ? ' · ${s['duration_min']} min' : ''}',
                                style: AppType.body(px.textPrimary, size: 13),
                              ),
                              if ((s['details']?.toString() ?? '').isNotEmpty)
                                Text(s['details'].toString(),
                                    style: AppType.caption(px.textMuted,
                                        size: 10.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                for (final s in scheduled)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(Icons.event_available_rounded,
                            size: 16, color: px.accent),
                        const SizedBox(width: 8),
                        Text(
                          '${s['name']} ${((s['hour'] as num?) ?? 7).toString().padLeft(2, '0')}:${((s['minute'] as num?) ?? 0).toString().padLeft(2, '0')}',
                          style: AppType.body(px.textPrimary, size: 13),
                        ),
                      ],
                    ),
                  ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: ran,
                  title: Text('Ran this day',
                      style: AppType.body(px.textPrimary, size: 13.5)),
                  subtitle: Text(
                    autoRan
                        ? 'Detected from hua-node (band/Strava). Toggle to override.'
                        : 'Manual mark',
                    style: AppType.caption(px.textMuted, size: 10.5),
                  ),
                  onChanged: (v) => setSheet(() => ran = v),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: noteCtrl,
                  maxLines: 3,
                  style: AppType.body(px.textPrimary, size: 13),
                  decoration: InputDecoration(
                    hintText: 'Note for this day',
                    hintStyle: AppType.body(px.textMuted, size: 13),
                    filled: true,
                    fillColor: px.fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true) {
      final ok = await c.markCalendarDay(iso,
          ran: ran, note: noteCtrl.text.trim());
      if (ok) await _load();
      if (mounted && ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved $iso')),
        );
      }
    }
    noteCtrl.dispose();
  }
}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _dayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];
