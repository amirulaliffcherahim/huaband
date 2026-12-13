import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/ble_scanner.dart';
import '../ble/hex_logger.dart';
import '../ble/rfcomm_huawei_transport.dart';
import 'datagovmy_weather.dart';
import 'health_api.dart';
import 'health_connect_sync.dart';
import 'sync_freshness.dart';
import 'metmalaysia_weather.dart';
import 'weather_api.dart';
import 'week_cache.dart';
import 'pref_session_store.dart';

class BandController extends ChangeNotifier {
  /// Bumped after a full server refresh; cards listen instead of the whole app.
  final ValueNotifier<int> dataRevision = ValueNotifier<int>(0);
  /// Bumped when calendar-visible data changes (events, plans, marks).
  final ValueNotifier<int> calendarRevision = ValueNotifier<int>(0);
  final HexLogger logger = HexLogger();
  final BleScanner scanner = BleScanner();
  final PrefSessionStore sessionStore = PrefSessionStore();

  String agnssUrl = '';

  /// Last AGNSS/PGNSS receipt, persisted so "did the band take the file?"
  /// survives a restart instead of reading as a stale "updated 7.2 KB".
  AgnssReceipt? agnssReceipt;

  /// A/B switch: answer PGNSS requests with "unsupported" instead of silence.
  bool _pgnssReplyUnsupported = false;
  bool get pgnssReplyUnsupported => _pgnssReplyUnsupported;
  Future<void> setPgnssReplyUnsupported(bool v) async {
    _pgnssReplyUnsupported = v;
    _agnss?.pgnssReplyUnsupported = v;
    await sessionStore.savePgnssReplyUnsupported(v);
    logger.logInfo('PGNSS handling: ${v ? 'reply unsupported' : 'silence'}');
    notifyListeners();
  }

  /// Editable heart-rate zone boundaries (6 values, ascending).
  List<int> hrZones = const [120, 135, 150, 165, 180, 190];

  Future<void> loadHrZones() async {
    hrZones = await sessionStore.loadHrZones();
    hiddenWorkouts = await sessionStore.loadHiddenWorkouts();
    notifyListeners();
  }

  Future<void> updateHrZones(List<int> zones) async {
    if (zones.length != 6) return;
    final sorted = [...zones]..sort();
    hrZones = sorted;
    await sessionStore.saveHrZones(sorted);
    notifyListeners();
  }

  /// Persists first, then pushes to the band if it is connected.
  Future<void> pushHrZones() async {
    await updateHrZones(hrZones);
    await setHrZones(hrZones);
    logger.logInfo('HR zones sent: $hrZones');
    notifyListeners();
  }

  /// Hidden-tab switches, flipped from the very bottom of Settings.
  bool showDeviceTab = false;
  bool showVerbose = false;

  Future<void> setShowDeviceTab(bool v) async {
    showDeviceTab = v;
    await sessionStore.saveShowDeviceTab(v);
    notifyListeners();
  }

  Future<void> setShowVerbose(bool v) async {
    showVerbose = v;
    await sessionStore.saveShowVerbose(v);
    notifyListeners();
  }

  /// 'openmeteo' or 'metmalaysia'.
  String weatherProvider = 'datagovmy';
  String metToken = '';

  Future<void> setWeatherProvider(String provider) async {
    weatherProvider = provider;
    await sessionStore.saveWeatherProvider(provider);
    notifyListeners();
  }

  Future<void> setMetToken(String token) async {
    metToken = token.trim();
    await sessionStore.saveMetToken(metToken);
    notifyListeners();
  }

  /// Minutes between automatic syncs while connected. 0 disables.
  int autoSyncMinutes = 15;
  Timer? _autoSyncTimer;
  bool get isConnected => stage == HandshakeStage.connected;
  bool get agnssActive => _agnss?.active ?? false;

  /// Server address for health storage (hua-node). Empty = local-only session.
  String serverUrl = '';
  String serverToken = '';
  HealthSummary? healthSummary;
  HealthAnalytics? healthAnalytics;
  int analyticsDays = 30;
  HealthApi? _api;

  /// One device id for every server call. Missing pair must not mean
  /// three different fallbacks ('', 'default', 'unknown').
  String get serverDevice =>
      (pairedMac?.isNotEmpty ?? false) ? pairedMac! : 'default';

  HealthApi? get api {
    if (serverUrl.trim().isEmpty) return null;
    return _api ??= HealthApi(baseUrl: serverUrl, token: serverToken);
  }

  List<ScannedBand> scannedBands = [];
  bool isScanning = false;
  bool showAllDevices = false;

  HandshakeStage stage = HandshakeStage.disconnected;
  String? errorMessage;

  String? pairedMac;
  String? pairedName;
  ProductInfoResponse? productInfo;
  int? batteryLevel;
  FitnessTotalsResponse? todayTotals;
  List<StepSample> stepSamples = [];
  List<SleepFrame> sleepFrames = [];
  bool isSyncing = false;
  DateTime? _lastSyncAt;
  Timer? _keepaliveTimer;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  bool _manualDisconnect = false;
  String themeMode = 'system';

  Future<void> setThemeMode(String mode) async {
    themeMode = mode;
    await sessionStore.saveThemeMode(mode);
    notifyListeners();
  }

  // F2 - sequence data
  SequenceFile? lastSequenceFile;
  String lastSequenceName = '';
  List<SleepStage> decodedSleepStages = [];
  DateTime? _lastStageFetchAt;

  /// Appends/updates sleep stages by timestamp without discarding older nights.
  void _mergeSleepStages(List<SleepStage> incoming) {
    if (incoming.isEmpty) return;
    final byTs = <int, SleepStage>{
      for (final s in decodedSleepStages) s.timestampSec: s,
      for (final s in incoming)
        if (s.timestampSec > 0) s.timestampSec: s,
    };
    decodedSleepStages = byTs.values.toList()
      ..sort((a, b) => a.timestampSec.compareTo(b.timestampSec));
  }
  List<int?> decodedSamples = [];
  List<StressEntry> decodedStress = [];

  // F8 - watchfaces
  List<InstalledWatchface> watchfaces = [];
  WatchfaceDeviceParams? watchfaceParams;
  Map<String, String> watchfaceNames = {};
  bool isLoadingWatchfaces = false;
  double? watchfaceUploadProgress;

  // F3 - workouts
  List<WorkoutRef> workoutRefs = [];

  /// Workout numbers the user has deleted from the app view. Stored so they do
  /// not reappear on the next sync. Nothing is removed from the band.
  Set<int> hiddenWorkouts = {};
  List<WorkoutSummary> workoutSummaries = [];

  /// Everything hua-node holds (band + Strava history already in its index).
  List<ServerWorkout> serverWorkouts = [];
  final Map<int, List<TrackPoint>> workoutTracks = {};
  List<Map<String, dynamic>> savedRunPlans = [];
  List<Map<String, dynamic>> savedRunSchedules = [];
  bool isLoadingWorkouts = false;

  // F5 - alarms & health/device settings (persisted in PrefSessionStore)
  List<EventAlarm> alarms = [];
  SmartAlarm? smartAlarm;
  bool trueSleep = false;
  bool continuousHr = false;
  bool autoSpo2 = false;
  bool highHrAlert = false;
  bool lowHrAlert = false;
  bool lowSpo2Alert = false;
  int highHrThreshold = 160;
  int lowHrThreshold = 50;
  int lowSpo2Threshold = 90;
  bool raiseToWake = true;
  bool dndEnabled = false;
  bool use24h = true;
  bool standReminder = true;

  // Strava real historical sport data & Phase 1 endurance analytics
  StravaStatsSnapshot? stravaStats;
  List<StravaActivity> stravaActivities = const [];
  bool stravaSyncing = false;
  PmcSnapshot? pmcSnapshot;
  HeatPacesSnapshot? heatPaces;
  List<ShoeItem> shoes = const [];
  OverviewSnapshot? overview;
  AchievementsSnapshot? achievements;
  RecordsSnapshot? topRecords;
  RiskSnapshot? riskSnapshot;
  String overviewGranularity = 'week';
  String overviewRange = '6M';
  /// Explicit chart window (period keys: week = Monday YYYY-MM-DD,
  /// month = YYYY-MM, year = YYYY). Empty = follow the preset [overviewRange].
  String overviewFrom = '';
  String overviewTo = '';

  // F3 - phone-assisted GPS
  Timer? _gpsTimer;
  bool gpsAssistActive = false;
  DateTime? get lastAgnssAt => _agnss?.lastUploadedAt;
  int? get lastAgnssBytes => _agnss?.lastUploadedBytes;
  String? get lastAgnssError => _agnss?.lastError;
  /// True between offering the file and the band's `1C/06`.
  bool get agnssAwaitingAck => _agnss?.active ?? false;
  /// Why the last PGNSS pass was refused (expired window, nothing on server).
  String? get agnssPgnssSkip => _agnss?.lastPgnssSkip ?? agnssReceipt?.note;

  String get effectiveAgnssUrl {
    final explicit = agnssUrl.trim();
    if (explicit.isNotEmpty) return explicit;
    final srv = serverUrl.trim();
    if (srv.isEmpty) return '';
    return '${srv.endsWith('/') ? srv.substring(0, srv.length - 1) : srv}/api/agnss/rtcm33';
  }

  Future<bool> updateAgnssNow() async {
    final m = _agnss;
    if (m == null || stage != HandshakeStage.connected) {
      agnssReceipt = AgnssReceipt(
        at: DateTime.now(),
        kind: 'agnss',
        bytes: 0,
        error: 'band not connected',
      );
      await sessionStore.saveAgnssReceipt(agnssReceipt!.toJson());
      notifyListeners();
      return false;
    }
    final ok = await m.triggerUpdate();
    _absorbReceipt();
    notifyListeners();
    return ok;
  }

  /// Copy the manager's receipt into the persisted one when it changed.
  void _absorbReceipt() {
    final r = _agnss?.receipt;
    if (r == null || identical(r, agnssReceipt)) return;
    agnssReceipt = r;
    unawaited(sessionStore.saveAgnssReceipt(r.toJson()));
  }

  /// A fresh phone fix for the band's receiver: `lat/lon` plus UTC time.
  /// The band needs a coarse position to turn an ephemeris download into a
  /// ~30 s fix instead of a blind sky search.
  Future<({CoarseFix? fix, String? error})> _readCoarseFix() async {
    var status = await Permission.locationWhenInUse.status;
    if (!status.isGranted) {
      status = await Permission.locationWhenInUse.request();
    }
    if (!status.isGranted) {
      return (
        fix: null,
        error: status.isPermanentlyDenied
            ? 'Location permission denied — enable it in Settings'
            : 'Location permission denied',
      );
    }
    if (stage != HandshakeStage.connected) {
      return (fix: null, error: 'band not connected');
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map>('getLocation');
      if (raw == null) return (fix: null, error: 'no phone GPS fix yet');
      final lat = (raw['lat'] as num).toDouble();
      final lon = (raw['lon'] as num).toDouble();
      return (
        fix: CoarseFix(
          lat: lat,
          lon: lon,
          unixS: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          altM: (raw['alt'] as num?)?.toDouble(),
          accuracyM: (raw['acc'] as num?)?.toDouble(),
        ),
        error: null,
      );
    } catch (e) {
      return (fix: null, error: 'location read failed: $e');
    }
  }

  // F4 - notifications
  int _msgId = 0;
  String lastNotification = '';
  Set<String> allowedNotifApps = {};

  // F6 - media & find phone
  MusicControlEvent? lastMusicEvent;
  bool findPhoneRinging = false;
  void Function(int button)? onMusicButton;

  // F7 - weather & location
  String weatherLocation = '';
  bool weatherSent = false;
  ({double lat, double lon})? lastLocation;
  DateTime? _lastWeatherPushAt;

  static const _deviceEvents = EventChannel('com.huaband.app/events');
  StreamSubscription<dynamic>? _eventSub;
  bool notificationsAccess = false;

  int _lastMusicSignature = 0;
  String _lastNotificationKey = '';

  Future<void> Function()? _disposeTransport;
  PacketDispatcher? _dispatcher;
  RfcommHuaweiTransport? _transport;
  ParamsProvider? _params;
  AgnssManager? _agnss;
  DataSyncClient? _syncClient;
  StreamSubscription<List<ScannedBand>>? _scanSub;
  StreamSubscription<bool>? _connSub;

  Future<void> refreshNotificationAccess() async {
    try {
      notificationsAccess = await _methodChannel
              .invokeMethod<bool>('notificationsEnabled') ??
          false;
    } catch (_) {
      notificationsAccess = false;
    }
    notifyListeners();
  }

  Future<void> openNotificationSettings() async {
    try {
      await _methodChannel.invokeMethod('openNotificationSettings');
    } catch (_) {}
  }

