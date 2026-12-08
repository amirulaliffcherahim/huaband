import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

import 'hex_logger.dart';

class RfcommHuaweiTransport implements HuaweiTransport {
  static const _methodChannel = MethodChannel('com.huaband.app/rfcomm');
  static const _eventChannel = EventChannel('com.huaband.app/rfcomm_rx');

  final String mac;
  final HexLogger logger;

  final _incomingController = StreamController<Uint8List>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  StreamSubscription<dynamic>? _rxSub;
  Future<void> _writeQueue = Future.value();
  DateTime lastRxAt = DateTime.now();

  RfcommHuaweiTransport({
    required this.mac,
    required this.logger,
  });

  @override
  Stream<Uint8List> get incomingChunks => _incomingController.stream;

  @override
  Stream<bool> get connectionState => _connectionController.stream;

  Future<String> connect() async {
    logger.logInfo('Connecting RFCOMM SPP (${HuaweiConstants.sppHuaweiUuid}) to $mac...');
    _rxSub = _eventChannel.receiveBroadcastStream().listen(
      (dynamic data) {
        if (data is Uint8List) {
          lastRxAt = DateTime.now();
          logger.logBytes('RX', data);
          _incomingController.add(data);
        }
      },
      onError: (Object e) {
        logger.logInfo('RFCOMM RX error: $e');
        _connectionController.add(false);
      },
    );

    final pathWon = await _methodChannel.invokeMethod<String>('connect', {
      'mac': mac,
      'uuid': HuaweiConstants.sppHuaweiUuid,
    }).timeout(
      const Duration(seconds: 40),
      onTimeout: () async {
        try {
          await _methodChannel.invokeMethod<void>('disconnect');
        } catch (_) {}
        throw TimeoutException('RFCOMM connect timed out after 40s');
      },
    );
    logger.logInfo('RFCOMM SPP connected via $pathWon');
    _connectionController.add(true);
    return pathWon ?? 'unknown';
  }

  @override
  Future<void> sendFrames(List<Uint8List> frames) {
    final completer = Completer<void>();
    _writeQueue = _writeQueue.then((_) async {
      for (final frame in frames) {
        logger.logBytes('TX', frame);
        await _methodChannel.invokeMethod<void>('write', {'data': frame});
      }
    }).then((_) {
      completer.complete();
    }).catchError((Object e, StackTrace st) {
      completer.completeError(e, st);
    });
    return completer.future;
  }

  Future<void> disconnect() async {
    logger.logInfo('Disconnecting RFCOMM...');
    await _rxSub?.cancel();
    _rxSub = null;
    try {
      await _methodChannel.invokeMethod<void>('disconnect');
    } catch (_) {}
    _connectionController.add(false);
  }

  Future<void> dispose() async {
    await disconnect();
    await _incomingController.close();
    await _connectionController.close();
  }
}
