import 'dart:io';

import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import '../data/band_controller.dart';
import '../data/dashboard_prefs.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';
import 'design/blurred_sheet.dart';
import 'design/zen_card.dart';
import 'design/zen_segmented_control.dart';
import 'diagnostics_screen.dart';
import 'planner_prefs_screen.dart';
import 'widgets/band_status_pill.dart';
import 'widgets/dashboard_customizer.dart';

/// Settings: app preferences, notifications, alarms, band health toggles and
/// the tucked-away diagnostics. Server, weather and sync live in Connection.
class SettingsScreen extends StatefulWidget {
  final BandController controller;
  final VoidCallback? onOpenConnection;

  const SettingsScreen({
    super.key,
    required this.controller,
    this.onOpenConnection,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _busy = false;

  BandController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.refreshNotificationAccess();
    if (c.alarms.isEmpty) c.requestAlarms();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _run(Future<void> Function() fn, [String? ok]) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (ok != null) _toast(ok);
    } catch (e) {
      _toast('Failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottomClear = 64.0 + MediaQuery.paddingOf(context).bottom + 36.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottomClear),
      children: [
        ZenHeader(
          'Settings',
          subtitle: 'App & band',
          actions: [
            BandStatusPill(
              controller: c,
              onOpenConnection: widget.onOpenConnection,
            ),
          ],
        ),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: const LinearProgressIndicator(minHeight: 3),
            ),
          ),

        // ── Appearance ─────────────────────────────────────────────────
        ZenSectionHeader('Appearance & app'),
        ZenCard(
          padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Text('Theme', style: AppType.rowTitle(p.textPrimary)),
                    const Spacer(),
                    SizedBox(
                      width: 196,
                      child: ZenSegmentedControl<String>(
                        segments: const [
                          (value: 'system', label: 'System'),
                          (value: 'light', label: 'Light'),
                          (value: 'dark', label: 'Dark'),
                        ],
                        selected: c.themeMode,
                        onChanged: (v) => c.setThemeMode(v),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.cardBorder),
              AnimatedBuilder(
                animation: DashboardPrefs.instance,
                builder: (context, _) {
                  final prefs = DashboardPrefs.instance;
                  return ZenRow(
                    title: 'Dashboard cards',
                    subtitle:
                        '${prefs.visibleCards.length} of ${dashboardCards.length} enabled · '
                        'reorder & layout',
                    icon: Icons.grid_view_rounded,
                    iconColor: p.textSecondary,
                    onTap: () => showDashboardCustomizer(context),
                  );
                },
              ),
              Divider(height: 1, color: p.cardBorder),
              ZenRow(
                title: 'Simple language',
                subtitle: c.simpleMode
                    ? 'Plain words: Form, Fitness, Freshness'
                    : 'Technical terms: TSB, CTL, VDOT',
                icon: Icons.translate_rounded,
                iconColor: p.textSecondary,
                trailing: Switch(
                  value: c.simpleMode,
                  onChanged: (v) => c.setSimpleMode(v),
                ),
              ),
              Divider(height: 1, color: p.cardBorder),
              ZenRow(
                title: 'Body & BMI',
                subtitle: c.pmcSnapshot?.bmiValue != null
                    ? 'BMI ${c.pmcSnapshot!.bmiValue!.toStringAsFixed(1)} · ${c.pmcSnapshot!.bmiCategory}'
                    : 'Set height to track BMI weekly',
                icon: Icons.monitor_weight_outlined,
                iconColor: p.textSecondary,
                onTap: () => _editBody(context),
              ),
              Divider(height: 1, color: p.cardBorder),
              ZenRow(
                title: 'Health Connect / Apple Health',
                subtitle: c.systemHealthStatus ??
                    'Sync steps, HR, sleep & workouts to system health',
                icon: Icons.health_and_safety_outlined,
                iconColor: c.systemHealthSync ? p.good : p.textSecondary,
                onTap: () => _run(() async {
                  final msg = await c.syncToSystemHealth();
                  _toast(msg);
                }),
                trailing: Switch(
                  value: c.systemHealthSync,
                  onChanged: (v) => c.setSystemHealthSync(v),
                ),
              ),
              if (c.systemHealthSync) ...[
                Divider(height: 1, color: p.cardBorder),
                ZenRow(
                  title: 'Sync workouts to Health Connect',
                  subtitle: c.healthConnectExternal.isEmpty
                      ? 'Push every band workout with its GPS route'
                      : '${c.healthConnectExternal.length} new external run(s) found',
                  icon: Icons.sync_rounded,
                  iconColor: p.accent,
                  onTap: () => _run(() async {
                    final msg = await c.syncToSystemHealth();
                    _toast(msg);
                  }),
                ),
              ],
            ],
          ),
        ),

        // ── Notifications ──────────────────────────────────────────────
        ZenSectionHeader('Notifications'),
        ZenCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: (c.notificationsAccess ? p.good : p.highlight)
                          .withValues(alpha: p.isDark ? 0.20 : 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      c.notificationsAccess
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_off_outlined,
                      size: 18,
                      color: c.notificationsAccess ? p.good : p.highlight,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Notification access',
                            style: AppType.rowTitle(p.textPrimary)),
                        const SizedBox(height: 2),
                        Text(
                          c.notificationsAccess
                              ? 'Granted — phone notifications mirror to the band'
                              : 'Not granted — allow access to mirror notifications',
                          style: AppType.caption(p.textMuted, size: 11.5),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => c.openNotificationSettings(),
                    child: Text(c.notificationsAccess ? 'Manage' : 'Grant'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Divider(height: 1, color: p.cardBorder),
              ZenRow(
                title: 'App filter',
                subtitle: c.allowedNotifApps.isEmpty
                    ? 'All apps allowed'
                    : '${c.allowedNotifApps.length} app(s) selected',
                icon: Icons.filter_list_rounded,
                iconColor: p.textSecondary,
                onTap: _pickNotifApps,
              ),
            ],
          ),
        ),