  Future<List<({String pkg, String name})>> getInstalledApps() async {
    try {
      final raw =
          await _methodChannel.invokeMethod<List>('getInstalledApps') ?? const [];
      return [
        for (final item in raw)
          if (item is Map)
            (
              pkg: item['pkg']?.toString() ?? '',
              name: item['name']?.toString() ?? '',
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> setAppNotifAllowed(String pkg, bool allow) async {
    if (allow) {
      allowedNotifApps.add(pkg);
    } else {
      allowedNotifApps.remove(pkg);
    }
    await sessionStore.saveAllowedNotifApps(allowedNotifApps);
    notifyListeners();
  }

  static const _methodChannel = MethodChannel('com.huaband.app/rfcomm');

  void _wireDeviceEvents() {
    _eventSub?.cancel();
    _eventSub = _deviceEvents.receiveBroadcastStream().listen((raw) async {
      if (raw is! Map) return;
      final type = raw['type'];
      // F4 - mirror Android notifications on the band.
      if (type == 'notification') {
        final pkg = raw['pkg']?.toString() ?? '';
        if (allowedNotifApps.isNotEmpty &&
            pkg.isNotEmpty &&
            !allowedNotifApps.contains(pkg)) {
          return;
        }
        final key = raw['key']?.toString() ?? '';
        if (key.isNotEmpty && key == _lastNotificationKey) return;
        _lastNotificationKey = key;
        await sendNotification(
          appName: raw['app']?.toString() ?? '',
          title: raw['title']?.toString() ?? '',
          body: raw['body']?.toString() ?? '',
          notificationKey: key.isEmpty ? null : key,
        );
        return;
      }
      // F4 - incoming call state -> band ring/stop.
      if (type == 'call') {
        final state = raw['state']?.toString() ?? '';
        final number = raw['number']?.toString() ?? '';
        if (state == 'ringing') {
          await sendNotification(
            appName: 'Call',
            title: number.isEmpty ? 'Incoming call' : number,
            body: '',
            kind: NotificationKind.startCall,
          );
        } else if (state == 'offhook' || state == 'idle') {
          await sendNotification(
            appName: 'Call',
            title: '',
            body: '',
            kind: NotificationKind.stop,
          );
        }
        return;
      }
      // F6 - push track info to the band.
      if (type == 'media') {
        final artist = raw['artist']?.toString() ?? '';
        final title = raw['title']?.toString() ?? '';
        final playing = raw['playing'] == true;
        final sig = '$artist|$title|$playing'.hashCode;
        if (sig == _lastMusicSignature) return;
        _lastMusicSignature = sig;
        await sendMusicInfo(
          artist: artist,
          song: title,
          playState: playing ? MusicPlayState.playing : MusicPlayState.paused,
        );
        return;
      }
      // F6 - band asked the phone to ring.
      if (type == 'find_phone') {
        if (raw['start'] == true) {
          await _methodChannel.invokeMethod('startRing');
        }
        return;
      }
      // Instant sync when OS Bluetooth detects the paired watch nearby.
      if (type == 'band_detected') {
        final mac = raw['mac']?.toString().toUpperCase() ?? '';
        if (pairedMac != null &&
            mac == pairedMac!.toUpperCase() &&
            stage == HandshakeStage.disconnected &&
            !_autoConnecting) {
          logger.logInfo('Watch detected ($mac) — auto-syncing on the spot');
          unawaited(_autoConnectAndSync());
        }
        return;
      }
    }, onError: (_) {});
  }

  final bool headless;
  late final Future<void> ready;
  bool _autoConnecting = false;

  Future<void> _autoConnectAndSync() async {
    if (_autoConnecting ||
        pairedMac == null ||
        (stage != HandshakeStage.disconnected &&
            stage != HandshakeStage.failed)) {
      return;
    }
    // Skip when Bluetooth is off or OS has no bond for this MAC.
    try {
      final btOn =
          await _methodChannel.invokeMethod<bool>('isBluetoothEnabled') ?? true;
      if (!btOn) {
        logger.logInfo('Auto-sync paused: Bluetooth is off');
        return;
      }
      final bonded = await _methodChannel
              .invokeMethod<bool>('isBonded', {'mac': pairedMac}) ??
          false;
      if (!bonded) {
        logger.logInfo('Auto-sync skipped: $pairedMac is not bonded');
        return;
      }
    } catch (_) {}
    _autoConnecting = true;
    try {
      await reconnectSaved();
    } catch (_) {
    } finally {
      _autoConnecting = false;
    }
  }

  BandController({this.headless = false}) {
    if (!headless) {
      _wireDeviceEvents();
      refreshNotificationAccess();
      _scanSub = scanner.results.listen((list) {
        scannedBands = list;
        if (pairedMac != null &&
            stage == HandshakeStage.disconnected &&
            !_autoConnecting) {
          for (final b in list) {
            if (b.mac.toUpperCase() == pairedMac!.toUpperCase()) {
              logger.logInfo('BLE detected paired watch (${b.mac}) — connecting & syncing');
              _autoConnecting = true;
              scanner.stopScan().then((_) => connectToBand(b)).whenComplete(() {
                _autoConnecting = false;
              });
              break;
            }
          }
        }
        notifyListeners();
      });
    }
    ready = _loadSaved();
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    try {
      await _methodChannel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<void> _loadSaved() async {
    agnssUrl = await sessionStore.loadAgnssUrl();
    agnssReceipt = await sessionStore.loadAgnssReceipt();
    final saved = await sessionStore.loadPairedDevice();
    if (saved != null) {
      pairedMac = saved.mac;
      pairedName = saved.name;
    }
    serverUrl = await sessionStore.loadServerUrl();
    serverToken = await sessionStore.loadServerToken();
    _pgnssReplyUnsupported = await sessionStore.loadPgnssReplyUnsupported();
    autoSyncMinutes = await sessionStore.loadAutoSyncMinutes();
    hrZones = await sessionStore.loadHrZones();
    hiddenWorkouts = await sessionStore.loadHiddenWorkouts();
    allowedNotifApps = await sessionStore.loadAllowedNotifApps();
    themeMode = await sessionStore.loadThemeMode();
    simpleMode = await sessionStore.loadSimpleMode();
    final prefs = await SharedPreferences.getInstance();
    systemHealthSync = prefs.getBool(_kHealthConnectEnabled) ?? false;
    if (systemHealthSync) systemHealthStatus = 'Enabled';
    showDeviceTab = await sessionStore.loadShowDeviceTab();
    showVerbose = await sessionStore.loadShowVerbose();
    weatherProvider = await sessionStore.loadWeatherProvider();
    metToken = await sessionStore.loadMetToken();
    final bs = await sessionStore.loadBandSettings();
    if (bs.isNotEmpty) {
      trueSleep = bs['trueSleep'] == true;
      continuousHr = bs['continuousHr'] == true;
      autoSpo2 = bs['autoSpo2'] == true;
      highHrAlert = bs['highHrAlert'] == true;
      lowHrAlert = bs['lowHrAlert'] == true;
      lowSpo2Alert = bs['lowSpo2Alert'] == true;
      highHrThreshold = (bs['highHr'] as num?)?.toInt() ?? 160;
      lowHrThreshold = (bs['lowHr'] as num?)?.toInt() ?? 50;
      lowSpo2Threshold = (bs['lowSpo2'] as num?)?.toInt() ?? 90;
      raiseToWake = bs['raiseToWake'] != false;
      dndEnabled = bs['dndEnabled'] == true;
      use24h = bs['use24h'] != false;
      standReminder = bs['standReminder'] != false;
    }
    // 1) paint from the 7-day cache immediately (no network wait)
    try {
      stepSamples = await WeekCache.instance.samples();
      sleepFrames = await WeekCache.instance.sleep();
      final cachedTotals = await WeekCache.instance.latestTotals();
      if (cachedTotals != null) todayTotals = cachedTotals;
      logger.logInfo('Cache: ${stepSamples.length} samples '
          '(${await WeekCache.instance.rowCount()} rows, '
          '${(await WeekCache.instance.sizeBytes()) ~/ 1024} KB)');
    } catch (e) {
      logger.logInfo('Cache load failed: $e');
    }
    notifyListeners();
    // 2) then reconcile with the server in the background
    await refreshFromServer();
    notifyListeners();
    // 3) if paired, auto-connect & sync right away
    if (!headless && pairedMac != null && stage == HandshakeStage.disconnected) {
      unawaited(_autoConnectAndSync());
    }
  }

  void _rebuildAgnss() {
    final d = _dispatcher;
    if (d == null) return;
    final resolved = effectiveAgnssUrl;
    final srv = serverUrl.trim();
    final pgnssBase = srv.isEmpty
        ? ''
        : '${srv.endsWith('/') ? srv.substring(0, srv.length - 1) : srv}/api/pgnss';
    _agnss = AgnssManager(
      dispatcher: d,
      source: resolved.isEmpty
          ? NullAgnssSource()
          : HttpAgnssSource(
              url: resolved,
              bearerToken: serverToken,
              log: logger.logInfo,
            ),
      coarseFix: _readCoarseFix,
      pgnssSource: pgnssBase.isEmpty
          ? null
          : HttpPgnssSource(
              baseUrl: pgnssBase,
              bearerToken: serverToken,
              log: logger.logInfo,
            ),
      log: logger.logInfo,
      onStateChanged: () {
        _absorbReceipt();
        notifyListeners();
      },
    )..pgnssReplyUnsupported = _pgnssReplyUnsupported;
  }

  Future<void> setServerUrl(String url, {String? token}) async {
    serverUrl = url.trim();
    if (token != null) {
      serverToken = token.trim();
      await sessionStore.saveServerToken(serverToken);
    }
    _api = null;
    await sessionStore.saveServerUrl(serverUrl);
    _rebuildAgnss();
    await refreshFromServer();
    notifyListeners();
  }

  /// Pull the 7-day rollup + latest totals from hua-node. The app holds no
  /// history of its own, so this is the dashboard's only source.
  Future<void> refreshFromServer() async {
    final a = api;
    if (a == null) {
      healthSummary = null;
      return;
    }
    final activeDev = pairedMac ?? 'default';
    // Batch 1: everything the visible tabs need, fetched together.
    final batch1 = await Future.wait<dynamic>([
      a.summary(activeDev, days: 7),
      a.analytics(activeDev, days: analyticsDays),
      a.sleepStages(activeDev),
      a.runPlans(activeDev),
      a.runSchedules(activeDev),
    ]);
    final s = batch1[0];
    if (s == null) {
      // Do NOT bail out: stages/workouts/analytics are independent calls and
      // must still load when the summary endpoint is slow or unavailable.
      logger.logInfo('hua-node summary unavailable');
    } else {
      healthSummary = s;
      if (s.latestTotals != null) todayTotals = s.latestTotals;
    }
    final analytics = batch1[1];
    if (analytics != null) healthAnalytics = analytics;
    final serverStages = (batch1[2] as List).cast<SleepStage>();
    if (serverStages.isNotEmpty) {
      _mergeSleepStages(serverStages);
      logger.logInfo('Sleep stages from hua-node: ${decodedSleepStages.length}');
    }
    savedRunPlans = (batch1[3] as List).cast<Map<String, dynamic>>();
    savedRunSchedules = (batch1[4] as List).cast<Map<String, dynamic>>();
    // Second attempt at the summary if the first failed.
    if (healthSummary == null) {
      final retry = await a.summary(activeDev, days: 7);
      if (retry != null) {
        healthSummary = retry;
        if (retry.latestTotals != null) todayTotals = retry.latestTotals;
      }
    }
    // Batch 2: heavier payloads in parallel, still before first paint settles.
    final batch2 = await Future.wait<dynamic>([
      a.samples(activeDev, limit: 2000),
      a.workouts(activeDev, limit: 50),
    ]);
    final recent = (batch2[0] as List).cast<StepSample>();
    if (recent.isNotEmpty) {
      stepSamples = recent;
      try {
        await WeekCache.instance.putSamples(recent);
      } catch (_) {}
    }
    final srvWorkouts =
        (batch2[1] as List).cast<({WorkoutSummary summary, List<TrackPoint> track})>();
    await loadServerWorkouts();
    if (srvWorkouts.isNotEmpty) {
      // The server may hold a GPS track the band fetch never delivered (2C
      // download failed, app killed mid-sync). Fill the gaps first so a run
      // whose band track is missing still opens with its route.
      for (final item in srvWorkouts) {
        if (item.track.isNotEmpty &&
            (workoutTracks[item.summary.number]?.isEmpty ?? true)) {
          workoutTracks[item.summary.number] = item.track;
        }
      }
      if (workoutSummaries.isEmpty) {
        workoutSummaries = [
          for (final item in srvWorkouts)
            if (!hiddenWorkouts.contains(item.summary.number)) item.summary
        ];
      }
    }
    // Pull real historical Strava sport data & Phase 1-2 endurance analytics
    // concurrently via Future.wait (6x faster startup than sequential awaits).
    try {
      final dev = pairedMac ?? 'default';
      final results = await Future.wait<dynamic>([
        a.stravaStats(),
        a.stravaActivities(limit: 100),
        a.pmc(dev, days: 90),
        a.heatPaces(dev, tempC: 29.4, rhPct: 78),
        a.shoes(dev),
        a.overview(dev,
            granularity: overviewGranularity,
            range: overviewRange,
            sport: 'run'),
        a.achievements(dev),
        a.records(dev),
        a.risk(dev),
      ]);
      if (results[0] != null) stravaStats = results[0] as StravaStatsSnapshot;
      final acts = results[1] as List<StravaActivity>;
      if (acts.isNotEmpty) stravaActivities = acts;
      if (results[2] != null) pmcSnapshot = results[2] as PmcSnapshot;
      if (results[3] != null) heatPaces = results[3] as HeatPacesSnapshot;
      final sh = results[4] as List<ShoeItem>;
      if (sh.isNotEmpty) shoes = sh;
      if (results[5] != null) overview = results[5] as OverviewSnapshot;
      if (results[6] != null) achievements = results[6] as AchievementsSnapshot;
      if (results[7] != null) topRecords = results[7] as RecordsSnapshot;
      if (results[8] != null) riskSnapshot = results[8] as RiskSnapshot;
      if (isConnected) {
        await syncProfileToBand();
      }
    } catch (e) {
      logger.logInfo('Strava/endurance fetch skipped: $e');
    }
    logger.logInfo('hua-node: ${healthSummary?.daily.length ?? 0} days, '
        '${healthSummary?.sampleCount ?? 0} samples, '
        '${srvWorkouts.length} workouts, '
        '${decodedSleepStages.length} sleep stages');
    dataRevision.value++;
  }

  Future<void> setAgnssUrl(String url) async {
    agnssUrl = url.trim();
    await sessionStore.saveAgnssUrl(agnssUrl);
    _rebuildAgnss();
    notifyListeners();
  }

  Future<bool> ensureBlePermissions() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? false;
    final connOk = statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    // Scanning does not need location (BLUETOOTH_SCAN is flagged
    // neverForLocation), but the AGNSS coarse hint does. Say so instead of
    // letting the band run a blind sky search.
    final locOk = statuses[Permission.locationWhenInUse]?.isGranted ?? false;
    if (!locOk) {
      logger.logInfo('Location permission denied — AGNSS gets no coarse position');
    }
    return scanOk && connOk;
  }

  Future<bool> ensureCameraPermission() async {
    final status = await Permission.camera.request();
    return status.isGranted;
  }

  Future<void> toggleScan() async {
    if (isScanning) {
      await scanner.stopScan();
      isScanning = false;
      notifyListeners();
      return;
    }
    errorMessage = null;
    final ok = await ensureBlePermissions();
    if (!ok) {
      errorMessage = 'Bluetooth permissions denied';
      notifyListeners();
      return;
    }
    isScanning = true;
    notifyListeners();
    try {
      await scanner.startScan(showAllDevices: showAllDevices);
    } catch (e) {
      errorMessage = 'Scan error: $e';
      logger.logInfo(errorMessage!);
    } finally {
      isScanning = false;
      notifyListeners();
    }
  }

  Future<void> setShowAllDevices(bool value) async {
    showAllDevices = value;
    notifyListeners();
    if (isScanning) {
      await scanner.stopScan();
      isScanning = false;
      await toggleScan();
    }
  }

  Future<void> connectByQrTarget(QrTarget target) async {
    errorMessage = null;
    final ok = await ensureBlePermissions();
    if (!ok) {
      errorMessage = 'Bluetooth permissions denied';
      notifyListeners();
      return;
    }
    logger.logInfo(
      'QR target: btName=${target.btName}, mac=${target.mac}, type=${target.deviceType}',
    );
    isScanning = true;
    notifyListeners();

    ScannedBand? matched;
    final completer = Completer<ScannedBand?>();
    late final StreamSubscription<List<ScannedBand>> sub;
    sub = scanner.results.listen((list) {
      for (final b in list) {
        final macMatch = target.mac != null &&
            b.mac.toUpperCase() == target.mac!.toUpperCase();
        final nameMatch = target.btName != null &&
            b.name.toLowerCase() == target.btName!.toLowerCase();
        final suffixMatch = target.nameSuffix != null &&
            b.name.toLowerCase().endsWith('-${target.nameSuffix!.toLowerCase()}');
        if (macMatch || nameMatch || suffixMatch) {
          if (!completer.isCompleted) completer.complete(b);
          break;
        }
      }
    });

    try {
      unawaited(scanner.startScan(
        showAllDevices: true,
        timeout: const Duration(seconds: 12),
      ));
      matched = await completer.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () => null,
      );
    } finally {
      await sub.cancel();
      await scanner.stopScan();
      isScanning = false;
      notifyListeners();
    }

    if (matched == null) {
      errorMessage =
          'Could not find ${target.btName ?? target.mac} over BLE. Make sure band is awake.';
      logger.logInfo(errorMessage!);
      notifyListeners();
      return;
    }
    await connectToBand(matched);
  }

  bool _connecting = false;

  Future<void> connectToBand(
    ScannedBand band, {
    bool allowFreshRetry = true,
  }) async {
    if (_connecting) {
      logger.logInfo('Connect already in progress — ignoring overlapping request');
      return;
    }
    _connecting = true;
    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    try {
    if (isScanning) {
      await scanner.stopScan();
      isScanning = false;
    }
    await disconnect(manual: false);

    errorMessage = null;
    stage = HandshakeStage.connecting;
    pairedMac = band.mac;
    pairedName = band.name;
    notifyListeners();

    try {
      final rfcomm = RfcommHuaweiTransport(mac: band.mac, logger: logger);
      await rfcomm.connect();
      _disposeTransport = rfcomm.dispose;
      _connSub?.cancel();
      _connSub = rfcomm.connectionState.listen((ok) {
        if (!ok && stage == HandshakeStage.connected) {
          logger.logInfo('Band RFCOMM link closed — marking disconnected');
          _keepaliveTimer?.cancel();
          _keepaliveTimer = null;
          stage = HandshakeStage.disconnected;
          _syncClient = null;
          notifyListeners();
          _scheduleReconnect();
        }
      });


      final params = ParamsProvider();
      _params = params;
      _transport = rfcomm;
      final dispatcher = PacketDispatcher(transport: rfcomm, params: params);
      _dispatcher = dispatcher;

      // GNSS/AGNSS ephemeris upload (1F/* + 1C/*).
      agnssUrl = await sessionStore.loadAgnssUrl();
      _rebuildAgnss();

      // Auto-reply to band-initiated requests (required to exit the pairing screen).
      // 01/10 PhoneInfo -> real values. 0F/04 + 08/08 -> success ACK.
      // NB: 01/3D is a band->phone WearStatus NOTIFY (01=02). Replying to it makes the
      // band re-send it immediately -> ACK storm (observed 3098 frames in one session).
      final lastReplyAt = <int, DateTime>{};
      dispatcher.unsolicitedPackets.listen((pkt) async {
        if (pkt.serviceId == 0x1F || pkt.serviceId == 0x1C) {
          try {
            await _agnss?.handle(pkt);
          } catch (e) {
            logger.logInfo('AGNSS error: $e');
          }
          return;
        }
        final tlv = pkt.tlv;
        if (tlv == null) return;
        final isAck = tlv.entries.length == 1 &&
            tlv.contains(0x7F) &&
            tlv.getAsIntOr(0x7F, 0) == HuaweiConstants.resultSuccessInt;
        if (isAck) return;

        // F3 - phone-assisted GPS (band -> phone 18/02 start/stop, 18/06 status, 18/08 heartbeat).
        if (pkt.serviceId == GpsAndTimeService.id) {
          if (pkt.commandId == GpsStatusPacket.cmdId) {
            final enable = GpsStatusPacket.parseEnable(tlv);
            await rfcomm.sendFrames(GpsStatusPacket.encodeAck(params));
            _setGpsAssist(enable);
            return;
          }
          if (pkt.commandId == GpsStatusQueryPacket.cmdId) {
            await rfcomm.sendFrames(
                GpsStatusQueryPacket.encodeAck(params, available: true));
            return;
          }
          if (pkt.commandId == GpsHeartbeatPacket.cmdId) {
            await rfcomm.sendFrames(GpsHeartbeatPacket.encodeAck(params));
            return;
          }
        }

        // F8 - watchface install/switch confirm (27/05).
        if (pkt.serviceId == WatchfaceService.id &&
            pkt.commandId == WatchfaceConfirmPacket.cmdId) {
          final fn = tlv.getStringOrNull(0x01);
          final ver = tlv.getStringOrNull(0x02);
          if (fn != null && ver != null) {
            await rfcomm.sendFrames(WatchfaceConfirmPacket.encodeRequest(
              params,
              fileName: fn,
              version: ver,
            ));
          }
          return;
        }

        // F6 - media buttons arrive unencrypted on 25/03.
        if (pkt.serviceId == MusicService.id && pkt.commandId == 0x03) {
          final ev = MusicControlEvent.fromTlv(tlv);
          lastMusicEvent = ev;
          if (ev.button != null) {
            logger.logInfo('Band media button: ${ev.button}');
            onMusicButton?.call(ev.button!);
          }
          notifyListeners();
          return;
        }
        // F6 - find phone (band -> phone ring).
        if (pkt.serviceId == FindPhoneService.id && pkt.commandId == 0x01) {
          final ev = FindPhoneEvent.fromTlv(tlv);
          findPhoneRinging = ev.start;
          logger.logInfo('Find phone: ${ev.start ? 'start' : 'stop'}');
          try {
            await _methodChannel.invokeMethod(
                ev.start ? 'startRing' : 'stopRing');
          } catch (_) {}
          notifyListeners();
          return;
        }
        // F7 - band asks for weather support (0F/02,06) or requests fresh weather (0F/03).
        if (pkt.serviceId == WeatherService.id &&
            (pkt.commandId == 0x02 || pkt.commandId == 0x06)) {
          lastReplyAt[(pkt.serviceId << 8) | pkt.commandId] = DateTime.now();
          await rfcomm.sendFrames(WeatherSupportPacket.encodeRequest(params));
          return;
        }
        if (pkt.serviceId == WeatherService.id &&
            pkt.commandId == WeatherRefreshPacket.cmdId) {
          final k = (pkt.serviceId << 8) | pkt.commandId;
          final prev = lastReplyAt[k];
          if (prev == null || DateTime.now().difference(prev).inSeconds >= 2) {
            lastReplyAt[k] = DateTime.now();
            logger.logInfo('Band requested weather refresh (0F/03)');
            await rfcomm.sendFrames(
                WeatherRefreshPacket.encodeAck(params, ok: true));
            unawaited(syncWeatherAuto(force: true));
          }
          return;
        }
        // F5 - band asks for its alarm list.
        if (pkt.serviceId == AlarmsService.id &&
            (pkt.commandId == AlarmsListPacket.eventCmdId ||
                pkt.commandId == AlarmsListPacket.smartCmdId)) {
          lastReplyAt[(pkt.serviceId << 8) | pkt.commandId] = DateTime.now();
          if (pkt.commandId == AlarmsListPacket.eventCmdId) {
            final parsed = AlarmsListPacket.parseEventAlarms(tlv);
            if (parsed.isNotEmpty) {
              alarms = parsed;
              logger.logInfo('Band reported ${parsed.length} alarm(s)');
              notifyListeners();
            }
          }
          return;
        }

        final key = (pkt.serviceId << 8) | pkt.commandId;
        final now = DateTime.now();
        final last = lastReplyAt[key];
        if (last != null && now.difference(last).inSeconds < 2) return;

        try {
          if (pkt.serviceId == DeviceConfigService.id &&
              pkt.commandId == PhoneInfoPacket.cmdId) {
            lastReplyAt[key] = now;
            logger.logInfo('Replying to band-initiated 01/10 PhoneInfo...');
            await rfcomm.sendFrames(PhoneInfoPacket.encodeReply(params, tlv));
            return;
          }
          final needsAck =
              (pkt.serviceId == 0x0F && pkt.commandId == 0x04) ||
                  (pkt.serviceId == 0x08 && pkt.commandId == 0x08);
          if (needsAck) {
            lastReplyAt[key] = now;
            logger.logInfo(
              'ACKing band-initiated '
              '${pkt.serviceId.toRadixString(16).padLeft(2, '0')}/'
              '${pkt.commandId.toRadixString(16).padLeft(2, '0')}',
            );
            await rfcomm.sendFrames(SuccessAckPacket.encode(
              params,
              serviceId: pkt.serviceId,
              commandId: pkt.commandId,
            ));
            // Official Turns 1-4 always follow 0F/04 ACK with 0F/0C push enable.
            if (pkt.serviceId == WeatherService.id && pkt.commandId == 0x04) {
              await rfcomm.sendFrames(
                  WeatherPushEnablePacket.encodeRequest(params));
            }
          }
        } catch (e) {
          logger.logInfo('Auto-reply failed: $e');
        }
      });

      final machine = HandshakeMachine(
        dispatcher: dispatcher,
        sessionStore: sessionStore,
        deviceId: band.mac,
        deviceBtName: band.name,
        onStageChanged: (s) {
          stage = s;
          logger.logInfo('Stage -> ${s.name}');
          notifyListeners();
        },
      );

      final result = await machine.run();
      productInfo = result.productInfo;
      batteryLevel = result.batteryLevel;
      await sessionStore.savePairedDevice(band.mac, band.name);
      _syncClient = DataSyncClient(dispatcher, log: logger.logInfo);

      // Post-connect companion setup verified against official Turns 1-4:
      // enables notifications (02/05,02,04), weather push (0F/09,05,0C),
      // and GPS assist (18/04,18/01 — triggers band's 1F/01 AGNSS within ~0.5s).
      try {
        await rfcomm.sendFrames(NotificationCapabilitiesPacket.encodeRequest(params));
        await rfcomm.sendFrames(NotificationFilterQueryPacket.encodeRequest(params));
        await rfcomm.sendFrames(NotificationStatePacket.encodeRequest(params, status: 1));
        await rfcomm.sendFrames(WeatherCapabilityPacket.encodeRequest(params));
        await rfcomm.sendFrames(WeatherTempFormatPacket.encodeRequest(params));
        await rfcomm.sendFrames(WeatherPushEnablePacket.encodeRequest(params));
        await rfcomm.sendFrames(GpsConfigPacket.encodeRequest(params));
        await rfcomm.sendFrames(GpsParametersPacket.encodeRequest(params));
        await syncProfileToBand();
      } catch (e) {
        logger.logInfo('Post-connect companion setup note: $e');
      }

      // Re-apply persisted band settings. They are only sent when toggled, so
      // after a re-pair or band reset the band silently reverts to defaults
      // while the UI keeps showing the saved values.
      await _reapplyBandSettings();

      _reconnectAttempts = 0;
      await _linkService(start: true, text: 'Connected to ${band.name}');
      _startAutoSync();
      _startKeepalive();
      notifyListeners();

      await syncNow();
    } on StaleAuthKeyException catch (e) {
      logger.logInfo('$e');
      if (!allowFreshRetry) {
        stage = HandshakeStage.failed;
        errorMessage = 'Connection/handshake failed: $e';
        notifyListeners();
        return;
      }
      // Start a brand-new session so the fresh-bind PIN request is the first
      // HiChain step. The band stays silent if resume auth failed first.
      await disconnect(manual: false);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _connecting = false;
      await connectToBand(band, allowFreshRetry: false);
    } catch (e) {
      stage = HandshakeStage.failed;
      errorMessage = 'Connection/handshake failed: $e';
      logger.logInfo(errorMessage!);
      notifyListeners();
      _startAutoSync();
      _scheduleReconnect();
    }
    } finally {
      _connecting = false;
    }
  }

  void _startKeepalive() {
    _keepaliveTimer?.cancel();
    _keepaliveTimer = Timer.periodic(const Duration(minutes: 3), (_) async {
      if (stage != HandshakeStage.connected ||
          isSyncing ||
          isLoadingWorkouts ||
          isLoadingWatchfaces ||
          _connecting) {
        return;
      }
      final t = _transport;
      if (t is RfcommHuaweiTransport &&
          DateTime.now().difference(t.lastRxAt).inSeconds < 120) {
        return; // Active traffic recently observed; no need to wake radio.
      }
      final client = _syncClient;
      if (client == null) return;
      try {
        final lvl = await client.fetchBattery();
        if (lvl != batteryLevel) {
          batteryLevel = lvl;
          notifyListeners();
        }
      } catch (e) {
        logger.logInfo('RFCOMM keepalive failed ($e) — reconnecting');
        _keepaliveTimer?.cancel();
        _keepaliveTimer = null;
        stage = HandshakeStage.disconnected;
        _syncClient = null;
        notifyListeners();
        _scheduleReconnect();
      }
    });
  }

  void _scheduleReconnect() {
    if (headless || _manualDisconnect || pairedMac == null) return;
    if (_reconnectTimer?.isActive ?? false) return;
    const delays = [1, 3, 6, 15, 30];
    final sec = _reconnectAttempts >= 10
        ? 120
        : delays[_reconnectAttempts.clamp(0, delays.length - 1)];
    _reconnectAttempts++;
    logger.logInfo('Scheduling RFCOMM reconnect in ${sec}s (attempt $_reconnectAttempts)');
    _reconnectTimer = Timer(Duration(seconds: sec), () async {
      if (_manualDisconnect ||
          stage == HandshakeStage.connected ||
          _connecting ||
          pairedMac == null) {
        return;
      }
      try {
        final btOn =
            await _methodChannel.invokeMethod<bool>('isBluetoothEnabled') ??
                true;
        if (!btOn) {
          _scheduleReconnect();
          return;
        }
      } catch (_) {}
      await _autoConnectAndSync();
    });
  }

  /// Push every persisted device setting to the band after a (re)connect.
  Future<void> _reapplyBandSettings() async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    var applied = 0;
    Future<void> push(String label, Future<void> Function() fn) async {
      try {
        await fn();
        applied++;
      } catch (e) {
        logger.logInfo('Re-apply $label failed: $e');
      }
    }

    await push('stand reminder', () async {
      await t.sendFrames(
          ActivityReminderPacket.encodeRequest(pr, enabled: standReminder));
    });
    await push('raise to wake', () async {
      await t.sendFrames(RaiseToWakePacket.encodeRequest(pr, raiseToWake));
    });
    await push('DND', () async {
      await t.sendFrames(DndPacket.encodeSet(pr, enabled: dndEnabled));
    });
    await push('24h format', () async {
      await t.sendFrames(DateFormatPacket.encodeRequest(pr, use24h: use24h));
    });
    await push('TruSleep', () => setHealthToggle(
        HealthTogglePacket.trueSleepCmdId, trueSleep));
    await push('continuous HR', () => setHealthToggle(
        HealthTogglePacket.continuousHrCmdId, continuousHr));
    await push('auto SpO2', () => setHealthToggle(
        HealthTogglePacket.autoSpo2CmdId, autoSpo2));
    await push('high HR alert', () => setHealthToggle(
        HealthTogglePacket.highHrAlertCmdId, highHrAlert,
        threshold: highHrThreshold));
    await push('low HR alert', () => setHealthToggle(
        HealthTogglePacket.lowHrAlertCmdId, lowHrAlert,
        threshold: lowHrThreshold));
    await push('low SpO2 alert', () => setHealthToggle(
        HealthTogglePacket.lowSpo2AlertCmdId, lowSpo2Alert,
        threshold: lowSpo2Threshold));
    await push('HR zones', pushHrZones);
    logger.logInfo('Re-applied $applied saved band setting(s)');
  }

  Future<void> reconnectSaved() async {
    if (pairedMac == null) return;
    final ok = await ensureBlePermissions();
    if (!ok) {
      errorMessage = 'Bluetooth permissions denied';
      notifyListeners();
      return;
    }
    final dev = BluetoothDevice.fromId(pairedMac!);
    await connectToBand(ScannedBand(
      device: dev,
      name: pairedName ?? pairedMac!,
      mac: pairedMac!,
      rssi: 0,
    ));
  }

  static const _linkChannel = MethodChannel('com.huaband.app/rfcomm');

  Future<void> _linkService({required bool start, String text = ''}) async {
    try {
      await _linkChannel.invokeMethod(
        start ? 'startLinkService' : 'stopLinkService',
        start ? {'text': text} : null,
      );
    } catch (_) {
      // Foreground service is best-effort; never block the link on it.
    }
  }

  Future<void> syncNow() async {
    final client = _syncClient;
    if (client == null || isSyncing) return;
    // Debounce: repeated taps / reconnect races must not shrink the query window.
    final now = DateTime.now();
    if (_lastSyncAt != null && now.difference(_lastSyncAt!).inSeconds < 10) return;
    isSyncing = true;
    _lastSyncAt = now;
    errorMessage = null;
    notifyListeners();
    try {
      final nowSec = now.millisecondsSinceEpoch ~/ 1000;
      await client.syncClock();
      batteryLevel = await client.fetchBattery();
      todayTotals = await client.fetchTodayTotals();

      // Use local cache + prefs for `since` so we never block the RFCOMM link
      // on an HTTP round-trip before pulling band data.
      final lastSync = await sessionStore.loadLastSyncEpoch();
      var newest = lastSync;
      try {
        final cached = await WeekCache.instance.samples(limit: 1);
        if (cached.isNotEmpty && cached.first.timestampSec > newest) {
          newest = cached.first.timestampSec;
        }
      } catch (_) {}
      // 10-minute overlap so samples written between syncs are never skipped.
      final since = newest > 0 ? newest - 600 : nowSec - 86400;
      final fetchedSteps = await client.fetchActivityData(since);
      final fetchedSleep = await client.fetchSleepData(since);
      stepSamples = fetchedSteps;
      sleepFrames = fetchedSleep;

      await sessionStore.saveLastSyncEpoch(nowSec);
      logger.logInfo(
        'Sync complete: bat=$batteryLevel%, totals=${todayTotals?.totalSteps} steps, '
        'samples=${stepSamples.length}, sleep=${sleepFrames.length}, '
        'window=${nowSec - since}s (since $since)',
      );

      // Pull workouts & GPS tracks while the RFCOMM link is still hot.
      final seenBefore = workoutSummaries.map((w) => w.number).toSet();
      await loadWorkouts(days: 30);
      final freshNumbers =
          workoutSummaries.map((w) => w.number).where((n) => !seenBefore.contains(n)).toList();
      for (final ref in workoutRefs) {
        if (ref.hasTrack && !workoutTracks.containsKey(ref.number)) {
          await fetchWorkoutTrack(ref);
        }
      }
      if (freshNumbers.isNotEmpty) {
        newWorkoutNotice =
            '${freshNumbers.length} new workout${freshNumbers.length == 1 ? '' : 's'} synced';
        logger.logInfo(newWorkoutNotice!);
        notifyListeners();
        // Re-upload now that the tracks are attached, so hua-node/Strava see them.
        try {
          await api?.uploadWorkouts(
            pairedMac ?? 'unknown',
            workoutSummaries,
            tracks: workoutTracks,
          );
        } catch (_) {}
      }

      // Stage freshness, not emptiness: stages restored from hua-node made this
      // list non-empty forever, so the band was never asked again after the
      // first download (2026-12-06 stayed the newest for four days).
      final newestStage =
          newestStageSecOf(decodedSleepStages.map((s) => s.timestampSec));
      // Retry at most every 30 minutes: when the band has no TruSleep data yet
      // (not worn, not synced to the watch) the download answers with an error,
      // and paying for that on every 2-minute sync helps nobody.
      final retryDue = _lastStageFetchAt == null ||
          DateTime.now().difference(_lastStageFetchAt!) >
              const Duration(minutes: 30);
      if (needsSleepStageFetch(newestStage, nowSec) && retryDue) {
        _lastStageFetchAt = DateTime.now();
        await downloadSequenceFile('sequence_data', days: 3);
      }
      // Pull overnight RRI/SQI (0x10) when present -> SQI + 20% ectopic filter -> Plews HRV.
      try {
        final rriFile = await downloadSequenceFile(
          'rrisqi_data.bin',
          days: 1,
        );
        if (rriFile != null && rriFile.records.isNotEmpty) {
          final beats = [
            for (final r in rriFile.records)
              ...decodeRriSqiEntries(r.details, startTimeSec: r.startTime),
          ];
          final hrv = computeRmssdFromRri(beats);
          if (hrv != null) {
            logger.logInfo(
                'HRV (RRI/SQI): rMSSD=${hrv.rmssdMs}ms ln=${hrv.lnRmssd} (${hrv.validBeats} beats)');
            await api?.uploadHrv(
              pairedMac ?? 'default',
              ts: nowSec,
              rmssdMs: hrv.rmssdMs,
              lnRmssd: hrv.lnRmssd,
              validBeats: hrv.validBeats,
              avgSqi: hrv.avgSqi,
            );
          }
        }
      } catch (_) {}

      // Persist locally first (instant), then push to hua-node.
      try {
        await WeekCache.instance.putSamples(fetchedSteps);
        await WeekCache.instance.putSleep(fetchedSleep);
        if (todayTotals != null) {
          final day = '${now.year.toString().padLeft(4, '0')}-'
              '${now.month.toString().padLeft(2, '0')}-'
              '${now.day.toString().padLeft(2, '0')}';
          await WeekCache.instance.putTotals(day, todayTotals!.totalSteps,
              todayTotals!.totalCalories, todayTotals!.totalDistance);
        }
      } catch (e) {
        logger.logInfo('Cache write failed: $e');
      }

      final a = api;
      if (a != null) {
        final mac = pairedMac ?? 'unknown';
        final okSteps = await a.uploadSamples(mac, fetchedSteps);
        final okSleep = await a.uploadSleep(mac, fetchedSleep);
        if (todayTotals != null) {
          final day = '${now.year.toString().padLeft(4, '0')}-'
              '${now.month.toString().padLeft(2, '0')}-'
              '${now.day.toString().padLeft(2, '0')}';
          await a.uploadTotals(mac,
              day: day,
              steps: todayTotals!.totalSteps,
              calories: todayTotals!.totalCalories,
              distance: todayTotals!.totalDistance);
        }
        await a.uploadWorkouts(mac, workoutSummaries, tracks: workoutTracks);
        logger.logInfo('Uploaded to hua-node: steps=${okSteps ? 'ok' : 'FAIL'} '
            'sleep=${okSleep ? 'ok' : 'FAIL'} '
            'workouts=${workoutSummaries.length}');
        await _drainServerQueue(a, mac);
        await refreshFromServer();
      } else {
        logger.logInfo('No server URL set — data kept in session only');
      }
      await syncWeatherAuto();
    } catch (e) {
      errorMessage = 'Sync error: $e';
      logger.logInfo(errorMessage!);
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }


  Future<({double lat, double lon})?> refreshLocation() async {
    try {
      final raw = await _methodChannel.invokeMethod<Map>('getLocation');
      if (raw == null) return lastLocation;
      final lat = (raw['lat'] as num).toDouble();
      final lon = (raw['lon'] as num).toDouble();
      lastLocation = (lat: lat, lon: lon);
      logger.logInfo(
          'Location: ${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}');
      final t = _transport;
      final pr = _params;
      if (t != null && pr != null && stage == HandshakeStage.connected) {
        await t.sendFrames(CurrentGpsPacket.encodeRequest(
          pr,
          timestampSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          lat: lat,
          lon: lon,
        ));
      }
      notifyListeners();
      return lastLocation;
    } catch (_) {
      return lastLocation;
    }
  }

  /// Auto-refreshes phone location + weather (every 30 min or on demand).
  Future<void> syncWeatherAuto({bool force = false}) async {
    if (stage != HandshakeStage.connected) return;
    final now = DateTime.now();
    if (!force &&
        _lastWeatherPushAt != null &&
        now.difference(_lastWeatherPushAt!).inMinutes < 30) {
      return;
    }
    final loc = await refreshLocation();
    final lat = loc?.lat ?? 3.139;
    final lon = loc?.lon ?? 101.6869;

    try {
      if (weatherProvider == 'datagovmy') {
        final f = await DataGovMyWeather().forecast();
        if (f != null && f.ok) {
          final today = f.days.first;
          await sendWeather(
            icon: today.icon,
            currentTemp: f.todayMid ?? 30,
            lowTemp: f.todayMin ?? 26,
            highTemp: f.todayMax ?? 32,
            location: f.location.isEmpty ? 'Kuala Lumpur' : f.location,
            hourly: [
              for (final h in f.hourlySlots())
                WeatherTimeData(h.ts, h.icon, h.temp),
            ],
            daily: [
              for (final d in f.days)
                WeatherDayData(
                  timestampSec: d.epochSec ?? 0,
                  icon: d.icon,
                  highTemperature: d.maxTemp ?? 32,
                  lowTemperature: d.minTemp ?? 26,
                ),
            ],
          );
          _lastWeatherPushAt = now;
        }
      } else if (weatherProvider == 'metmalaysia' &&
          metToken.trim().isNotEmpty) {
        final f = await MetMalaysiaWeather(token: metToken)
            .forecast(locationName: 'Kuala Lumpur');
        if (f != null && f.ok) {
          await sendWeather(
            icon: f.icon,
            currentTemp: 30,
            lowTemp: 25,
            highTemp: 33,
            location: f.location.isEmpty ? 'Kuala Lumpur' : f.location,
          );
          _lastWeatherPushAt = now;
        }
      } else {
        final w = await WeatherApi().current(lat, lon);
        if (w != null) {
          await sendWeather(
            icon: WeatherIcon.fromWmo(w.code),
            currentTemp: w.temperature,
            lowTemp: w.lowTemp,
            highTemp: w.highTemp,
            location: loc != null
                ? '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}'
                : 'Kuala Lumpur',
            humidity: w.humidity,
            uvIndex: w.uvIndex,
            feelLike: w.feelLike,
            windSpeed: w.windSpeed,
            windDirectionDeg: w.windDirection,
            hourly: [
              for (final h in w.hourly)
                WeatherTimeData(h.ts, WeatherIcon.fromWmo(h.code), h.temp),
            ],
            daily: [
              for (final d in w.daily)
                WeatherDayData(
                  timestampSec: d.ts,
                  icon: WeatherIcon.fromWmo(d.code),
                  highTemperature: d.high,
                  lowTemperature: d.low,
                  sunrise: d.sunrise,
                  sunset: d.sunset,
                ),
            ],
          );
          _lastWeatherPushAt = now;
        }
      }
    } catch (e) {
      logger.logInfo('Auto weather failed: $e');
    }
  }

  // ---------------------------------------------------------------- F5 alarms
  Future<void> requestAlarms() async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(AlarmsListPacket.encodeRequest(pr,
        commandId: AlarmsListPacket.eventCmdId));
    await t.sendFrames(AlarmsListPacket.encodeRequest(pr,
        commandId: AlarmsListPacket.smartCmdId));
  }

  Future<void> saveAlarms(List<EventAlarm> next) async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    final capped = next.take(5).toList();
    for (var i = 0; i < capped.length; i++) {
      capped[i].index = i + 1;
    }
    await t.sendFrames(EventAlarmsPacket.encodeRequest(pr, capped));
    alarms = capped;
    logger.logInfo('Saved ${capped.length} alarm(s)');
    notifyListeners();
  }

  Future<void> saveSmartAlarm(SmartAlarm a) async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(SmartAlarmPacket.encodeRequest(pr, a));
    smartAlarm = a;
    notifyListeners();
  }

  Future<void> _saveBandSettings() => sessionStore.saveBandSettings({
        'trueSleep': trueSleep,
        'continuousHr': continuousHr,
        'autoSpo2': autoSpo2,
        'highHrAlert': highHrAlert,
        'lowHrAlert': lowHrAlert,
        'lowSpo2Alert': lowSpo2Alert,
        'highHr': highHrThreshold,
        'lowHr': lowHrThreshold,
        'lowSpo2': lowSpo2Threshold,
        'raiseToWake': raiseToWake,
        'dndEnabled': dndEnabled,
        'use24h': use24h,
        'standReminder': standReminder,
      });

  // ------------------------------------------------------- F5 health settings
  Future<void> setHealthToggle(int cmdId, bool enabled, {int? threshold}) async {
    if (cmdId == HealthTogglePacket.trueSleepCmdId) trueSleep = enabled;
    if (cmdId == HealthTogglePacket.continuousHrCmdId) continuousHr = enabled;
    if (cmdId == HealthTogglePacket.autoSpo2CmdId) autoSpo2 = enabled;
    if (cmdId == HealthTogglePacket.highHrAlertCmdId) {
      highHrAlert = enabled;
      if (threshold != null) highHrThreshold = threshold;
    }
    if (cmdId == HealthTogglePacket.lowHrAlertCmdId) {
      lowHrAlert = enabled;
      if (threshold != null) lowHrThreshold = threshold;
    }
    if (cmdId == HealthTogglePacket.lowSpo2AlertCmdId) {
      lowSpo2Alert = enabled;
      if (threshold != null) lowSpo2Threshold = threshold;
    }
    await _saveBandSettings();
    notifyListeners();

    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(HealthTogglePacket.encodeRequest(pr,
        commandId: cmdId, enabled: enabled, threshold: threshold));
    logger.logInfo('Setting 07/${cmdId.toRadixString(16)} -> '
        '${enabled ? 'on' : 'off'}${threshold != null ? ' ($threshold)' : ''}');
  }

  Future<void> setRaiseToWake(bool enabled) async {
    raiseToWake = enabled;
    await _saveBandSettings();
    notifyListeners();
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(RaiseToWakePacket.encodeRequest(pr, enabled));
    logger.logInfo('Raise-to-wake -> ${enabled ? 'on' : 'off'}');
  }

  Future<void> setDnd(bool enabled) async {
    dndEnabled = enabled;
    await _saveBandSettings();
    notifyListeners();
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(DndPacket.encodeSet(pr, enabled: enabled));
    logger.logInfo('DND -> ${enabled ? 'on' : 'off'}');
  }

  Future<void> setUse24h(bool enabled) async {
    use24h = enabled;
    await _saveBandSettings();
    notifyListeners();
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(DateFormatPacket.encodeRequest(pr, use24h: enabled));
    logger.logInfo('24h format -> ${enabled ? '24h' : '12h'}');
  }

  Future<void> setStandReminder(bool enabled) async {
    standReminder = enabled;
    await _saveBandSettings();
    notifyListeners();
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(
        ActivityReminderPacket.encodeRequest(pr, enabled: enabled));
    logger.logInfo('Stand reminder -> ${enabled ? 'on' : 'off'}');
  }

  Future<void> setHrZones(List<int> zones) async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    final rhr = (healthAnalytics?.physiology['rhr'] as num?)?.round() ??
        (healthAnalytics?.baselines['rhr7d'] as num?)?.round() ??
        57;
    await t.sendFrames(HeartRateZoneConfigPacket.encodeRequest(
      pr,
      zones6: zones,
      restingHr: rhr,
      method: 1, // HRR / Karvonen
    ));
    logger.logInfo('HR zones -> band (07/21): $zones (rhr=$rhr)');
  }

