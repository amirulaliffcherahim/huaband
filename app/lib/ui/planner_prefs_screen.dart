import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/band_controller.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/zen_card.dart';

/// Weekly AI planner preferences + manual generation.
class PlannerPrefsScreen extends StatefulWidget {
  final BandController controller;
  const PlannerPrefsScreen({super.key, required this.controller});

  @override
  State<PlannerPrefsScreen> createState() => _PlannerPrefsScreenState();
}

class _PlannerPrefsScreenState extends State<PlannerPrefsScreen> {
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  Map<String, dynamic> _prefs = {
    'enabled': true,
    'runs_per_week': 4,
    'quality_days': ['Wed', 'Sun'],
    'calisthenics_per_week': 3,
    'calisthenics_split': 'skill_strength',
    'mobility_mode': 'post_run',
    'rest_days': <String>[],
  };
  bool _loading = true;
  bool _busy = false;
  Map<String, dynamic> _loaded = const {};
  final TextEditingController _customRule = TextEditingController();
  final TextEditingController _bedtime = TextEditingController();
  final TextEditingController _wake = TextEditingController();
  final TextEditingController _caffeineCutoff = TextEditingController();

  @override
  void dispose() {
    _customRule.dispose();
    _bedtime.dispose();
    _wake.dispose();
    _caffeineCutoff.dispose();
    super.dispose();
  }