        // ── Alarms ─────────────────────────────────────────────────────
        ZenSectionHeader(
          'Alarms',
          subtitle: 'Band vibration alerts · max 5',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ZenActionPill(
                icon: Icons.download_rounded,
                label: 'Sync',
                onPressed: () => _run(c.requestAlarms, 'Alarms refreshed'),
              ),
              const SizedBox(width: 8),
              ZenActionPill(
                icon: Icons.add_rounded,
                label: 'Add',
                onPressed: c.alarms.length >= 5 ? null : _addAlarm,
              ),
            ],
          ),
        ),
        if (c.alarms.isEmpty)
          const ZenEmpty(
            icon: Icons.alarm_off_rounded,
            title: 'No alarms yet',
            message: 'Add one, or read the alarms already stored on your band.',
          )
        else
          ZenGroup(
            children: [
              for (final a in c.alarms)
                ZenRow(
                  title: a.timeLabel,
                  subtitle:
                      '${a.days.isEmpty ? 'Once' : a.days.join(' ')} · ${a.name}',
                  icon: a.enabled ? Icons.alarm_on_rounded : Icons.alarm_rounded,
                  iconColor: a.enabled ? p.accent : p.textMuted,
                  onLongPress: () async {
                    final m = await _pickRepeatDays(a.repeat);
                    if (m == null) return;
                    a.repeat = m;
                    await c.saveAlarms(c.alarms);
                    if (mounted) setState(() {});
                  },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: a.enabled,
                        onChanged: (v) => _run(() async {
                          a.enabled = v;
                          await c.saveAlarms(c.alarms);
                          if (mounted) setState(() {});
                        }),
                      ),
                      IconButton(
                        tooltip: 'Delete alarm',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 20, color: p.textMuted),
                        onPressed: () => _run(() async {
                          c.alarms.remove(a);
                          await c.saveAlarms(c.alarms);
                          if (mounted) setState(() {});
                        }),
                      ),
                    ],
                  ),
                ),
            ],
          ),

        // ── Health monitoring ──────────────────────────────────────────
        ZenSectionHeader('Health monitoring'),
        ZenCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              _ToggleRow(
                title: 'Sleep tracking',
                subtitle: 'Sleep stages, score and overnight breathing quality',
                value: c.trueSleep,
                onChanged: (v) => _run(
                    () => c.setHealthToggle(HealthTogglePacket.trueSleepCmdId, v)),
              ),
              _ToggleRow(
                title: 'Continuous heart rate',
                subtitle: 'Records heart rate all day and refines resting HR',
                value: c.continuousHr,
                onChanged: (v) => _run(() =>
                    c.setHealthToggle(HealthTogglePacket.continuousHrCmdId, v)),
              ),
              _ToggleRow(
                title: 'Automatic SpO2',
                subtitle: 'Periodic blood oxygen, including while you sleep',
                value: c.autoSpo2,
                onChanged: (v) => _run(() =>
                    c.setHealthToggle(HealthTogglePacket.autoSpo2CmdId, v)),
              ),
              _ToggleRow(
                title: 'High heart-rate alert',
                subtitle: 'Warn me above ${c.highHrThreshold} bpm',
                value: c.highHrAlert,
                onChanged: (v) => _run(() => c.setHealthToggle(
                    HealthTogglePacket.highHrAlertCmdId, v,
                    threshold: c.highHrThreshold)),
              ),
              if (c.highHrAlert)
                _ThresholdSlider(
                  value: c.highHrThreshold,
                  min: 100,
                  max: 200,
                  onChanged: (v) => setState(() => c.highHrThreshold = v),
                  onCommit: () => c.setHealthToggle(
                      HealthTogglePacket.highHrAlertCmdId, true,
                      threshold: c.highHrThreshold),
                ),
              _ToggleRow(
                title: 'Low heart-rate alert',
                subtitle: 'Warn me below ${c.lowHrThreshold} bpm',
                value: c.lowHrAlert,
                onChanged: (v) => _run(() => c.setHealthToggle(
                    HealthTogglePacket.lowHrAlertCmdId, v,
                    threshold: c.lowHrThreshold)),
              ),
              if (c.lowHrAlert)
                _ThresholdSlider(
                  value: c.lowHrThreshold,
                  min: 35,
                  max: 90,
                  onChanged: (v) => setState(() => c.lowHrThreshold = v),
                  onCommit: () => c.setHealthToggle(
                      HealthTogglePacket.lowHrAlertCmdId, true,
                      threshold: c.lowHrThreshold),
                ),
              _ToggleRow(
                title: 'Low blood-oxygen alert',
                subtitle: 'Warn me below ${c.lowSpo2Threshold}%',
                value: c.lowSpo2Alert,
                onChanged: (v) => _run(() => c.setHealthToggle(
                    HealthTogglePacket.lowSpo2AlertCmdId, v,
                    threshold: c.lowSpo2Threshold)),
              ),
              if (c.lowSpo2Alert)
                _ThresholdSlider(
                  value: c.lowSpo2Threshold,
                  min: 80,
                  max: 99,
                  onChanged: (v) => setState(() => c.lowSpo2Threshold = v),
                  onCommit: () => c.setHealthToggle(
                      HealthTogglePacket.lowSpo2AlertCmdId, true,
                      threshold: c.lowSpo2Threshold),
                ),
            ],
          ),
        ),

        // ── Band behaviour ─────────────────────────────────────────────
        ZenSectionHeader('Band behaviour'),
        ZenCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              _ToggleRow(
                title: 'Raise wrist to wake',
                subtitle: 'Screen lights up when you lift your arm',
                value: c.raiseToWake,
                onChanged: (v) => _run(() => c.setRaiseToWake(v)),
              ),
              _ToggleRow(
                title: 'Do Not Disturb',
                subtitle: 'Silence band notifications 22:00–07:00',
                value: c.dndEnabled,
                onChanged: (v) => _run(() => c.setDnd(v)),
              ),
              _ToggleRow(
                title: '24-hour clock',
                subtitle: 'Use 24h time on the watchface',
                value: c.use24h,
                onChanged: (v) => _run(() => c.setUse24h(v)),
              ),
              _ToggleRow(
                title: 'Stand reminder',
                subtitle: 'Hourly nudge between 09:00 and 21:00',
                value: c.standReminder,
                onChanged: (v) => _run(() => c.setStandReminder(v)),
              ),
            ],
          ),
        ),

        // ── Watchfaces ─────────────────────────────────────────────────
        ZenSectionHeader(
          'Watchfaces',
          subtitle: c.watchfaceParams != null
              ? '${c.watchfaces.length} installed · max ${c.watchfaceParams!.maxVersion}'
              : '${c.watchfaces.length} installed',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ZenActionPill(
                icon: Icons.cloud_download_outlined,
                label: 'Server',
                onPressed: _busy ? null : _installFromServer,
              ),
              const SizedBox(width: 8),
              ZenActionPill(
                icon: Icons.add_rounded,
                label: 'Create',
                onPressed: _busy ? null : _createCustomWatchface,
              ),
            ],
          ),
        ),
        if (c.watchfaceUploadProgress != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: c.watchfaceUploadProgress,
                minHeight: 4,
              ),
            ),
          ),
        if (c.isLoadingWatchfaces)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: const LinearProgressIndicator(minHeight: 3),
            ),
          ),
        if (c.watchfaces.isEmpty)
          ZenCard(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'No watchface list loaded yet.',
                    style: AppType.body(p.textMuted, size: 13),
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _run(c.loadWatchfaces),
                  child: const Text('Load'),
                ),
              ],
            ),
          )
        else
          ZenGroup(
            children: [
              for (final w in c.watchfaces)
                ZenRow(
                  title: c.watchfaceNames[w.fileName] ?? w.label,
                  subtitle: '${w.version}'
                      '${w.isFactory ? ' · factory' : ''}'
                      '${w.isEditable ? ' · editable' : ''}'
                      '${w.isVideo ? ' · video' : ''}'
                      '${w.isPhoto ? ' · photo' : ''}'
                      '${w.isTryout ? ' · trial' : ''}',
                  icon: w.isCurrent
                      ? Icons.check_circle_outline_rounded
                      : Icons.watch_outlined,
                  iconColor: w.isCurrent ? p.good : p.textMuted,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!w.isCurrent)
                        IconButton(
                          tooltip: 'Activate',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.play_arrow_rounded,
                              size: 20, color: p.accent),
                          onPressed: _busy
                              ? null
                              : () => _run(() => c.activateWatchface(w),
                                  'Activated ${w.label}'),
                        ),
                      if (!w.isFactory)
                        IconButton(
                          tooltip: 'Delete',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.delete_outline_rounded,
                              size: 20, color: p.textMuted),
                          onPressed: _busy
                              ? null
                              : () => _run(() => c.deleteWatchface(w),
                                  'Deleted ${w.label}'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: _busy ? null : () => _run(c.loadWatchfaces),
              child: const Text('Refresh'),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: _busy ? null : _pickAndInstallHwt,
              child: const Text('Install .hwt'),
            ),
          ],
        ),

        // ── Phone link ─────────────────────────────────────────────────
        ZenSectionHeader('Phone link'),
        ZenCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              ZenRow(
                title: 'Ring phone from band',
                subtitle: c.findPhoneRinging
                    ? 'Ringing — silence it'
                    : 'The band can trigger your phone alarm',
                icon: Icons.vibration_rounded,
                iconColor: c.findPhoneRinging ? p.highlight : p.textSecondary,
                trailing: c.findPhoneRinging
                    ? TextButton(
                        onPressed: () => _run(c.stopFindPhone, 'Stopped'),
                        child: const Text('Stop'),
                      )
                    : null,
              ),
              ZenRow(
                title: 'Media control',
                subtitle: c.lastMusicEvent?.button != null
                    ? 'Last band button: ${c.lastMusicEvent!.button}'
                    : 'Track info is pushed to the band when it changes',
                icon: Icons.music_note_rounded,
                iconColor: p.textSecondary,
              ),
            ],
          ),
        ),

        // ── Heart-rate zones ───────────────────────────────────────────
        ZenSectionHeader('Heart-rate zones'),
        ZenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Zone 1 starts at ${c.hrZones[0]} bpm. Zones must ascend.',
                style: AppType.caption(p.textMuted, size: 11.5),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < 6; i++)
                Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(
                        i < 5 ? 'Z${i + 1}' : 'Z5 top',
                        style: AppType.label(p.textSecondary, size: 11.5),
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: Brand.zoneTones[i.clamp(0, 4)],
                          thumbColor: Brand.zoneTones[i.clamp(0, 4)],
                          inactiveTrackColor:
                              Brand.secondary.withValues(alpha: p.isDark ? 0.24 : 0.45),
                        ),
                        child: Slider(
                          value: c.hrZones[i].toDouble().clamp(60, 220),
                          min: 60,
                          max: 220,
                          divisions: 160,
                          label: '${c.hrZones[i]}',
                          onChanged: (v) {
                            final next = [...c.hrZones];
                            next[i] = v.round();
                            c.updateHrZones(next);
                            setState(() {});
                          },
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 32,
                      child: Text(
                        '${c.hrZones[i]}',
                        textAlign: TextAlign.right,
                        style: AppType.numeric(p.textPrimary, size: 13, weight: 650),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => _run(() async {
                      await c.updateHrZones(
                          const [120, 135, 150, 165, 180, 190]);
                      if (mounted) setState(() {});
                    }, 'Reset to defaults'),
                    icon: const Icon(Icons.restart_alt_rounded, size: 16),
                    label: const Text('Reset'),
                  ),
                  const Spacer(),
                  FilledButton.tonal(
                    onPressed:
                        _busy ? null : () => _run(c.pushHrZones, 'HR zones sent'),
                    child: const Text('Save & send'),
                  ),
                ],
              ),
            ],
          ),
        ),

        // ── Weekly AI planner ──────────────────────────────────────────
        ZenSectionHeader('Training'),
        ZenCard(
          padding: EdgeInsets.zero,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PlannerPrefsScreen(controller: c),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_outlined, size: 18, color: p.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Weekly AI planner',
                          style: AppType.rowTitle(p.textSecondary)),
                      const SizedBox(height: 2),
                      Text(
                        'Sunday draft · guardrailed runs + skill strength',
                        style: AppType.caption(p.textMuted, size: 11.5),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 20, color: p.textMuted),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // ── Diagnostics ────────────────────────────────────────────────
        ZenSectionHeader('Diagnostics'),
        ZenCard(
          padding: EdgeInsets.zero,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => DiagnosticsScreen(controller: c),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
            child: Row(
              children: [
                Icon(Icons.terminal_rounded, size: 18, color: p.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Diagnostics & logs',
                          style: AppType.rowTitle(p.textSecondary)),
                      const SizedBox(height: 2),
                      Text(
                        'Raw samples and hex frames',
                        style: AppType.caption(p.textMuted, size: 11.5),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 20, color: p.textMuted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── Alarms ───────────────────────────────────────────────────────────

  Future<void> _addAlarm() async {
    var time = const TimeOfDay(hour: 7, minute: 0);
    var mask = 0;
    final saved = await showBlurredSheet<bool>(
      context,
      title: 'New alarm',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final p = ctx.palette;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ZenTimePill(
                label: 'Alarm time',
                time: time,
                onPicked: (t) => setLocal(() => time = t),
              ),
              const SizedBox(height: 16),
              Text('Repeat', style: AppType.rowTitle(p.textPrimary)),
              const SizedBox(height: 10),
              _DayPicker(
                mask: mask,
                onChanged: (m) => setLocal(() => mask = m),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Save alarm'),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  mask == 0 ? 'Once' : 'Repeats on selected days',
                  style: AppType.caption(p.textMuted, size: 11.5),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (saved != true || !mounted) return;
    final alarm = EventAlarm(
      index: c.alarms.length + 1,
      enabled: true,
      startHour: time.hour,
      startMinute: time.minute,
      repeat: mask,
      name: 'Alarm',
    );
    await _run(() async {
      c.alarms.add(alarm);
      await c.saveAlarms(c.alarms);
      if (mounted) setState(() {});
    }, 'Alarm ${alarm.timeLabel} set');
  }

  Future<int?> _pickRepeatDays(int initial) async {
    var mask = initial;
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return showBlurredSheet<int>(
      context,
      title: 'Repeat',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final p = ctx.palette;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DayPicker(
                mask: mask,
                onChanged: (m) => setLocal(() => mask = m),
              ),
              const SizedBox(height: 10),
              Text(
                mask == 0
                    ? 'Once'
                    : [
                        for (var i = 0; i < 7; i++)
                          if (mask & (1 << i) != 0) names[i],
                      ].join(' · '),
                style: AppType.caption(p.textMuted, size: 11.5),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(0),
                    child: const Text('Once'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(mask),
                    child: const Text('Set'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // ── Notifications ────────────────────────────────────────────────────

  Future<void> _pickNotifApps() async {
    setState(() => _busy = true);
    final apps = await c.getInstalledApps();
    if (!mounted) return;
    setState(() => _busy = false);
    if (apps.isEmpty) {
      _toast('Could not list installed apps');
      return;
    }
    await showBlurredSheet<void>(
      context,
      title: 'Allowed apps',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final p = ctx.palette;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Only selected apps mirror notifications to the band.',
                style: AppType.caption(p.textMuted, size: 12),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 360,
                child: ListView.builder(
                  itemCount: apps.length,
                  itemBuilder: (context, i) {
                    final a = apps[i];
                    final on = c.allowedNotifApps.contains(a.pkg);
                    return InkWell(
                      onTap: () async {
                        await c.setAppNotifAllowed(a.pkg, !on);
                        setLocal(() {});
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(a.name,
                                      style: AppType.rowTitle(p.textPrimary)),
                                  const SizedBox(height: 1),
                                  Text(
                                    a.pkg,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppType.caption(p.textMuted, size: 11),
                                  ),
                                ],
                              ),
                            ),
                            Checkbox(
                              value: on,
                              onChanged: (v) async {
                                await c.setAppNotifAllowed(a.pkg, v == true);
                                setLocal(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  TextButton(
                    onPressed: () async {
                      for (final pkg in c.allowedNotifApps.toList()) {
                        await c.setAppNotifAllowed(pkg, false);
                      }
                      setLocal(() {});
                    },
                    child: const Text('Allow all'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editBody(BuildContext context) async {
    final p = context.palette;
    final heightCtrl =
        TextEditingController(text: c.bodyHeightCm?.toString() ?? '');
    final weightCtrl =
        TextEditingController(text: c.bodyWeightKg?.toString() ?? '');
    final birthYearCtrl = TextEditingController();
    final sexCtrl = TextEditingController();
    final ok = await showBlurredSheet<bool>(
      context,
      title: 'Body metrics',
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Used for BMI. Weight syncs from your Strava athlete profile when set.',
            style: AppType.body(p.textMuted, size: 12.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ZenField(
                  controller: heightCtrl,
                  label: 'Height (cm)',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ZenField(
                  controller: weightCtrl,
                  label: 'Weight (kg)',
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ZenField(
                  controller: birthYearCtrl,
                  label: 'Birth year',
                  hint: 'e.g. 2003',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ZenField(
                  controller: sexCtrl,
                  label: 'Sex',
                  hint: 'male / female',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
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
      ),
    );
    if (ok == true) {
      await _run(
        () => c.setBodyMetrics(
          heightCm: double.tryParse(heightCtrl.text.trim()),
          weightKg: double.tryParse(weightCtrl.text.trim()),
          birthYear: int.tryParse(birthYearCtrl.text.trim()),
          sex: sexCtrl.text.trim().isEmpty ? null : sexCtrl.text.trim(),
        ),
        'Body metrics saved',
      );
    }
    heightCtrl.dispose();
    weightCtrl.dispose();
    birthYearCtrl.dispose();
    sexCtrl.dispose();
  }

  // ── Watchfaces ───────────────────────────────────────────────────────

  Future<void> _createCustomWatchface() async {
    final nameCtrl = TextEditingController(text: '2184079901_2.9.0');
    var bgHex = '#0B0F13';
    var accentHex = '#44B2F5';
    final presets = <({String label, String bg, String accent})>[
      (label: 'Chalkboard', bg: '#0B0F13', accent: '#44B2F5'),
      (label: 'Coastal Pulse', bg: '#0B1016', accent: '#3EC9A7'),
      (label: 'Coral', bg: '#0B1016', accent: '#FF7A59'),
      (label: 'Gold', bg: '#0B1016', accent: '#F5B841'),
    ];
    final go = await showBlurredDialog<bool>(
      context,
      title: 'Create watchface',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final p = ctx.palette;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ZenField(controller: nameCtrl, label: 'Name'),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in presets)
                    GestureDetector(
                      onTap: () => setLocal(() {
                        bgHex = preset.bg;
                        accentHex = preset.accent;
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: bgHex == preset.bg && accentHex == preset.accent
                              ? p.accent.withValues(alpha: p.isDark ? 0.24 : 0.12)
                              : p.fill,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: bgHex == preset.bg && accentHex == preset.accent
                                ? p.accent
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: Color(
                                  int.parse(preset.accent.substring(1), radix: 16) +
                                      0xFF000000,
                                ),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              preset.label,
                              style: AppType.label(p.textPrimary, size: 12.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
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
                    child: const Text('Create & upload'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    if (go != true) return;
    final name =
        nameCtrl.text.trim().isEmpty ? 'HuaBand_Custom' : nameCtrl.text.trim();
    await _run(() async {
      final ok = await c.createAndInstallCustomWatchface(
        name: name,
        bgColor: bgHex,
        accentColor: accentHex,
      );
      _toast(ok ? 'Custom watchface uploaded' : 'Watchface upload failed');
    });
  }

  /// Install a `.hwt` that already lives in the hua-node library. Nothing is
  /// written to the tablet: the bytes stream straight into the band upload.
  Future<void> _installFromServer() async {
    final names = await c.listServerWatchfaces();
    if (!mounted) return;
    if (names.isEmpty) {
      _toast('No watchfaces in the server library yet');
      return;
    }
    final picked = await showBlurredSheet<String>(
      context,
      title: 'Install from server',
      builder: (ctx) {
        final p = ctx.palette;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'hua-node library · ${names.length} face(s)',
              style: AppType.caption(p.textMuted, size: 11.5),
            ),
            const SizedBox(height: 8),
            for (final n in names)
              InkWell(
                onTap: () => Navigator.of(ctx).pop(n),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.watch_outlined, size: 18, color: p.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(n,
                            style: AppType.rowTitle(p.textPrimary),
                            overflow: TextOverflow.ellipsis),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: 18, color: p.textMuted),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
    if (picked == null) return;
    await _run(() async {
      final ok = await c.installWatchfaceFromServer(picked);
      if (!ok) {
        throw Exception('$picked has no watchface payload — export it as '
            'spec 2.y.z (286×482) in Theme Studio Pro');
      }
    }, 'Installed ${picked.replaceAll('.hwt', '')}');
  }

  Future<void> _pickAndInstallHwt() async {
    final files = <File>[];
    for (final dirPath in const [
      '/data/user/0/com.huaband.app/files/watchfaces',
      '/storage/emulated/0/Android/data/com.huaband.app/files/watchfaces',
      '/storage/emulated/0/Android/data/com.huaband.app/files',
      '/storage/emulated/0/Download/HuaBand',
      '/storage/emulated/0/Download',
    ]) {
      try {
        final d = Directory(dirPath);
        if (await d.exists()) {
          await for (final ent in d.list()) {
            if (ent is File && ent.path.toLowerCase().endsWith('.hwt')) {
              files.add(ent);
            }
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    if (files.isEmpty) {
      _toast('Put a .hwt file in Download/ or Download/HuaBand/');
      return;
    }
    final picked = await showBlurredSheet<File>(
      context,
      title: 'Install .hwt watchface',
      builder: (ctx) {
        final p = ctx.palette;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final f in files)
              InkWell(
                onTap: () => Navigator.of(ctx).pop(f),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.watch_outlined, size: 18, color: p.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          f.path.split('/').last,
                          style: AppType.rowTitle(p.textPrimary),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: 18, color: p.textMuted),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final name = picked.path.split('/').last;
    await _run(() async {
      final ok = await c.uploadWatchface(name, bytes);
      _toast(ok ? 'Installed $name' : 'Watchface upload failed');
    });
  }
}

class _ToggleRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 9, 12, 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppType.rowTitle(p.textPrimary)),
                const SizedBox(height: 2),
                Text(subtitle, style: AppType.caption(p.textMuted, size: 11.5)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _ThresholdSlider extends StatelessWidget {
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final Future<void> Function() onCommit;

  const _ThresholdSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onCommit,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Threshold', style: AppType.caption(p.textSecondary, size: 12)),
              const Spacer(),
              Text('$value',
                  style: AppType.numeric(p.textPrimary, size: 13, weight: 680)),
            ],
          ),
          Slider(
            value: value.toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            onChanged: (v) => onChanged(v.round()),
            onChangeEnd: (_) => onCommit(),
          ),
        ],
      ),
    );
  }
}

/// Monday-first bitfield: bit 0 = Mon … bit 6 = Sun.
class _DayPicker extends StatelessWidget {
  final int mask;
  final ValueChanged<int> onChanged;

  const _DayPicker({required this.mask, required this.onChanged});

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: GestureDetector(
                onTap: () => onChanged(
                  mask & (1 << i) != 0 ? mask & ~(1 << i) : mask | (1 << i),
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 38,
                  decoration: BoxDecoration(
                    color: mask & (1 << i) != 0 ? p.cta : p.fill,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      _letters[i],
                      style: AppType.label(
                        mask & (1 << i) != 0 ? Colors.white : p.textSecondary,
                        size: 12.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