  /// Pushes the 6 running pace zone boundaries (seconds/km, descending slowest
  /// -> fastest) to the band via `07/28` (`RunPaceConfigPacket`), derived from
  /// the server's VDOT / heat-adjusted pace zones.
  Future<void> pushRunPaceZones() async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    final z = heatPaces?.zones;
    if (z == null || z.isEmpty) return;
    final e = z['E']?.adjustedSecPerKm;
    final m = z['M']?.adjustedSecPerKm;
    final th = z['T']?.adjustedSecPerKm;
    final iv = z['I']?.adjustedSecPerKm;
    final r = z['R']?.adjustedSecPerKm;
    if (e == null || e.length < 2 || m == null || th == null || iv == null) {
      return;
    }
    // 6 descending pace bounds (s/km): Easy-slow, Easy-fast, Marathon,
    // Threshold, Interval, Repetition (fastest).
    final paces = <int>[
      e[1],
      e[0],
      m.first,
      th.first,
      iv.first,
      (r != null && r.isNotEmpty) ? r.first : (iv.first - 25).clamp(180, 900),
    ];
    await t.sendFrames(RunPaceConfigPacket.encodeRequest(pr, paces));
    logger.logInfo('Run pace zones -> band (07/28): $paces s/km');
  }

  // ------------------------------------------------- F2 sequence data (2C)
  /// Downloads one sequence stream using the real `0x2C` FileDownloadService2C
  /// protocol (top-level TLVs + streaming `2C/05` bursts).
  Future<SequenceFile?> downloadSequenceFile(
    String fileName, {
    int days = 7,
  }) async {
    final d = _dispatcher;
    if (d == null) return null;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final start = now - days * 86400;

    var wireName = fileName;
    var fileType = FileType2C.sequenceData;
    int? dictId;
    if (fileName == 'sequence_data' || fileName == 'hw.sleep') {
      wireName = 'sequence_data';
      fileType = FileType2C.sequenceData;
      dictId = DictType2C.sleepDetails;
    } else if (fileName == 'sleep_state.bin') {
      fileType = FileType2C.sleepState;
    } else if (fileName == 'sleep_data.bin') {
      fileType = FileType2C.sleepData;
    } else if (fileName == 'rrisqi_data.bin' ||
        fileName == 'hw.stress' ||
        fileName == 'hw.heart_rate_variability') {
      wireName = 'rrisqi_data.bin';
      fileType = FileType2C.rri;
    } else if (fileName == 'hw.heart_rate' || fileName == 'hw.spo2') {
      wireName = 'sequence_data';
      fileType = FileType2C.sequenceData;
      dictId = DictType2C.sleepDetails;
    }

    try {
      final bytes = await FileDownloadClient(d, log: logger.logInfo).download(
        fileName: wireName,
        fileType: fileType,
        startEpochSec: start,
        endEpochSec: now,
        dictId: dictId,
      );
      if (bytes == null || bytes.isEmpty) return null;

      if (fileType == FileType2C.rri) {
        decodedStress = decodeStressEntries(bytes);
        logger.logInfo('  stress/rri: ${decodedStress.length} entries');
        notifyListeners();
        return null;
      }

      final file = parseSequenceFile(bytes);
      if (file == null) {
        logger.logInfo('2C $wireName container parse failed (${bytes.length} B)');
        return null;
      }
      logger.logInfo('2C $wireName -> ${file.records.length} record(s), '
          'type=0x${file.fileType.toRadixString(16)}');

      if (wireName.contains('sleep') || dictId == DictType2C.sleepDetails) {
        final fresh = [
          for (final r in file.records)
            ...decodeSleepStages(r.details, r.startTime),
        ];
        _mergeSleepStages(fresh);
        logger.logInfo('  sleep: ${fresh.length} fresh / ${decodedSleepStages.length} total stage min '
            '(${fresh.where((s) => s.isDeep).length} deep, '
            '${fresh.where((s) => s.isRem).length} rem)');
        await api?.uploadSleepStages(pairedMac ?? 'unknown', fresh);
      } else {
        decodedSamples = [
          for (final r in file.records) ...decodePerSecondSamples(r.details),
        ];
        logger.logInfo(
            '  samples: ${decodedSamples.where((s) => s != null).length} readings');
      }

      lastSequenceFile = file;
      lastSequenceName = fileName;
      notifyListeners();
      return file;
    } catch (e) {
      logger.logInfo('2C $fileName download failed: $e');
      return null;
    }
  }

  // -------------------------------------------------------- F8 watchfaces
  Future<void> loadWatchfaces() async {
    final d = _dispatcher;
    if (d == null) return;
    isLoadingWatchfaces = true;
    notifyListeners();
    try {
      try {
        final p = await d.sendAndWait(
          WatchfaceService.id,
          WatchfaceParamsPacket.cmdId,
          WatchfaceParamsPacket.encodeRequest(d.params),
        );
        if (p.tlv != null) watchfaceParams = WatchfaceDeviceParams.parse(p.tlv!);
      } catch (e) {
        logger.logInfo('Watchface params failed: $e');
      }
      final pkt = await d.sendAndWait(
        WatchfaceService.id,
        WatchfaceListPacket.cmdId,
        WatchfaceListPacket.encodeRequest(d.params),
      );
      watchfaces = WatchfaceListPacket.parse(pkt.tlv!);
      logger.logInfo('Watchfaces: ${watchfaces.length} '
          '(${watchfaces.where((w) => w.isCurrent).length} active)');
      try {
        final names = await d.sendAndWait(
          WatchfaceService.id,
          WatchfaceNamesPacket.cmdId,
          WatchfaceNamesPacket.encodeRequest(
              d.params, watchfaces.map((w) => w.fileName).toList()),
        );
        if (names.tlv != null) watchfaceNames = WatchfaceNamesPacket.parse(names.tlv!);
      } catch (_) {}
    } catch (e) {
      logger.logInfo('Watchface list failed: $e');
    } finally {
      isLoadingWatchfaces = false;
      notifyListeners();
    }
  }

  Future<void> activateWatchface(InstalledWatchface w) async {
    final d = _dispatcher;
    if (d == null) return;
    await d.sendAndWait(
      WatchfaceService.id,
      WatchfaceOperationPacket.cmdId,
      WatchfaceOperationPacket.encodeRequest(
        d.params,
        fileName: w.fileName,
        version: w.version,
        operation: WatchfaceOperationPacket.opActivate,
      ),
    );
    logger.logInfo('Activated watchface ${w.fileName} (${w.version})');
    await loadWatchfaces();
  }

  Future<void> deleteWatchface(InstalledWatchface w) async {
    final d = _dispatcher;
    if (d == null) return;
    await d.sendAndWait(
      WatchfaceService.id,
      WatchfaceOperationPacket.cmdId,
      WatchfaceOperationPacket.encodeRequest(
        d.params,
        fileName: w.fileName,
        version: w.version,
        operation: WatchfaceOperationPacket.opDelete,
      ),
    );
    logger.logInfo('Deleted watchface ${w.fileName} (${w.version})');
    await loadWatchfaces();
  }

  Future<bool> uploadWatchface(String fileName, Uint8List bytes) async {
    final d = _dispatcher;
    if (d == null) return false;
    watchfaceUploadProgress = 0;
    notifyListeners();
    try {
      final uploader = WatchfaceUploader(d, log: logger.logInfo);
      final ok = await uploader.upload(
        fileName: fileName,
        bytes: bytes,
        watchfaceName: fileName.replaceAll(RegExp(r'\.hwt$'), ''),
        version: '2.9.0',
        onProgress: (sent, total) {
          watchfaceUploadProgress = total > 0 ? sent / total : 0;
          notifyListeners();
        },
      );
      if (ok) await loadWatchfaces();
      return ok;
    } finally {
      watchfaceUploadProgress = null;
      notifyListeners();
    }
  }

  Future<List<String>> listServerWatchfaces() async {
    final a = api;
    if (a == null) return const [];
    return a.listServerWatchfaces();
  }

  /// Install a `.hwt` already sitting in the server library.
  Future<bool> installWatchfaceFromServer(String fileName) async {
    final a = api;
    if (a == null) return false;
    final bytes = await a.fetchWatchfaceBytes(fileName);
    if (bytes == null || bytes.isEmpty) return false;
    return uploadWatchface(fileName, bytes);
  }

  Future<bool> createAndInstallCustomWatchface({
    required String name,
    required String bgColor,
    required String accentColor,
  }) async {
    final a = api;
    if (a == null) {
      logger.logInfo('Custom watchface requires hua-node server URL');
      return false;
    }
    final hrVals = stepSamples
        .map((s) => s.heartRate)
        .whereType<int>()
        .where((h) => h >= 35 && h <= 220)
        .toList();
    final avgHr = hrVals.isNotEmpty
        ? (hrVals.reduce((a, b) => a + b) / hrVals.length).round()
        : (healthAnalytics?.baselines['rhr_avg'] as num?)?.round();
    final bytes = await a.createAndFetchWatchface(
      name: name,
      bgColor: bgColor,
      accentColor: accentColor,
      style: bgColor == '#0B0F13' ? 'chalkboard' : 'coastal',
      readiness: healthAnalytics?.readinessScore,
      readinessLabel: healthAnalytics?.readinessLabel,
      avgHr: avgHr,
      ctl: pmcSnapshot?.runCtl,
      tsb: pmcSnapshot?.runTsb,
    );
    if (bytes == null || bytes.isEmpty) return false;
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return uploadWatchface('$safe.hwt', bytes);
  }

  // ------------------------------------------------------------ F3 workouts
  String? newWorkoutNotice;

  Future<void> loadWorkouts({int days = 30}) async {
    final d = _dispatcher;
    if (d == null) return;
    isLoadingWorkouts = true;
    notifyListeners();
    try {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final start = now - days * 86400;
      final countPkt = await d.sendAndWait(
        WorkoutService.id,
        WorkoutCountPacket.cmdId,
        WorkoutCountPacket.encodeRequest(d.params,
            startEpochSec: start, endEpochSec: now),
      );
      final tlv17 = countPkt.tlv!;
      logger.logInfo('17/07 raw tags=' +
          tlv17.entries
              .map((e) => '${e.tag.toRadixString(16)}(${e.value.length})')
              .join(','));
      final parsed = WorkoutCountPacket.parse(tlv17);
      workoutRefs = parsed.refs
          .where((r) => !hiddenWorkouts.contains(r.number))
          .toList();
      logger.logInfo('Workouts in last ${days}d: ${parsed.count}');

      final out = <WorkoutSummary>[];
      for (final ref in workoutRefs) {
        try {
          final pkt = await d.sendAndWait(
            WorkoutService.id,
            WorkoutTotalsPacket.cmdId,
            WorkoutTotalsPacket.encodeRequest(d.params,
                workoutNumber: ref.number),
          );
          out.add(WorkoutSummary.parse(pkt.tlv!));
        } catch (e) {
          logger.logInfo('Workout ${ref.number} failed: $e');
        }
      }
      workoutSummaries = out.reversed.toList();
      logger.logInfo('Loaded ${out.length} workout summaries');
      await api?.uploadWorkouts(
        pairedMac ?? 'unknown',
        workoutSummaries,
        tracks: workoutTracks,
      );

      // Pull GPS for runs the server has no track for yet. Without this the
      // uploaded summary carries trackLen 0, the server skips it, and nothing
      // ever becomes a .fit. Capped so a first sync cannot stall the band link.
      await _autoFetchNewTracks(now);
    } catch (e) {
      logger.logInfo('Workout load failed: $e');
    } finally {
      isLoadingWorkouts = false;
      notifyListeners();
      // Band sync is the natural moment to refresh Health Connect: the Dec 8
      // style backfill is the same call, no second code path.
      if (systemHealthSync && workoutSummaries.isNotEmpty) {
        syncToSystemHealth();
      }
    }
  }

  /// Fetches GPS tracks for the newest runs that still have none, so the
  /// server can build a .fit for them unattended. At most [_autoTrackMax] per
  /// sync, and only runs from the last [_autoTrackDays] days.
  static const _autoTrackMax = 3;
  static const _autoTrackDays = 14;

  Future<void> _autoFetchNewTracks(int nowSec) async {
    var fetched = 0;
    for (final ref in workoutRefs) {
      if (fetched >= _autoTrackMax) break;
      if (!ref.hasTrack) continue;
      if (workoutTracks[ref.number]?.isNotEmpty ?? false) continue;
      final match = workoutSummaries.where((w) => w.number == ref.number);
      if (match.isEmpty) continue;
      if (nowSec - match.first.startTime > _autoTrackDays * 86400) continue;
      final pts = await fetchWorkoutTrack(ref);
      if (pts.isNotEmpty) {
        fetched++;
        logger.logInfo('Auto-track ${ref.number}: ${pts.length} pts');
      }
    }
    if (fetched > 0) notifyListeners();
  }

  /// One-shot forensic dump of everything the band exposes for workouts.
  Future<void> dumpWorkoutData() async {
    final d = _dispatcher;
    if (d == null) {
      logger.logInfo('DUMP: no transport');
      return;
    }
    logger.logInfo('DUMP: ==== workout forensic dump ====');
    for (final ref in workoutRefs.take(3)) {
      logger.logInfo('DUMP: workout ${ref.number} dataCount=${ref.dataCount} '
          'paceCount=${ref.paceCount} traj=${ref.trajectoriesData}');
      try {
        final sum = await d.sendAndWait(
          WorkoutService.id,
          WorkoutTotalsPacket.cmdId,
          WorkoutTotalsPacket.encodeRequest(d.params, workoutNumber: ref.number),
        );
        final tlv = sum.tlv!;
        logger.logInfo(
            'DUMP: 17/08 tags=${tlv.entries.map((e) => e.tag.toRadixString(16)).join(",")}');
        logger.logInfo('DUMP: 17/08 hex=${_hexBytes(tlv.serialize(), 400)}');
      } catch (e) {
        logger.logInfo('DUMP: 17/08 failed $e');
      }
      // 17/0C pace splits: undocumented blob, dump it raw so the field map
      // comes from the wire instead of a guess.
      for (var pg = 0; pg < 2; pg++) {
        try {
          final pkt = await d.sendAndWait(
            WorkoutService.id,
            WorkoutPacePacket.cmdId,
            WorkoutPacePacket.encodeRequest(d.params,
                workoutNumber: ref.number, page: pg),
          );
          final pace = WorkoutPacePacket.parse(pkt.tlv!);
          final raw = pace.raw;
          if (raw == null) {
            logger.logInfo('DUMP: 17/0C page $pg no blob');
            continue;
          }
          logger.logInfo('DUMP: 17/0C page $pg bytes=${raw.length}');
          for (var o = 0; o < raw.length && o < 1024; o += 256) {
            final end = (o + 256 < raw.length) ? o + 256 : raw.length;
            logger.logInfo(
                'DUMP: 17/0C p$pg[$o]=${_hexBytes(raw.sublist(o, end), 256)}');
          }
        } catch (e) {
          logger.logInfo('DUMP: 17/0C page $pg failed $e');
        }
      }
      final pages = ref.dataCount > 0 ? ref.dataCount : 1;
      for (var n = 1; n <= pages && n <= 3; n++) {
        try {
          final pkt = await d.sendAndWait(
            WorkoutService.id,
            WorkoutDataPacket.cmdId,
            WorkoutDataPacket.encodeRequest(d.params,
                workoutNumber: ref.number, dataNumber: n),
          );
          final page = parseWorkoutSeries(pkt.tlv!);
          if (page == null) {
            logger.logInfo('DUMP: 17/0A page $n unparsable');
            continue;
          }
          final s = page.samples;
          int nz(List<int?> v) => v.where((x) => x != null && x > 0).length;
          logger.logInfo('DUMP: 17/0A page $n interval=${page.intervalSec}s '
              'records=${s.length} bitmap=0x${page.bitmap.toRadixString(16)} '
              'innerBitmap=0x${page.innerBitmap.toRadixString(16)}');
          final speeds = [
            for (final x in s)
              if (x.speedCmS != null && x.speedCmS! > 0) x.speedCmS!
          ];
          logger.logInfo('DUMP:   hr ${nz([for (final x in s) x.heartRate])} · '
              'speed ${speeds.length}'
              '${speeds.isEmpty ? '' : ' (min ${speeds.reduce((a, b) => a < b ? a : b)} max ${speeds.reduce((a, b) => a > b ? a : b)})'}'
              ' · stepRate ${nz([for (final x in s) x.stepRate])} · '
              'alt ${nz([for (final x in s) x.altitudeM])}');

          logger.logInfo(
              'DUMP:   cadence ${nz([for (final x in s) x.cadenceSpm])} · '
              'stride ${nz([for (final x in s) x.stepLengthMm])} · '
              'gct ${nz([for (final x in s) x.groundContactMs])} · '
              'vosc ${nz([for (final x in s) x.verticalOscillation])}');
        } catch (e) {
          logger.logInfo('DUMP: 17/0A page $n failed $e');
        }
      }
      try {
        final pdr = await FileDownloadClient(d, log: logger.logInfo).download(
          fileName: '${ref.number}_pdr.bin',
          fileType: FileType2C.pdr,
          startEpochSec: 0,
          endEpochSec: 0,
        );
        logger.logInfo('DUMP: 2C pdr bytes=${pdr?.length ?? 0}');
        const chunk = 512;
        final blob = pdr ?? Uint8List(0);
        final total = blob.length < 8192 ? blob.length : 8192;
        for (var o = 0; o < total; o += chunk) {
          final end = (o + chunk) < total ? o + chunk : total;
          logger.logInfo('DUMP: pdr[$o]=${_hexBytes(blob.sublist(o, end), chunk)}');
        }
      } catch (e) {
        logger.logInfo('DUMP: pdr failed $e');
      }
    }
    logger.logInfo('DUMP: ==== end ====');
  }

  static String _hexBytes(List<int> b, int max) {
    final take = b.length > max ? b.sublist(0, max) : b;
    return take.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }


  Future<bool> syncStrava() async {
    final a = api;
    if (a == null || stravaSyncing) return false;
    stravaSyncing = true;
    notifyListeners();
    try {
      final ok = await a.triggerStravaSync();
      final st = await a.stravaStats();
      if (st != null) stravaStats = st;
      final acts = await a.stravaActivities(limit: 100);
      if (acts.isNotEmpty) stravaActivities = acts;
      if (isConnected) {
        await syncProfileToBand();
      }
      return ok;
    } finally {
      stravaSyncing = false;
      notifyListeners();
    }
  }

  Future<StravaActivityDetail?> fetchStravaActivityDetail(String id) async {
    final a = api;
    if (a == null) return null;
    return a.stravaActivityDetail(id);
  }

  Future<void> loadServerWorkouts() async {
    final a = api;
    if (a == null) return;
    final list = await a.workoutList(pairedMac ?? 'default', limit: 300);
    if (list.isNotEmpty) {
      serverWorkouts = list;
      notifyListeners();
    }
  }

  Future<RunDeepDive?> fetchRunDeepDive(String id) async {
    final a = api;
    if (a == null) return null;
    return a.runAnalytics(id, device: pairedMac ?? 'default');
  }

  Future<bool> saveWorkoutAnnotation(Map<String, dynamic> payload) async {
    final a = api;
    if (a == null) return false;
    final ok = await a.annotateWorkout(payload);
    if (ok) {
      final pmc = await a.pmc(pairedMac ?? 'default', days: 90);
      if (pmc != null) pmcSnapshot = pmc;
      final sh = await a.shoes(pairedMac ?? 'default');
      if (sh.isNotEmpty) shoes = sh;
      notifyListeners();
    }
    return ok;
  }

  Future<bool> exportWorkoutFit(String canonicalId, {String? fileName}) async {
    final a = api;
    if (a == null) return false;
    final bytes = await a.fetchWorkoutFitBytes(canonicalId);
    if (bytes == null || bytes.isEmpty) return false;
    final safe = canonicalId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    try {
      await _methodChannel.invokeMethod('shareFile', {
        'bytes': bytes,
        'fileName': fileName ?? 'huaband-$safe.fit',
        'mimeType': 'application/octet-stream',
        'title': 'Export .fit (Strava / Intervals / Runalyze)',
      });
      return true;
    } catch (e) {
      logger.logInfo('Export .fit failed: $e');
      return false;
    }
  }

  /// Fetches the server-built .fit once and caches it in the app cache dir,
  /// where the Strava WebView file chooser can hand it over.
  Future<File?> prepareWorkoutFit(String canonicalId) async {
    final a = api;
    if (a == null) return null;
    final safe = canonicalId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final dir = Directory('${Directory.systemTemp.path}/huaband-fits');
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}/huaband-$safe.fit');
    if (await file.exists()) {
      final age = DateTime.now().difference(await file.lastModified());
      if (age.inMinutes < 10) return file;
    }
    final bytes = await a.fetchWorkoutFitBytes(canonicalId);
    if (bytes == null || bytes.length < 1024) return null;
    await file.writeAsBytes(bytes, flush: true);
    logger.logInfo('FIT cached: ${file.path} (${bytes.length} bytes)');
    return file;
  }

  Future<({bool ok, String message})> pushWorkoutToStrava(
      String canonicalId) async {
    final a = api;
    if (a == null) return (ok: false, message: 'No server configured');
    return a.pushWorkoutToStrava(canonicalId, device: pairedMac ?? 'default');
  }

  /// Layman wording (on) vs technical analytics terms (off).
  bool simpleMode = true;

  final HealthConnectSync _systemHealth = HealthConnectSync();
  bool systemHealthSync = false;
  String? systemHealthStatus;
  List<ExternalSession> healthConnectExternal = const [];

  static const _kHealthConnectEnabled = 'health_connect_enabled';

  Future<void> setSystemHealthSync(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kHealthConnectEnabled, enabled);
    if (enabled) {
      final ok = await _systemHealth.requestPermissions();
      systemHealthSync = ok;
      systemHealthStatus = ok
          ? 'Connected (${Platform.isIOS ? 'Apple Health' : 'Health Connect'})'
          : 'Permission not granted';
      notifyListeners();
      if (ok) await syncToSystemHealth();
      return;
    }
    systemHealthSync = false;
    systemHealthStatus = 'Off';
    notifyListeners();
  }

  Future<String> syncToSystemHealth() async {
    final res = await _systemHealth.syncNow(
      totals: todayTotals,
      samples: stepSamples,
      sleepStages: decodedSleepStages,
      workouts: workoutSummaries,
      tracks: workoutTracks,
      device: pairedMac ?? 'unknown',
    );
    healthConnectExternal = res.external;
    systemHealthStatus = res.message;
    logger.logInfo('System Health: ${res.message}');
    notifyListeners();
    return res.message;
  }

  String label(String technical, String layman) => simpleMode ? layman : technical;

  Future<void> setSimpleMode(bool value) async {
    simpleMode = value;
    await sessionStore.saveSimpleMode(value);
    notifyListeners();
  }

  double? bodyHeightCm;
  double? bodyWeightKg;

  Future<void> setBodyMetrics({
    double? heightCm,
    double? weightKg,
    String? sex,
    int? birthYear,
  }) async {
    bodyHeightCm = heightCm;
    bodyWeightKg = weightKg;
    final a = api;
    if (a == null) return;
    await a.patchProfile({
      if (heightCm != null) 'height_cm': heightCm,
      if (weightKg != null) 'weight_kg': weightKg,
      if (sex != null) 'sex': sex,
      if (birthYear != null) 'birth_year': birthYear,
    });
    final pmc = await a.pmc(pairedMac ?? 'default', days: 90);
    if (pmc != null) pmcSnapshot = pmc;
    notifyListeners();
  }

  /// Calendar day mark -> hua-node (manual ran flag + note).
  Future<bool> markCalendarDay(
    String date, {
    bool? ran,
    String? note,
  }) async {
    final a = api;
    if (a == null) return false;
    return a.markCalendarDay(pairedMac ?? 'unknown',
        date: date, ran: ran, note: note);
  }

  Future<void> setOverviewFilter({
    String? granularity,
    String? range,
    String? from,
    String? to,
  }) async {
    if (granularity != null) overviewGranularity = granularity;
    if (range != null) overviewRange = range;
    if (from != null) overviewFrom = from;
    if (to != null) overviewTo = to;
    notifyListeners();
    final a = api;
    if (a == null) return;
    final ov = await a.overview(
      pairedMac ?? 'default',
      granularity: overviewGranularity,
      range: overviewRange,
      sport: 'run',
    );
    if (ov != null) {
      overview = ov;
      notifyListeners();
    }
  }

  /// Push athlete profile (weight/sex/VO2max), HR zones (`07/21`), and running
  /// pace zones (`07/28`) to the band so Running Ability and zones stay aligned.
  Future<void> syncProfileToBand() async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;

    // 1. User profile + VO2max / Running Ability (`07/02`)
    final ath = stravaStats?.athlete;
    final wKg = ath?.weightKg?.round();
    final gender = ath?.sex.toUpperCase() == 'M'
        ? 1
        : ath?.sex.toUpperCase() == 'F'
            ? 2
            : null;
    final vo2Raw = pmcSnapshot?.vdotCurrent ??
        (healthAnalytics?.physiology['vo2Max'] as num?)?.toDouble();
    final vo2Int = (vo2Raw != null && vo2Raw > 10) ? vo2Raw.round() : null;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (wKg != null || gender != null || vo2Int != null) {
      try {
        await t.sendFrames(UserInfoPacket.encodeRequest(
          pr,
          weightKg: wKg,
          gender: gender,
          vo2Max: vo2Int,
          vo2TimeSec: vo2Int != null ? nowSec : null,
        ));
        logger.logInfo(
            'Athlete profile -> band (07/02): weight=${wKg}kg sex=${ath?.sex} vo2=$vo2Int');
      } catch (e) {
        logger.logInfo('Athlete profile push failed: $e');
      }
    }

    // 2. Align HR zones with server Karvonen zones if still on factory defaults
    final srvZones = (healthAnalytics?.physiology['karvonenZones'] as List?)
        ?.whereType<num>()
        .map((n) => n.round())
        .toList();
    if (srvZones != null && srvZones.length == 6) {
      final isDefault = hrZones.length == 6 &&
          hrZones[0] == 120 &&
          hrZones[5] == 190;
      if (isDefault) {
        await updateHrZones(srvZones);
      }
    }
    try {
      await setHrZones(hrZones);
    } catch (e) {
      logger.logInfo('HR zones push failed: $e');
    }

    // 3. Running pace zones (`07/28`) from VDOT / heat-adjusted paces
    try {
      await pushRunPaceZones();
    } catch (e) {
      logger.logInfo('Run pace zones push failed: $e');
    }
  }

  Future<void> setAnalyticsDays(int days) async {
    analyticsDays = days;
    notifyListeners();
    final a = api;
    if (a != null) {
      healthAnalytics = await a.analytics(pairedMac ?? '', days: days);
      notifyListeners();
    }
  }

  Future<void> createEvent(Map<String, dynamic> ev) async {
    final a = api;
    if (a == null) return;
    await a.saveEvent(pairedMac ?? 'unknown', ev);
    healthAnalytics = await a.analytics(pairedMac ?? '', days: analyticsDays);
    calendarRevision.value++;
    notifyListeners();
  }

  Future<void> deleteEvent(String id) async {
    final a = api;
    if (a == null) return;
    await a.saveEvent(pairedMac ?? 'unknown', {'id': id, 'deleted': true});
    healthAnalytics = await a.analytics(pairedMac ?? '', days: analyticsDays);
    calendarRevision.value++;
    notifyListeners();
  }

  Future<void> createRunPlan(Map<String, dynamic> plan) async {
    final a = api;
    if (a != null) {
      await a.saveRunPlan(pairedMac ?? 'unknown', plan);
      savedRunPlans = await a.runPlans(pairedMac ?? 'unknown');
    } else {
      savedRunPlans = [plan, ...savedRunPlans];
    }
    notifyListeners();
  }

  Future<void> createRunSchedule(Map<String, dynamic> sched) async {
    final mac = pairedMac ?? 'unknown';
    final a = api;
    final connected = stage == HandshakeStage.connected;
    if (a != null) {
      await a.scheduleRun(mac, {...sched, 'pushToBand': !connected});
      savedRunSchedules = await a.runSchedules(mac);
    } else {
      savedRunSchedules = [sched, ...savedRunSchedules];
    }
    if (connected) {
      await _applyWorkoutSchedule(sched);
    }
    notifyListeners();
  }

  Future<void> _applyWorkoutSchedule(Map<String, dynamic> p) async {
    final next = List<EventAlarm>.from(alarms);
    final label = (p['name']?.toString() ?? 'Run').trim();
    final safeName = label.length > 16 ? label.substring(0, 16) : label;
    next.removeWhere((a) => a.name == safeName);
    if (next.length >= 5) next.removeLast();
    next.add(EventAlarm(
      index: next.length + 1,
      enabled: p['enabled'] != false,
      startHour: (p['hour'] as num?)?.toInt() ?? 7,
      startMinute: (p['minute'] as num?)?.toInt() ?? 0,
      repeat: (p['repeat'] as num?)?.toInt() ?? 0,
      name: safeName,
    ));
    await saveAlarms(next);
  }

  Future<void> _drainServerQueue(HealthApi a, String mac) async {
    final cmds = await a.pendingCommands(mac);
    if (cmds.isEmpty) return;
    logger.logInfo('Draining ${cmds.length} queued command(s) from hua-node');
    for (final c in cmds) {
      final id = c['id']?.toString() ?? '';
      final type = c['type']?.toString() ?? '';
      final p = (c['payload'] as Map?)?.cast<String, dynamic>() ?? {};
      try {
        switch (type) {
          case 'alarm.set':
            final raw = (p['alarms'] as List?) ?? const [];
            final list = <EventAlarm>[];
            for (var i = 0; i < raw.length && i < 5; i++) {
              final m = raw[i] as Map;
              list.add(EventAlarm(
                index: i + 1,
                enabled: m['enabled'] != false,
                startHour: (m['hour'] as num).toInt(),
                startMinute: (m['minute'] as num).toInt(),
                repeat: (m['repeat'] as num?)?.toInt() ?? 0,
                name: m['name']?.toString() ?? 'Alarm',
              ));
            }
            await saveAlarms(list);
            break;
          case 'hr_zones.set':
            final z = [for (final v in (p['zones'] as List)) (v as num).toInt()];
            await updateHrZones(z);
            await pushHrZones();
            break;
          case 'health_toggle.set':
            final cmd = p['cmd']?.toString() ?? '';
            final en = p['enabled'] == true;
            final th = (p['threshold'] as num?)?.toInt();
            final map = {
              'true_sleep': HealthTogglePacket.trueSleepCmdId,
              'continuous_hr': HealthTogglePacket.continuousHrCmdId,
              'auto_spo2': HealthTogglePacket.autoSpo2CmdId,
              'high_hr': HealthTogglePacket.highHrAlertCmdId,
              'low_hr': HealthTogglePacket.lowHrAlertCmdId,
              'low_spo2': HealthTogglePacket.lowSpo2AlertCmdId,
            };
            final cid = map[cmd];
            if (cid == null) throw StateError('Unknown health cmd: $cmd');
            await setHealthToggle(cid, en, threshold: th);
            break;
          case 'device_toggle.set':
            final setting = p['setting']?.toString() ?? '';
            final en = p['enabled'] == true;
            if (setting == 'raise_to_wake') {
              await setRaiseToWake(en);
            } else if (setting == 'dnd') {
              await setDnd(en);
            } else if (setting == 'use_24h') {
              await setUse24h(en);
            } else if (setting == 'stand_reminder') {
              await setStandReminder(en);
            }
            break;
          case 'watchface.activate':
            final fn = p['fileName']?.toString() ?? '';
            await activateWatchface(
                InstalledWatchface(fileName: fn, version: '', type: 0));
            break;
          case 'workout_schedule.set':
            await _applyWorkoutSchedule(p);
            break;
          default:
            throw StateError('Unsupported command: $type');
        }
        await a.ackCommand(mac, id, 'ok');
        logger.logInfo('  queued cmd $type ($id) -> ok');
      } catch (e) {
        await a.ackCommand(mac, id, 'error', detail: '$e');
        logger.logInfo('  queued cmd $type ($id) -> error: $e');
      }
    }
  }

  /// Removes a workout from the app view (not from the band).
  Future<void> hideWorkout(int number) async {
    hiddenWorkouts.add(number);
    await sessionStore.saveHiddenWorkouts(hiddenWorkouts);
    workoutSummaries =
        workoutSummaries.where((w) => w.number != number).toList();
    workoutRefs = workoutRefs.where((r) => r.number != number).toList();
    logger.logInfo('Hidden workout $number from app view');
    notifyListeners();
  }

  /// Restores every hidden workout.
  Future<void> unhideAllWorkouts() async {
    hiddenWorkouts.clear();
    await sessionStore.saveHiddenWorkouts(hiddenWorkouts);
    await loadWorkouts();
  }

  /// Downloads the workout's GPS trajectory (`<id>_gps.bin` over `0x2C`) and
  /// merges the band's per-second sample stream (`17/0A`) into it.
  ///
  /// The GPS blob only carries ts/lat/lon, so a track taken from it alone has no
  /// heart rate, no cadence and no elevation: the run detail then has nothing to
  /// plot. `17/0A` holds those fields per record (5 s interval), and is a
  /// bitmap-selected tuple — not a second GPS blob, which is why parsing it with
  /// `parseHuaweiGps` always returned null.
  Future<List<TrackPoint>> fetchWorkoutTrack(WorkoutRef ref) async {
    final cached = workoutTracks[ref.number];
    final cachedHasDynamics = cached != null &&
        cached.any((p) => p.cadence != null && p.strideLengthMm != null);
    if (cached != null && cached.isNotEmpty && cachedHasDynamics) return cached;
    final d = _dispatcher;
    if (d == null) return const [];

    // Start from the cached track when we already have one (it may come from
    // hua-node and lack gait), otherwise download the 2C blob first.
    List<TrackPoint> pts = cached != null ? List<TrackPoint>.of(cached) : const <TrackPoint>[];
    try {
      if (pts.isNotEmpty) {
        // Nothing to download; the series pass below enriches the cached track.
      }
      final gpsBytes = pts.isNotEmpty
          ? null
          : await FileDownloadClient(d, log: logger.logInfo).download(
              fileName: '${ref.number}_gps.bin',
              fileType: FileType2C.gps,
            );
      if (gpsBytes != null && gpsBytes.length > 0x20) {
        pts = parseHuaweiGps(gpsBytes);
        if (pts.isNotEmpty) {
          logger.logInfo('Track for workout ${ref.number}: '
              '${pts.length} points from 2C ${ref.number}_gps.bin');
        }
      }
    } catch (e) {
      logger.logInfo('2C GPS download for ${ref.number} failed: $e');
    }

    final series = await _fetchWorkoutSeries(d, ref);
    if (series.isNotEmpty) {
      final withHr = series.where((s) => s.heartRate != null).length;
      final withCad = series.where((s) => s.cadenceSpm != null).length;
      final withStride = series.where((s) => s.stepLengthMm != null).length;
      final withGct = series.where((s) => s.groundContactMs != null).length;
      final withOsc = series.where((s) => s.verticalOscillation != null).length;
      final withFoot = series.where((s) => s.foreFootPct != null).length;
      logger.logInfo('Sample stream for workout ${ref.number}: '
          '${series.length} records · HR $withHr · cadence $withCad · '
          'stride $withStride · contact $withGct · vosc $withOsc · '
          'landing $withFoot');
      if (pts.isNotEmpty) {
        pts = enrichTrackWithSeries(pts, series,
            intervalSec: series.length > 1
                ? (series[1].timestampSec - series[0].timestampSec).abs()
                : 5);
      }
    }

    if (pts.isNotEmpty) {
      workoutTracks[ref.number] = pts;
      final hasHr = pts.any((p) => p.heartRate != null);
      final match = workoutSummaries.where((w) => w.number == ref.number).toList();
      if (match.isNotEmpty) {
        await api?.uploadWorkouts(
          pairedMac ?? 'unknown',
          match,
          tracks: workoutTracks,
        );
      }
      logger.logInfo('Workout ${ref.number} track stored: '
          '${pts.length} pts${hasHr ? ' with HR' : ' (no HR)'}');
      notifyListeners();
      return pts;
    }

    logger.logInfo('No decodable GPS track for workout ${ref.number}');
    return const [];
  }

  /// Pulls every `17/0A` page for one workout until the band returns an empty
  /// or malformed page.
  Future<List<WorkoutSample>> _fetchWorkoutSeries(
      PacketDispatcher d, WorkoutRef ref) async {
    final samples = <WorkoutSample>[];
    final pages = ref.dataCount <= 0 ? 1 : ref.dataCount;
    for (var n = 1; n <= pages; n++) {
      try {
        final pkt = await d.sendAndWait(
          WorkoutService.id,
          WorkoutDataPacket.cmdId,
          WorkoutDataPacket.encodeRequest(d.params,
              workoutNumber: ref.number, dataNumber: n),
        );
        final page = parseWorkoutSeries(pkt.tlv!);
        if (page == null || page.samples.isEmpty) break;
        samples.addAll(page.samples);
      } catch (e) {
        logger.logInfo('Workout ${ref.number} data $n failed: $e');
        break;
      }
    }
    return samples;
  }

  /// Writes a GPX into the app documents dir and returns the path.
  Future<String?> exportWorkoutGpx(WorkoutSummary w, List<TrackPoint> track,
      String dirPath) async {
    if (track.isEmpty) return null;
    final gpx = buildGpx(
      name: '${w.typeName} ${DateTime.fromMillisecondsSinceEpoch(w.startTime * 1000).toIso8601String()}',
      type: w.typeName,
      points: track,
    );
    final f = File('$dirPath/workout-${w.number}.gpx');
    await f.writeAsString(gpx);
    logger.logInfo('GPX written: ${f.path} (${track.length} points)');
    return f.path;
  }

  // ------------------------------------------------------- F4 notifications
  Future<void> sendNotification({
    required String appName,
    required String title,
    required String body,
    int kind = NotificationKind.generic,
    String? notificationKey,
    String? channelId,
    String? category,
  }) async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    _msgId = (_msgId + 1) & 0x7FFFFFFF;
    final content = <NotificationTextElement>[];
    if (appName.isNotEmpty) {
      content.add(NotificationTextElement(NotificationText.sender, appName));
    }
    if (title.isNotEmpty) {
      content.add(NotificationTextElement(NotificationText.title, title));
    }
    if (body.isNotEmpty) {
      content.add(NotificationTextElement(NotificationText.text, body));
    }
    await t.sendFrames(NotificationActionPacket.encodeRequest(
      pr,
      msgId: _msgId,
      kind: kind,
      content: content,
      sourceAppId: appName,
      category: category,
      timestampSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      notificationKey: notificationKey,
      notificationId: _msgId,
      channelId: channelId,
    ));
    lastNotification = '$appName: $title';
    logger.logInfo('Notification -> band: $lastNotification');
    notifyListeners();
  }

  // -------------------------------------------------------------- F6 media
  Future<void> sendMusicInfo({
    required String artist,
    required String song,
    required int playState,
    int maxVolume = 15,
    int currentVolume = 7,
  }) async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(MusicInfoPacket.encodeRequest(pr,
        artist: artist,
        song: song,
        playState: playState,
        maxVolume: maxVolume,
        currentVolume: currentVolume));
    logger.logInfo('Music -> band: $artist - $song (state $playState)');
  }

  Future<void> stopFindPhone() async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(FindPhoneStopPacket.encodeRequest(pr));
    findPhoneRinging = false;
    notifyListeners();
  }

  // ------------------------------------------------------------- F7 weather
  Future<void> sendWeather({
    required int icon,
    required int currentTemp,
    required int lowTemp,
    required int highTemp,
    required String location,
    int? humidity,
    int? uvIndex,
    int? feelLike,
    int? windSpeed,
    int? windDirectionDeg,
    List<WeatherTimeData> hourly = const [],
    List<WeatherDayData> daily = const [],
  }) async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null) return;
    await t.sendFrames(WeatherTempFormatPacket.encodeRequest(pr));
    await t.sendFrames(WeatherPushEnablePacket.encodeRequest(pr));
    await t.sendFrames(CurrentWeatherPacket.encodeRequest(pr,
        icon: icon,
        currentTemperature: currentTemp,
        lowestTemperature: lowTemp,
        highestTemperature: highTemp,
        locationName: location,
        humidity: humidity,
        uvIndex: uvIndex,
        feelLike: feelLike,
        windSpeed: windSpeed,
        windDirectionDeg: windDirectionDeg));
    await t.sendFrames(WeatherResponsePacket.encodeRequest(pr));
    if (hourly.isNotEmpty || daily.isNotEmpty) {
      await t.sendFrames(WeatherForecastPacket.encodeRequest(pr,
          hourly: hourly, daily: daily));
    }
    weatherLocation = location;
    weatherSent = true;
    logger.logInfo('Weather -> band: $location ${currentTemp}C ($icon)');
    notifyListeners();
  }

  void _setGpsAssist(bool enable) {
    gpsAssistActive = enable;
    _gpsTimer?.cancel();
    _gpsTimer = null;
    logger.logInfo('Phone-assisted GPS: ${enable ? 'started' : 'stopped'}');
    if (enable) {
      _pushPhoneGpsOnce();
      _gpsTimer = Timer.periodic(
          const Duration(seconds: 2), (_) => _pushPhoneGpsOnce());
    }
    notifyListeners();
  }

  Future<void> _pushPhoneGpsOnce() async {
    final t = _transport;
    final pr = _params;
    if (t == null || pr == null || stage != HandshakeStage.connected) return;
    try {
      final raw = await _methodChannel.invokeMethod<Map>('getLocation');
      if (raw == null) return;
      final lat = (raw['lat'] as num).toDouble();
      final lon = (raw['lon'] as num).toDouble();
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await t.sendFrames(CurrentGpsPacket.encodeRequest(
        pr,
        timestampSec: nowSec,
        lat: lat,
        lon: lon,
      ));
      await t.sendFrames(GpsDataPacket.encodeRequest(
        pr,
        lat: lat,
        lon: lon,
        altitude: (raw['alt'] as num?)?.toDouble() ?? 0,
        speed: (raw['speed'] as num?)?.toDouble() ?? 0,
        bearing: (raw['bearing'] as num?)?.toDouble() ?? 0,
        accuracy: (raw['acc'] as num?)?.toDouble() ?? 10,
        startTimeSec: nowSec,
        endTimeSec: nowSec,
      ));
    } catch (_) {}
  }

  void _startAutoSync() {
    _autoSyncTimer?.cancel();
    if (autoSyncMinutes <= 0) return;
    _autoSyncTimer = Timer.periodic(
      Duration(minutes: autoSyncMinutes),
      (_) async {
        if (isSyncing) return;
        if ((stage == HandshakeStage.disconnected ||
                stage == HandshakeStage.failed) &&
            pairedMac != null) {
          logger.logInfo('Auto-sync: reconnecting...');
          await reconnectSaved();
          return;
        }
        if (stage != HandshakeStage.connected) return;
        logger.logInfo('Auto-sync (every ${autoSyncMinutes}m)');
        try {
          await syncNow();
        } catch (e) {
          logger.logInfo('Auto-sync failed: $e');
        }
      },
    );
    logger.logInfo('Auto-sync enabled: every ${autoSyncMinutes}m');
  }

  Future<void> setAutoSyncMinutes(int minutes) async {
    autoSyncMinutes = minutes;
    await sessionStore.saveAutoSyncMinutes(minutes);
    if (minutes <= 0) {
      _autoSyncTimer?.cancel();
      _autoSyncTimer = null;
      logger.logInfo('Auto-sync disabled');
    } else {
      _startAutoSync();
    }
    notifyListeners();
  }

  Future<void> disconnect({bool manual = true}) async {
    if (manual) {
      _manualDisconnect = true;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    }
    _keepaliveTimer?.cancel();
    _keepaliveTimer = null;
    _gpsTimer?.cancel();
    _gpsTimer = null;
    gpsAssistActive = false;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
    await _connSub?.cancel();
    _connSub = null;
    _syncClient = null;
    await _dispatcher?.dispose();
    _dispatcher = null;
    await _disposeTransport?.call();
    _disposeTransport = null;

    if (!headless && autoSyncMinutes <= 0) {
      await _linkService(start: false);
    }
    stage = HandshakeStage.disconnected;
    notifyListeners();
  }

  Future<void> forgetDevice() async {
    final mac = pairedMac;
    await disconnect();
    if (mac != null) {
      await sessionStore.forgetDevice(mac);
    }
    pairedMac = null;
    pairedName = null;
    productInfo = null;
    batteryLevel = null;
    todayTotals = null;
    stepSamples = [];
    sleepFrames = [];
    notifyListeners();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    scanner.dispose();
    _dispatcher?.dispose();
    _disposeTransport?.call();
    super.dispose();
  }
}