  BandController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = c.api;
    if (api == null) return;
    final out = await api.plannerPrefs(c.serverDevice);
    if (!mounted) return;
    setState(() {
      if (out?['prefs'] is Map) {
        _prefs = {..._prefs, ...(out!['prefs'] as Map).cast<String, dynamic>()};
      }
      _customRule.text = (_prefs['custom_rule'] ?? '').toString();
      _bedtime.text = (_prefs['target_bedtime'] ?? '23:00').toString();
      _wake.text = (_prefs['target_wake_time'] ?? '06:30').toString();
      _caffeineCutoff.text = (_prefs['caffeine_cutoff_hour'] ?? 12).toString();
      _loaded = Map<String, dynamic>.from(_prefs);
      _loading = false;
    });
  }

  Future<void> _save() async {
    final api = c.api;
    if (api == null) return;
    setState(() => _busy = true);
    // Send only what actually changed, so a stale screen cannot overwrite a
    // value edited elsewhere (MCP or another settings visit).
    final patch = <String, dynamic>{};
    for (final entry in _prefs.entries) {
      if (jsonEncode(_loaded[entry.key]) != jsonEncode(entry.value)) {
        patch[entry.key] = entry.value;
      }
    }
    if (patch.isEmpty) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No changes to save')),
      );
      return;
    }
    final ok = await api.plannerSavePrefs(c.serverDevice, patch);
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? 'Saved ${patch.length} change(s) · server version reloaded'
            : 'Save failed · server not updated'),
      ),
    );
  }

  Future<void> _generate() async {
    final api = c.api;
    if (api == null) return;
    setState(() => _busy = true);
    await api.plannerSavePrefs(c.serverDevice, _prefs);
    final out = await api.plannerGenerate(c.serverDevice, force: true);
    if (!mounted) return;
    setState(() => _busy = false);
    final rec = (out?['plan'] as Map?)?.cast<String, dynamic>();
    if (rec == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Generate failed · server did not return a plan')),
      );
      return;
    }
    final source = rec['source']?.toString() ?? 'unknown';
    final checks = ((rec['rule_checks'] as List?) ?? const [])
        .map((e) => e.toString())
        .join(' · ');
    final overrides = ((rec['active_overrides'] as List?) ?? const []);
    final clamps = ((rec['plan'] as Map?)?['clamp_reasons'] as List?) ?? const [];
    final receipt = StringBuffer();
    receipt.write(source == 'deepseek' ? 'DeepSeek' : 'Fallback used');
    if (checks.isNotEmpty) receipt.write(' · $checks');
    if (clamps.isNotEmpty) receipt.write(' · broke: ${clamps.join('; ')}');
    if (overrides.isNotEmpty) receipt.write(' · ${overrides.join('; ')}');
    receipt.write(' · review in Calendar');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(receipt.toString()),
      ),
    );
  }

  List<String> _strList(String key) =>
      [for (final v in (_prefs[key] as List?) ?? const []) v.toString()];

  void _toggle(String key, String day) {
    final cur = _strList(key);
    setState(() {
      if (cur.contains(day)) {
        cur.remove(day);
      } else {
        cur.add(day);
      }
      _prefs[key] = cur;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final runs = (_prefs['runs_per_week'] as num?)?.toInt() ?? 4;
    final cal = (_prefs['calisthenics_per_week'] as num?)?.toInt() ?? 3;
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.canvas,
        surfaceTintColor: Colors.transparent,
        title: const Text('Weekly AI Planner'),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: p.accent))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                ZenCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text('Auto-plan Sunday 12:00 PM',
                                style: AppType.cardTitle(p.textPrimary)),
                          ),
                          Switch.adaptive(
                            value: _prefs['enabled'] == true,
                            onChanged: (v) =>
                                setState(() => _prefs['enabled'] = v),
                          ),
                        ],
                      ),
                      Text(
                        'Guardrails use your real CTL/ATL/TSB, sleep, pain logs and VDOT. '
                        'The model only arranges sessions inside them.',
                        style: AppType.caption(p.textMuted, size: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ZenCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _stepper(p, 'Running days / week', runs, 2, 6, (v) {
                        setState(() => _prefs['runs_per_week'] = v);
                      }),
                      const SizedBox(height: 12),
                      Text('Quality run days',
                          style: AppType.label(p.textSecondary, size: 12.5)),
                      const SizedBox(height: 6),
                      _dayChips(p, 'quality_days'),
                      const SizedBox(height: 14),
                      _stepper(p, 'Calisthenics days / week', cal, 0, 5, (v) {
                        setState(() => _prefs['calisthenics_per_week'] = v);
                      }),
                      const SizedBox(height: 10),
                      Text('Calisthenics style',
                          style: AppType.label(p.textSecondary, size: 12.5)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final mode in const [
                            ('skill_strength', 'Skill + strength'),
                            ('upper_lower', 'Upper / lower'),
                            ('full_body', 'Full body'),
                            ('ppl', 'Push / pull / legs'),
                          ])
                            ChoiceChip(
                              label: Text(mode.$2,
                                  style: AppType.caption(
                                      _prefs['calisthenics_split'] == mode.$1
                                          ? p.textPrimary
                                          : p.textMuted,
                                      size: 11)),
                              selected:
                                  _prefs['calisthenics_split'] == mode.$1,
                              onSelected: (_) => setState(
                                  () => _prefs['calisthenics_split'] = mode.$1),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _rulesCard(p),
                const SizedBox(height: 12),
                ZenCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Mobility & stretch',
                          style: AppType.label(p.textSecondary, size: 12.5)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final mode in const [
                            ('daily', 'Daily 10 min'),
                            ('post_run', 'Post-run only'),
                            ('off', 'Off'),
                          ])
                            ChoiceChip(
                              label: Text(mode.$2,
                                  style: AppType.caption(
                                      _prefs['mobility_mode'] == mode.$1
                                          ? p.textPrimary
                                          : p.textMuted,
                                      size: 11)),
                              selected: _prefs['mobility_mode'] == mode.$1,
                              onSelected: (_) => setState(
                                  () => _prefs['mobility_mode'] = mode.$1),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text('Locked rest days',
                          style: AppType.label(p.textSecondary, size: 12.5)),
                      const SizedBox(height: 6),
                      _dayChips(p, 'rest_days'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () async {
                                await _save();
                              },
                        icon: const Icon(Icons.save_outlined, size: 16),
                        label: const Text('Save preferences'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _generate,
                        icon: const Icon(Icons.auto_awesome, size: 16),
                        label: const Text('Generate next week'),
                      ),
                    ),
                  ],
                ),
                if (_busy)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(
                        minHeight: 3, color: p.accent),
                  ),
                const SizedBox(height: 16),
                Text(
                  'Deterministic guardrails come first: volume cap, single-run cap, '
                  'intensity gate for pain/sleep, exact VDOT pace bands. If the model '
                  'breaks a rule it is retried once, then clamped.',
                  style: AppType.caption(p.textMuted, size: 10.5),
                ),
              ],
            ),
    );
  }

  Widget _rulesCard(AppPalette p) {
    final split = _prefs['am_pm_split'] != false;
    final hard = _prefs['hard_days_hard'] != false;
    final rest = (_prefs['min_rest_days'] as num?)?.toInt() ?? 1;
    final order = (_prefs['am_pm_order'] ?? 'auto').toString();
    return ZenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Rules', style: AppType.cardTitle(p.textPrimary)),
          const SizedBox(height: 2),
          Text('How the week is allowed to look.',
              style: AppType.caption(p.textMuted, size: 11)),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: split,
            onChanged: (v) => setState(() => _prefs['am_pm_split'] = v),
            title: Text('AM/PM double days',
                style: AppType.label(p.textPrimary, size: 13)),
            subtitle: Text('Morning run + evening strength on one day',
                style: AppType.caption(p.textMuted, size: 11)),
          ),
          if (split)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final mode in const [
                  ('auto', 'Auto'),
                  ('run_am_strength_pm', 'Run AM · strength PM'),
                  ('strength_am_run_pm', 'Strength AM · run PM'),
                ])
                  ChoiceChip(
                    label: Text(mode.$2,
                        style: AppType.caption(
                            order == mode.$1 ? p.textPrimary : p.textMuted,
                            size: 11)),
                    selected: order == mode.$1,
                    onSelected: (_) =>
                        setState(() => _prefs['am_pm_order'] = mode.$1),
                  ),
              ],
            ),
          _stepper(p, 'Minimum full rest days', rest, 1, 3, (v) {
            setState(() => _prefs['min_rest_days'] = v);
          }),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: hard,
            onChanged: (v) => setState(() => _prefs['hard_days_hard'] = v),
            title: Text('Hard days hard',
                style: AppType.label(p.textPrimary, size: 13)),
            subtitle: Text('Strength rides hard run days, easy days stay easy',
                style: AppType.caption(p.textMuted, size: 11)),
          ),
          TextField(
            controller: _customRule,
            maxLength: 160,
            style: AppType.body(p.textPrimary, size: 13),
            decoration: const InputDecoration(
              labelText: 'Custom rule (optional)',
              hintText: 'e.g. no running before 7am',
            ),
            onChanged: (v) => _prefs['custom_rule'] = v,
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _prefs['fueling_cues_enabled'] != false,
            onChanged: (v) =>
                setState(() => _prefs['fueling_cues_enabled'] = v),
            title: Text('Fueling & caffeine cues',
                style: AppType.label(p.textPrimary, size: 13)),
            subtitle: Text('Gels on long runs; optional caffeine only where safe',
                style: AppType.caption(p.textMuted, size: 11)),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _bedtime,
                  style: AppType.body(p.textPrimary, size: 13),
                  decoration: const InputDecoration(labelText: 'Target bedtime (HH:MM)'),
                  onChanged: (v) => _prefs['target_bedtime'] = v,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _wake,
                  style: AppType.body(p.textPrimary, size: 13),
                  decoration: const InputDecoration(labelText: 'Wake time (HH:MM)'),
                  onChanged: (v) => _prefs['target_wake_time'] = v,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _caffeineCutoff,
            keyboardType: TextInputType.number,
            style: AppType.body(p.textPrimary, size: 13),
            decoration: const InputDecoration(labelText: 'Caffeine cutoff hour (24h)'),
            onChanged: (v) =>
                _prefs['caffeine_cutoff_hour'] = int.tryParse(v) ?? 12,
          ),
          Builder(builder: (_) {
            int mins(String v) {
              final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(v.trim());
              if (m == null) return 0;
              return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
            }
            final bed = mins(_bedtime.text);
            final wake = mins(_wake.text);
            final window = (wake - bed + 1440) % 1440;
            final quality = _strList('quality_days').length;
            final warnings = <String>[
              if (bed > 0 && wake > 0 && window > 0 && window < 360)
                '${window ~/ 60}h ${window % 60}m sleep window — recommend >= 7h (5 x 90m cycles)',
              if (_prefs['hard_days_hard'] != false && quality > 3)
                'Max 2-3 non-adjacent quality days with Hard-days-hard on',
            ];
            if (warnings.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final w in warnings)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline, size: 13, color: p.highlight),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(w,
                                style: AppType.caption(p.highlight, size: 11)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _dayChips(AppPalette p, String key) {
    final cur = _strList(key);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final d in _days)
          ChoiceChip(
            label: Text(d,
                style: AppType.caption(
                    cur.contains(d) ? p.textPrimary : p.textMuted,
                    size: 11)),
            selected: cur.contains(d),
            onSelected: (_) => _toggle(key, d),
          ),
      ],
    );
  }

  Widget _stepper(
    AppPalette p,
    String label,
    int value,
    int min,
    int max,
    ValueChanged<int> onChanged,
  ) {
    return Row(
      children: [
        Expanded(
          child: Text(label,
              style: AppType.label(p.textSecondary, size: 12.5)),
        ),
        IconButton(
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove_circle_outline, size: 18),
        ),
        Text('$value',
            style: AppType.numeric(p.textPrimary, size: 16, weight: 720)),
        IconButton(
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add_circle_outline, size: 18),
        ),
      ],
    );
  }
}
