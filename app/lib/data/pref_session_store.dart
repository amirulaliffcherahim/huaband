import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PrefSessionStore implements SessionStore {
  /// Android Keystore-backed storage for the HiChain secret and peer id.
  /// Plain shared_preferences is left for non-secret settings only.
  static const _secure = FlutterSecureStorage();
  static const _kAuthPrefix = 'huaband.auth.';
  static const _kPeerPrefix = 'huaband.peer.';

  static const _kPairedMac = 'paired_mac';
  static const _kPairedName = 'paired_name';
  static const _kLastSyncEpoch = 'last_sync_epoch';
  static const _kAgnssUrl = 'agnss_url';
  static const _kAgnssReceipt = 'agnss_receipt';
  static const _kServerUrl = 'server_url';
  static const _kServerToken = 'server_token';
  static const _kPgnssUnsupported = 'pgnss_reply_unsupported';
  static const _kAutoSyncMinutes = 'auto_sync_minutes';
  static const _kMetToken = 'met_token';
  static const _kWeatherProvider = 'weather_provider';
  static const _kShowDeviceTab = 'show_device_tab';
  static const _kShowVerbose = 'show_verbose';
  static const _kHrZones = 'hr_zones';
  static const _kHiddenWorkouts = 'hidden_workouts';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<String> loadAgnssUrl() async {
    final p = await _prefs;
    return p.getString(_kAgnssUrl) ?? '';
  }

  Future<String> loadServerUrl() async {
    final p = await _prefs;
    return p.getString(_kServerUrl) ?? '';
  }

  Future<bool> loadPgnssReplyUnsupported() async {
    final p = await _prefs;
    return p.getBool(_kPgnssUnsupported) ?? false;
  }

  Future<void> savePgnssReplyUnsupported(bool value) async {
    final p = await _prefs;
    await p.setBool(_kPgnssUnsupported, value);
  }

  Future<Set<int>> loadHiddenWorkouts() async {
    final p = await _prefs;
    final raw = p.getString(_kHiddenWorkouts) ?? '';
    return raw
        .split(',')
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .toSet();
  }

  Future<void> saveHiddenWorkouts(Set<int> ids) async {
    final p = await _prefs;
    await p.setString(_kHiddenWorkouts, ids.join(','));
  }

  Future<List<int>> loadHrZones() async {
    final p = await _prefs;
    final raw = p.getString(_kHrZones) ?? '';
    final parsed = raw
        .split(',')
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .toList();
    return parsed.length == 6 ? parsed : const [120, 135, 150, 165, 180, 190];
  }

  Future<void> saveHrZones(List<int> zones) async {
    final p = await _prefs;
    await p.setString(_kHrZones, zones.join(','));
  }

  bool _asBool(SharedPreferences p, String key) {
    final v = p.get(key);
    if (v is bool) return v;
    if (v is String) return v.toLowerCase() == 'true';
    return false;
  }

  Future<bool> loadShowDeviceTab() async {
    final p = await _prefs;
    return _asBool(p, _kShowDeviceTab);
  }

  Future<void> saveShowDeviceTab(bool v) async {
    final p = await _prefs;
    await p.setBool(_kShowDeviceTab, v);
  }

  Future<bool> loadShowVerbose() async {
    final p = await _prefs;
    return _asBool(p, _kShowVerbose);
  }

  Future<void> saveShowVerbose(bool v) async {
    final p = await _prefs;
    await p.setBool(_kShowVerbose, v);
  }

  Future<String> loadMetToken() async {
    final p = await _prefs;
    return p.getString(_kMetToken) ?? '';
  }

  Future<void> saveMetToken(String token) async {
    final p = await _prefs;
    await p.setString(_kMetToken, token.trim());
  }

  Future<String> loadWeatherProvider() async {
    final p = await _prefs;
    return p.getString(_kWeatherProvider) ?? 'datagovmy';
  }

  Future<void> saveWeatherProvider(String provider) async {
    final p = await _prefs;
    await p.setString(_kWeatherProvider, provider);
  }

  Future<int> loadAutoSyncMinutes() async {
    final p = await _prefs;
    return p.getInt(_kAutoSyncMinutes) ?? 15;
  }

  Future<void> saveAutoSyncMinutes(int minutes) async {
    final p = await _prefs;
    await p.setInt(_kAutoSyncMinutes, minutes);
  }

  Future<String> loadServerToken() async {
    final p = await _prefs;
    return p.getString(_kServerToken) ?? '';
  }

  Future<void> saveServerToken(String token) async {
    final p = await _prefs;
    await p.setString(_kServerToken, token.trim());
  }

  Future<void> saveServerUrl(String url) async {
    final p = await _prefs;
    await p.setString(_kServerUrl, url.trim());
  }

  Future<void> saveAgnssUrl(String url) async {
    final p = await _prefs;
    await p.setString(_kAgnssUrl, url.trim());
  }

  /// Last AGNSS receipt as JSON, so "did the band accept the file?" outlives
  /// the process instead of resetting to a blank card on every restart.
  Future<AgnssReceipt?> loadAgnssReceipt() async {
    final p = await _prefs;
    final raw = p.getString(_kAgnssReceipt);
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      return m is Map ? AgnssReceipt.fromJson(Map<String, Object?>.from(m)) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveAgnssReceipt(Map<String, Object?> json) async {
    final p = await _prefs;
    await p.setString(_kAgnssReceipt, jsonEncode(json));
  }

  @override
  Future<BandAuthRecord?> loadAuthRecord(String deviceId) async {
    final secureKey = '$_kAuthPrefix$deviceId';
    BandAuthRecord? record;
    try {
      final stored = await _secure.read(key: secureKey);
      if (stored != null && stored.isNotEmpty) record = BandAuthRecord.decode(stored);
    } catch (_) {
      // Secure storage unavailable (e.g. unit tests) — legacy path below.
    }
    if (record == null) {
      final prefs = await _prefs;
      final legacy = prefs.getString('auth_key_$deviceId');
      if (legacy == null || legacy.isEmpty) return null;
      record = BandAuthRecord.decode(legacy);
      // One-time migration out of plaintext storage.
      await _writeSecureRecord(deviceId, record);
      await prefs.remove('auth_key_$deviceId');
      return record;
    }
    // Rewrite pre-v2 raw hex as a full record, keeping the same key.
    await _writeSecureRecord(deviceId, record);
    return record;
  }

  @override
  Future<void> saveAuthRecord(String deviceId, BandAuthRecord record) async {
    final prefs = await _prefs;
    final ok = await _writeSecureRecord(deviceId, record);
    if (ok) {
      await prefs.remove('auth_key_$deviceId');
    } else {
      // Fallback keeps the app usable where the Keystore plugin is absent.
      await prefs.setString('auth_key_$deviceId', jsonEncode(record.toJson()));
    }
  }

  Future<bool> _writeSecureRecord(String deviceId, BandAuthRecord record) async {
    try {
      await _secure.write(
        key: '$_kAuthPrefix$deviceId',
        value: jsonEncode(record.toJson()),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> deleteAuthRecord(String deviceId) async {
    final prefs = await _prefs;
    try {
      await _secure.delete(key: '$_kAuthPrefix$deviceId');
    } catch (_) {}
    await prefs.remove('auth_key_$deviceId');
  }

  @override
  Future<String?> loadAndroidId(String deviceId) async {
    try {
      final stored = await _secure.read(key: '$_kPeerPrefix$deviceId');
      if (stored != null && stored.isNotEmpty) return stored;
    } catch (_) {}
    final prefs = await _prefs;
    final legacy = prefs.getString('android_id_$deviceId');
    if (legacy == null || legacy.isEmpty) return null;
    try {
      await _secure.write(key: '$_kPeerPrefix$deviceId', value: legacy);
      await prefs.remove('android_id_$deviceId');
    } catch (_) {}
    return legacy;
  }

  @override
  Future<void> saveAndroidId(String deviceId, String androidId) async {
    final prefs = await _prefs;
    try {
      await _secure.write(key: '$_kPeerPrefix$deviceId', value: androidId);
      await prefs.remove('android_id_$deviceId');
    } catch (_) {
      await prefs.setString('android_id_$deviceId', androidId);
    }
  }

  Future<void> savePairedDevice(String mac, String name) async {
    final p = await _prefs;
    await p.setString(_kPairedMac, mac);
    await p.setString(_kPairedName, name);
  }

  Future<({String mac, String name})?> loadPairedDevice() async {
    final p = await _prefs;
    final mac = p.getString(_kPairedMac);
    final name = p.getString(_kPairedName);
    if (mac == null || mac.isEmpty) return null;
    return (mac: mac, name: name ?? mac);
  }

  Future<int> loadLastSyncEpoch() async {
    final p = await _prefs;
    return p.getInt(_kLastSyncEpoch) ?? 0;
  }

  Future<void> saveLastSyncEpoch(int epochSec) async {
    final p = await _prefs;
    await p.setInt(_kLastSyncEpoch, epochSec);
  }

  Future<Map<String, dynamic>> loadBandSettings() async {
    final p = await _prefs;
    final raw = p.getString('band_settings');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> saveBandSettings(Map<String, dynamic> settings) async {
    final p = await _prefs;
    await p.setString('band_settings', jsonEncode(settings));
  }

  Future<Set<String>> loadAllowedNotifApps() async {
    final p = await _prefs;
    final list = p.getStringList('allowed_notif_apps');
    return list?.toSet() ?? {};
  }

  Future<void> saveAllowedNotifApps(Set<String> pkgs) async {
    final p = await _prefs;
    await p.setStringList('allowed_notif_apps', pkgs.toList());
  }

  Future<String> loadThemeMode() async {
    final p = await _prefs;
    return p.getString('theme_mode') ?? 'system';
  }

  Future<void> saveThemeMode(String mode) async {
    final p = await _prefs;
    await p.setString('theme_mode', mode);
  }

  Future<bool> loadSimpleMode() async {
    final p = await _prefs;
    return p.getBool('simple_mode') ?? true;
  }

  Future<void> saveSimpleMode(bool value) async {
    final p = await _prefs;
    await p.setBool('simple_mode', value);
  }

  Future<void> forgetDevice(String deviceId) async {
    final p = await _prefs;
    await p.remove(_kPairedMac);
    await p.remove(_kPairedName);
    await p.remove('auth_key_$deviceId');
    await p.remove('android_id_$deviceId');
    await p.remove(_kLastSyncEpoch);
    try {
      await _secure.delete(key: '$_kAuthPrefix$deviceId');
      await _secure.delete(key: '$_kPeerPrefix$deviceId');
    } catch (_) {}
  }
}
