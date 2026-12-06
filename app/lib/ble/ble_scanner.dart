import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

class ScannedBand {
  final BluetoothDevice device;
  final String name;
  final String mac;
  final int rssi;

  ScannedBand({
    required this.device,
    required this.name,
    required this.mac,
    required this.rssi,
  });
}

class BleScanner {
  static final Guid huaweiServiceGuid = Guid(HuaweiConstants.serviceHuaweiUuid);

  StreamSubscription<List<ScanResult>>? _sub;
  final _resultsController = StreamController<List<ScannedBand>>.broadcast();
  final Map<String, ScannedBand> _found = {};

  Stream<List<ScannedBand>> get results => _resultsController.stream;

  static bool matchesBand11Pro(ScanResult r) {
    final name = r.device.platformName.isNotEmpty
        ? r.device.platformName
        : r.advertisementData.advName;
    final lower = name.toLowerCase();
    if (lower.startsWith('huawei band 11')) return true;
    if (r.advertisementData.serviceUuids.contains(huaweiServiceGuid)) return true;
    return false;
  }

  static bool matchesAllHuawei(ScanResult r) {
    final name = r.device.platformName.isNotEmpty
        ? r.device.platformName
        : r.advertisementData.advName;
    final lower = name.toLowerCase();
    return lower.contains('huawei') ||
        lower.contains('honor') ||
        r.advertisementData.serviceUuids.contains(huaweiServiceGuid);
  }

  Future<void> startScan({
    bool showAllDevices = false,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    _found.clear();
    _resultsController.add([]);
    await _sub?.cancel();

    _sub = FlutterBluePlus.scanResults.listen((list) {
      for (final r in list) {
        if (!showAllDevices && !matchesBand11Pro(r) && !matchesAllHuawei(r)) {
          continue;
        }
        final name = r.device.platformName.isNotEmpty
            ? r.device.platformName
            : (r.advertisementData.advName.isNotEmpty
                ? r.advertisementData.advName
                : '(Unnamed)');
        final mac = r.device.remoteId.str;
        _found[mac] = ScannedBand(
          device: r.device,
          name: name,
          mac: mac,
          rssi: r.rssi,
        );
      }
      final sorted = _found.values.toList()
        ..sort((a, b) => b.rssi.compareTo(a.rssi));
      _resultsController.add(sorted);
    });

    await FlutterBluePlus.startScan(timeout: timeout);
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    await _sub?.cancel();
    _sub = null;
  }

  Future<void> dispose() async {
    await stopScan();
    await _resultsController.close();
  }
}
