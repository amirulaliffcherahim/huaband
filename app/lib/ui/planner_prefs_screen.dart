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

  BandController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = c.api;
    if (api == null) return;
    final out = await api.plannerPrefs(c.pairedMac ?? 'unknown');
    if (!mounted) return;
    setState(() {
      if (out?['prefs'] is Map) {
        _prefs = {..._prefs, ...(out!['prefs'] as Map).cast<String, dynamic>()};
      }
      _loading = false;
    });
  }

  Future<void> _save() async {
    final api = c.api;
    if (api == null) return;
    setState(() => _busy = true);
    final ok = await api.plannerSavePrefs(c.pairedMac ?? 'unknown', _prefs);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Planner preferences saved' : 'Save failed')),
    );
  }

  Future<void> _generate() async {
    final api = c.api;
    if (api == null) return;
    setState(() => _busy = true);
    await api.plannerSavePrefs(c.pairedMac ?? 'unknown', _prefs);
    final out = await api.plannerGenerate(c.pairedMac ?? 'unknown', force: true);
    if (!mounted) return;
    setState(() => _busy = false);
    final rec = (out?['plan'] as Map?)?.cast<String, dynamic>();
    final source = rec?['source']?.toString() ?? 'failed';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Plan generated ($source) · review it in Calendar')),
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
