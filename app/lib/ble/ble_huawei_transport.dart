import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import 'hex_logger.dart';

class BleHuaweiTransport implements HuaweiTransport {
  final BluetoothDevice device;
  final HexLogger logger;

  final _incomingController = StreamController<Uint8List>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();

  BluetoothCharacteristic? _writeChar;
  BluetoothCharacteristic? _readChar;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connSub;

  Future<void> _writeQueue = Future.value();

  BleHuaweiTransport({
    required this.device,
    required this.logger,
  });

  @override
  Stream<Uint8List> get incomingChunks => _incomingController.stream;

  @override
  Stream<bool> get connectionState => _connectionController.stream;

  Future<void> connect() async {
    logger.logInfo('Connecting GATT to ${device.remoteId.str} (no OS bond)...');
    _connSub = device.connectionState.listen((state) {
      final connected = state == BluetoothConnectionState.connected;
      _connectionController.add(connected);
    });

    await device.connect(
      autoConnect: false,
      mtu: null,
      timeout: const Duration(seconds: 15),
    );
    logger.logInfo('Connected without requesting 517 MTU (current mtu=${device.mtuNow})');

    final services = await device.discoverServices();
    final targetSvcGuid = Guid(HuaweiConstants.serviceHuaweiUuid);
    final writeGuid = Guid(HuaweiConstants.charHuaweiWriteUuid);
    final readGuid = Guid(HuaweiConstants.charHuaweiReadUuid);

    BluetoothService? huaweiSvc;
    for (final s in services) {
      if (s.uuid == targetSvcGuid) {
        huaweiSvc = s;
        break;
      }
    }
    if (huaweiSvc == null) {
      throw StateError(
        'Huawei service FE86 not found on ${device.remoteId.str}. '
        'Band may require RFCOMM/SPP fallback.',
      );
    }

    for (final c in huaweiSvc.characteristics) {
      if (c.uuid == writeGuid) _writeChar = c;
      if (c.uuid == readGuid) _readChar = c;
    }
    if (_writeChar == null || _readChar == null) {
      throw StateError('Missing FE01/FE02 characteristics in FE86 service');
    }

    _notifySub = _readChar!.onValueReceived.listen((data) {
      final bytes = Uint8List.fromList(data);
      logger.logBytes('RX', bytes);
      _incomingController.add(bytes);
    });

    await _readChar!.setNotifyValue(true);
    logger.logInfo('FE02 notifications enabled');
    _connectionController.add(true);
  }

  @override
  Future<void> sendFrames(List<Uint8List> frames) {
    final completer = Completer<void>();
    _writeQueue = _writeQueue.then((_) async {
      final writeChar = _writeChar;
      if (writeChar == null) {
        throw StateError('Not connected: FE01 write characteristic is null');
      }
      final withoutResp = writeChar.properties.writeWithoutResponse &&
          !writeChar.properties.write;
      final maxWrite = min(509, max(20, device.mtuNow - 3));
      for (final frame in frames) {
        logger.logBytes('TX', frame);
        for (var offset = 0; offset < frame.length; offset += maxWrite) {
          final end = min(offset + maxWrite, frame.length);
          await writeChar.write(
            Uint8List.sublistView(frame, offset, end),
            withoutResponse: withoutResp,
          );
        }
      }
    }).then((_) {
      completer.complete();
    }).catchError((Object e, StackTrace st) {
      completer.completeError(e, st);
    });
    return completer.future;
  }

  Future<void> disconnect() async {
    logger.logInfo('Disconnecting GATT...');
    await _notifySub?.cancel();
    _notifySub = null;
    await _connSub?.cancel();
    _connSub = null;
    await device.disconnect();
    _connectionController.add(false);
  }

  Future<void> dispose() async {
    await disconnect();
    await _incomingController.close();
    await _connectionController.close();
  }
}
