import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/band_controller.dart';
import 'data/dashboard_prefs.dart';
import 'ui/connection_screen.dart';
import 'ui/calendar_screen.dart';
import 'ui/dashboard_screen.dart';
import 'ui/custom_dashboard_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/theme.dart';
import 'ui/workouts_screen.dart';

@pragma('vm:entry-point')
Future<void> backgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('com.huaband.app/rfcomm');
  final controller = BandController(headless: true);
  await controller.ready;

  while (true) {
    final intervalMin = controller.autoSyncMinutes;
    if (intervalMin <= 0 || controller.pairedMac == null) {
      if (controller.isConnected) {
        try {
          await controller.disconnect();
        } catch (_) {}
      }
      await Future.delayed(const Duration(minutes: 2));
      continue;
    }
    try {
      final uiActive =
          await channel.invokeMethod<bool>('isUiActive') ?? false;
      if (uiActive) {
        // Yield the single RFCOMM socket cleanly when the foreground UI is open.
        if (controller.isConnected) {
          await controller.disconnect();
        }
      } else {
        // Keep the companion link alive between syncs (mirrors DaemonService)
        // so band-initiated weather (0F/03), AGNSS (1F/01) & GPS assist stay live.
        if (!controller.isConnected) {
          await controller.reconnectSaved();
        } else {
          await controller.syncNow();
        }
      }
    } catch (_) {
      try {
        await controller.disconnect();
      } catch (_) {}
    }
    await Future.delayed(Duration(minutes: intervalMin));
  }
}

const bool _perfStats = bool.fromEnvironment('PERF_STATS');

void _installPerfProbe() {
  debugPrint('[PERF] probe installed');
  final builds = <int>[];
  final rasters = <int>[];
  WidgetsBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      builds.add(t.buildDuration.inMicroseconds);
      rasters.add(t.rasterDuration.inMicroseconds);
    }
    if (builds.length >= 24) {
      List<int> sorted(List<int> v) => [...v]..sort();
      int pct(List<int> v, double q) =>
          v[(v.length * q).clamp(0, v.length - 1).toInt()];
      final b = sorted(builds);
      final r = sorted(rasters);
      debugPrint('[PERF] frames=${b.length} '
          'build p50=${pct(b, .5) ~/ 1000}ms p95=${pct(b, .95) ~/ 1000}ms max=${b.last ~/ 1000}ms | '
          'raster p50=${pct(r, .5) ~/ 1000}ms p95=${pct(r, .95) ~/ 1000}ms max=${r.last ~/ 1000}ms');
      builds.clear();
      rasters.clear();
    }
  });
}

void main() {
  if (_perfStats || kProfileMode) _installPerfProbe();
  runApp(const HuaBandApp());
}

class HuaBandApp extends StatefulWidget {
  const HuaBandApp({super.key});

  @override
  State<HuaBandApp> createState() => _HuaBandAppState();
}

class _HuaBandAppState extends State<HuaBandApp> {
  final BandController _controller = BandController();
  // Only theme changes rebuild the MaterialApp shell now. Everything else used
  // to rebuild the whole app on every one of the controller's notifications.
  final ValueNotifier<int> _chrome = ValueNotifier<int>(0);
  String? _lastTheme;
  bool? _lastSimple;

  @override
  void initState() {
    super.initState();
    _lastTheme = _controller.themeMode;
    _lastSimple = _controller.simpleMode;
    _controller.addListener(_onController);
  }

  void _onController() {
    final theme = _controller.themeMode;
    final simple = _controller.simpleMode;
    if (theme != _lastTheme || simple != _lastSimple) {
      _lastTheme = theme;
      _lastSimple = simple;
      _chrome.value++;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onController);
    _chrome.dispose();
    _controller.dispose();
    super.dispose();
  }

  ThemeMode get _mode {
    switch (_controller.themeMode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _chrome,
      builder: (context, _, __) => MaterialApp(
        title: 'HuaBand',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: _mode,
        home: HomeShell(controller: _controller),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final BandController controller;
  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  // Dashboard is the focal home tab, anchored in the middle.
  // Activity, Calendar, Data, Dashboard, Settings; Dashboard stays centre.
  static const _centerIndex = 3;
  int _tabIndex = _centerIndex;

  final ValueNotifier<int> _chrome = ValueNotifier<int>(0);
  String? _lastTheme;
  bool? _lastSimple;

  BandController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    DashboardPrefs.instance.load();
    _lastTheme = _controller.themeMode;
    _lastSimple = _controller.simpleMode;
    _controller.addListener(_onController);
  }

  void _onController() {
    if (_controller.themeMode != _lastTheme ||
        _controller.simpleMode != _lastSimple) {
      _lastTheme = _controller.themeMode;
      _lastSimple = _controller.simpleMode;
      _chrome.value++;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onController);
    _chrome.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (index == _tabIndex) return;
    setState(() => _tabIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _chrome,
      builder: (context, _, __) {
        final p = context.palette;
        void openConnection() {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => Scaffold(
                backgroundColor: p.canvas,
                appBar: AppBar(
                  backgroundColor: p.canvas,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  title: const Text('Band & Connection'),
                ),
                body: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1120),
                      child: ConnectionScreen(controller: _controller),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        final screens = <Widget>[
          WorkoutsScreen(
            controller: _controller,
            onOpenConnection: openConnection,
          ),
          CalendarScreen(controller: _controller),
          DashboardScreen(
            controller: _controller,
            onOpenConnection: openConnection,
          ),
          CustomDashboardScreen(
            controller: _controller,
            onOpenTab: _select,
            onOpenConnection: openConnection,
          ),
          SettingsScreen(
            controller: _controller,
            onOpenConnection: openConnection,
          ),
        ];
        final index = _tabIndex.clamp(0, screens.length - 1);
        final media = MediaQuery.of(context);
        final bottomInset =
            media.padding.bottom > media.viewPadding.bottom
                ? media.padding.bottom
                : media.viewPadding.bottom;

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.overlayStyle(p),
          child: Scaffold(
            backgroundColor: p.canvas,
            extendBody: true,
            body: SafeArea(
              bottom: false,
              // Tablets get a centred reading column instead of full-bleed
              // cards. Phones are narrower than this and are unaffected.
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: IndexedStack(
                    index: index,
                    children: [
                      for (final screen in screens)
                        AnimatedBuilder(
                          animation: _controller,
                          builder: (_, __) => screen,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            bottomNavigationBar: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: FrostedNavBar(
                      index: index,
                      onSelected: _select,
                      destinations: const [
                        (
                          label: 'Activity',
                          icon: Icons.directions_run_outlined,
                          activeIcon: Icons.directions_run,
                        ),
                        (
                          label: 'Calendar',
                          icon: Icons.calendar_month_outlined,
                          activeIcon: Icons.calendar_month,
                        ),
                        (
                          label: 'Data',
                          icon: Icons.insights_outlined,
                          activeIcon: Icons.insights,
                        ),
                        (
                          label: 'Dashboard',
                          icon: Icons.grid_view_rounded,
                          activeIcon: Icons.grid_view_rounded,
                        ),
                        (
                          label: 'Settings',
                          icon: Icons.tune_outlined,
                          activeIcon: Icons.tune,
                        ),
                      ],
                    ),
                  ),
                ),
                // The system navigation inset is canvas, never list content.
                SizedBox(
                  height: bottomInset,
                  width: double.infinity,
                  child: ColoredBox(color: p.canvas),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
