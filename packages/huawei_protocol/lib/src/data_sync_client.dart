import 'handshake_machine.dart';
import 'packets/device_config_packets.dart';
import 'packets/fitness_data_packets.dart';

class DataSyncClient {
  final PacketDispatcher dispatcher;
  final void Function(String message)? log;

  DataSyncClient(this.dispatcher, {this.log});

  /// Re-send the wall clock right before querying. The band answers step/sleep
  /// counts for an epoch window, so any clock skew silently yields count=0.
  Future<void> syncClock() async {
    try {
      await dispatcher.sendAndWait(
        DeviceConfigService.id,
        SetTimePacket.cmdId,
        SetTimePacket.encodeRequest(dispatcher.params),
      );
    } catch (e) {
      log?.call('SetTime before sync failed: $e');
    }
  }

  Future<int> fetchBattery() async {
    // 01/08 is gated when the session is stale; retry once after a re-auth hint.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final pkt = await dispatcher.sendAndWait(
          DeviceConfigService.id,
          BatteryLevelPacket.cmdId,
          BatteryLevelPacket.encodeRequest(dispatcher.params),
        );
        final tlv = pkt.tlv;
        if (tlv != null && tlv.contains(0x01)) {
          return BatteryLevelPacket.parseLevel(tlv);
        }
      } catch (e) {
        log?.call('Battery attempt ${attempt + 1} failed: $e');
      }
    }
    return -1;
  }

  Future<ProductInfoResponse> fetchProductInfo() async {
    final pkt = await dispatcher.sendAndWait(
      DeviceConfigService.id,
      ProductInfoPacket.cmdId,
      ProductInfoPacket.encodeRequest(dispatcher.params),
    );
    return ProductInfoResponse.fromTlv(pkt.tlv!);
  }

  Future<FitnessTotalsResponse> fetchTodayTotals() async {
    final pkt = await dispatcher.sendAndWait(
      FitnessDataService.id,
      FitnessTotalsPacket.cmdId,
      FitnessTotalsPacket.encodeRequest(dispatcher.params),
    );
    return FitnessTotalsResponse.fromTlv(pkt.tlv!);
  }

  Future<List<StepSample>> fetchActivityData(int sinceEpochSec) async {
    final endEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final countPkt = await dispatcher.sendAndWait(
      FitnessDataService.id,
      MessageCountPacket.stepCmdId,
      MessageCountPacket.encodeRequest(
        dispatcher.params,
        commandId: MessageCountPacket.stepCmdId,
        startEpochSec: sinceEpochSec,
        endEpochSec: endEpochSec,
      ),
    );
    final count = MessageCountPacket.parseCount(countPkt.tlv!);
    log?.call('StepCount=$count window=${endEpochSec - sinceEpochSec}s');
    if (count <= 0) return [];

    final samples = <StepSample>[];
    var index = 0;
    while (index < count) {
      final pkt = await dispatcher.sendAndWait(
        FitnessDataService.id,
        MessageDataPacket.stepCmdId,
        MessageDataPacket.encodeRequest(
          dispatcher.params,
          commandId: MessageDataPacket.stepCmdId,
          count: index,
        ),
      );
      final resp = StepDataResponse.fromTlv(pkt.tlv!);
      log?.call('Step[$index] number=${resp.number} got=${resp.samples.length}');
      if (resp.samples.isEmpty) break;
      samples.addAll(resp.samples);
      // Reconcile against the band's own index (Gadgetbridge does the same)
      // so a mismatch cannot loop forever or stop early.
      index = (resp.number == index) ? index + 1 : resp.number + 1;
    }
    return samples;
  }

  Future<List<SleepFrame>> fetchSleepData(int sinceEpochSec) async {
    // (sleep frames reuse the same index/pagination contract as steps)
    final endEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final countPkt = await dispatcher.sendAndWait(
      FitnessDataService.id,
      MessageCountPacket.sleepCmdId,
      MessageCountPacket.encodeRequest(
        dispatcher.params,
        commandId: MessageCountPacket.sleepCmdId,
        startEpochSec: sinceEpochSec,
        endEpochSec: endEpochSec,
      ),
    );
    final count = MessageCountPacket.parseCount(countPkt.tlv!);
    log?.call('SleepCount=$count window=${endEpochSec - sinceEpochSec}s');
    if (count <= 0) return [];

    final frames = <SleepFrame>[];
    var index = 0;
    while (index < count) {
      final pkt = await dispatcher.sendAndWait(
        FitnessDataService.id,
        MessageDataPacket.sleepCmdId,
        MessageDataPacket.encodeRequest(
          dispatcher.params,
          commandId: MessageDataPacket.sleepCmdId,
          count: index,
        ),
      );
      final resp = SleepDataResponse.fromTlv(pkt.tlv!);
      log?.call('Sleep[$index] number=${resp.number} got=${resp.frames.length}');
      if (resp.frames.isEmpty) break;
      frames.addAll(resp.frames);
      index = (resp.number == index) ? index + 1 : resp.number + 1;
    }
    return frames;
  }
}
