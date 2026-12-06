import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One modular card on the customizable center dashboard.
class DashboardCardSpec {
  final String id;
  final String label;
  final IconData icon;

  /// Occupies the full column width even in compact (bento) layout.
  final bool wide;

  const DashboardCardSpec(this.id, this.label, this.icon, {this.wide = false});
}

const dashboardCards = <DashboardCardSpec>[
  DashboardCardSpec('readiness', 'Readiness', Icons.favorite_outline),
  DashboardCardSpec('steps', "Today's steps", Icons.directions_walk,
      wide: true),
  DashboardCardSpec('sleep', 'Sleep', Icons.bedtime_outlined, wide: true),
  DashboardCardSpec('vo2', 'VO2 max & form', Icons.monitor_heart_outlined),
  DashboardCardSpec('races', 'Race predictions', Icons.timer_outlined),
  DashboardCardSpec('event', 'Next event', Icons.flag_outlined),
  DashboardCardSpec('runplan', 'Next run plan', Icons.route_outlined),
  DashboardCardSpec('workout', 'Latest workout', Icons.directions_run),
  DashboardCardSpec('hr', 'Heart rate', Icons.favorite_border),
  DashboardCardSpec('spo2', 'Blood oxygen', Icons.water_drop_outlined),
  DashboardCardSpec('stress', 'Stress', Icons.bolt_outlined),
  DashboardCardSpec('band', 'Band status', Icons.watch_outlined),
];

/// Persisted dashboard layout. One notifier so the center tab and the settings
/// customizer sheet always agree.
class DashboardPrefs extends ChangeNotifier {
  DashboardPrefs._();

  static final DashboardPrefs instance = DashboardPrefs._();

  static const _kOrder = 'dashboard_card_order';
  static const _kHidden = 'dashboard_cards_hidden';
  static const _kBento = 'dashboard_bento';

  List<String> _order = [for (final c in dashboardCards) c.id];
  Set<String> _hidden = <String>{};
  bool _bento = false;
  bool _loaded = false;

  List<String> get order => List.unmodifiable(_order);
  Set<String> get hidden => Set.unmodifiable(_hidden);
  bool get bento => _bento;
  bool get loaded => _loaded;

  DashboardCardSpec spec(String id) => dashboardCards.firstWhere(
        (c) => c.id == id,
        orElse: () => DashboardCardSpec(id, id, Icons.widgets_outlined),
      );

  List<DashboardCardSpec> get visibleCards => [
        for (final id in _order)
          if (!_hidden.contains(id)) spec(id),
      ];

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList(_kOrder) ?? const [];
    final valid = {for (final c in dashboardCards) c.id};
    final kept = [
      for (final id in stored)
        if (valid.contains(id)) id,
    ];
    _order = [
      ...kept,
      for (final c in dashboardCards)
        if (!kept.contains(c.id)) c.id,
    ];
    _hidden = (prefs.getStringList(_kHidden) ?? const []).toSet();
    _bento = prefs.getBool(_kBento) ?? false;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    enabled ? _hidden.remove(id) : _hidden.add(id);
    await prefs.setStringList(_kHidden, _hidden.toList());
    notifyListeners();
  }

  Future<void> setOrder(List<String> next) async {
    final prefs = await SharedPreferences.getInstance();
    _order = next;
    await prefs.setStringList(_kOrder, next);
    notifyListeners();
  }

  Future<void> setBento(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    _bento = value;
    await prefs.setBool(_kBento, value);
    notifyListeners();
  }

  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    _order = [for (final c in dashboardCards) c.id];
    _hidden = <String>{};
    _bento = false;
    await prefs.remove(_kOrder);
    await prefs.remove(_kHidden);
    await prefs.remove(_kBento);
    notifyListeners();
  }
}
