import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'handshake_machine.dart';
import 'packets/sequence_packets.dart';

/// Downloads binary files over service `0x2C` (FileDownloadService2C):
/// - Workout GPS tracks: `"<workoutNumber>_gps.bin"`, `fileType = FileType2C.gps`
/// - TruSleep stages: `"sequence_data"`, `fileType = FileType2C.sequenceData`, `dictId = DictType2C.sleepDetails`
/// - Sleep state/data: `"sleep_state.bin"` / `"sleep_data.bin"`, `fileType = 0x0E` / `0x0F`
/// - Stress / RRI: `"rrisqi_data.bin"`, `fileType = FileType2C.rri`
class FileDownloadClient {
  final PacketDispatcher dispatcher;
  final void Function(String msg)? log;

  FileDownloadClient(this.dispatcher, {this.log});

  Future<Uint8List?> download({
    required String fileName,
    required int fileType,
    int startEpochSec = 0,
    int endEpochSec = 0,
    int? dictId,
  }) async {
    final initPkt = await dispatcher.sendAndWait(
      FileDownloadService.id,
      FileDownloadInitPacket.cmdId,
      FileDownloadInitPacket.encodeRequest(
        dispatcher.params,
        fileName: fileName,
        fileType: fileType,
        startEpochSec: startEpochSec,
        endEpochSec: endEpochSec,
        dictId: dictId,
      ),
    );
    if (initPkt.tlv == null) {
      log?.call('2C init "$fileName" returned no TLV');
      return null;
    }
    final init = FileDownloadInitPacket.parse(initPkt.tlv!);
    if (init.error != null) {
      log?.call('2C "$fileName" refused: 0x${init.error!.toRadixString(16)}');
      return null;
    }
    if (init.fileSize <= 0) {
      log?.call('2C "$fileName" empty (size=${init.fileSize})');
      return null;
    }
    if (init.fileSize > 20 * 1024 * 1024) {
      log?.call('2C "$fileName" absurd size=${init.fileSize}');
      return null;
    }

    var timeoutSec = 5;
    var maxBlockSize = 4096;
    var noEncrypt = false;
    try {
      final infoPkt = await dispatcher.sendAndWait(
        FileDownloadService.id,
        FileInfoPacket.cmdId,
        FileInfoPacket.encodeRequest(dispatcher.params, fileId: fileType),
      );
      if (infoPkt.tlv != null) {
        final info = FileInfoPacket.parse(infoPkt.tlv!);
        timeoutSec = info.timeout.clamp(3, 20);
        maxBlockSize = info.maxBlockSize.clamp(256, 65536);
        noEncrypt = info.noEncrypt;
      }
    } catch (e) {
      log?.call('2C fileInfo failed (using defaults): $e');
    }

    log?.call('2C "$fileName" type=0x${fileType.toRadixString(16)} '
        'size=${init.fileSize} block=$maxBlockSize noEnc=$noEncrypt');

    final out = Uint8List(init.fileSize);
    var fileOffset = 0;
    var blockStart = 0;
    Completer<void>? blockDone;
    var blockTargetEnd = 0;

    final sub = dispatcher.unsolicitedPackets.listen((pkt) {
      if (pkt.serviceId != FileDownloadService.id ||
          pkt.commandId != 0x05) {
        return;
      }
      final block = BlockResponse.parse(pkt, dispatcher.params);
      if (block == null || block.fileId != fileType) return;
      final end = math.min(block.offset + block.data.length, out.length);
      if (block.offset >= 0 &&
          block.offset < out.length &&
          end > block.offset) {
        out.setRange(block.offset, end, block.data);
        if (end > fileOffset) fileOffset = end;
      }
      // Band streams blocks out of order / with gaps; the band tells us it is
      // done with the block via the next 2C/04 request in the official capture.
      // We treat a block as finished once we hit its target end, or when a
      // chunk lands at/past the block start and the next 2C/04 is sent.
      final done = blockDone;
      if (blockDone != null &&
          !done!.isCompleted &&
          (fileOffset >= blockTargetEnd || end >= blockTargetEnd)) {
        done.complete();
      }
    });

    try {
      var guard = 0;
      while (fileOffset < init.fileSize && guard++ < 4096) {
        // Always advance from the highest contiguous byte we hold so a gap in a
        // block response never stalls the whole download.
        blockStart = fileOffset;
        final reqSize = math.min(init.fileSize - blockStart, maxBlockSize);
        blockTargetEnd = blockStart + reqSize;
        blockDone = Completer<void>();

        // Verified Pass 2: band NEVER sends an RX 2C/04 ACK — it immediately
        // streams RX 2C/05 chunks. Send without sendAndWait!
        await dispatcher.transport.sendFrames(
          RequestBlockPacket.encodeRequest(
            dispatcher.params,
            fileType: fileType,
            offset: blockStart,
            size: reqSize,
            dictId: dictId,
            noEncrypt: noEncrypt,
          ),
        );

        // Give the band its full timeout window to stream this block, then move
        // on from whatever byte we actually reached.
        await blockDone.future.timeout(
          Duration(seconds: timeoutSec),
          onTimeout: () {},
        );
        if (fileOffset <= blockStart) {
          log?.call('2C "$fileName" no progress at $blockStart/${init.fileSize}');
          break;
        }
      }
    } finally {
      await sub.cancel();
      try {
        await dispatcher.sendAndWait(
          FileDownloadService.id,
          FileDownloadCompletePacket.cmdId,
          FileDownloadCompletePacket.encodeRequest(
            dispatcher.params,
            fileId: fileType,
            status: 1,
          ),
        );
      } catch (_) {}
    }

    if (fileOffset == 0) return null;
    return fileOffset == out.length
        ? out
        : Uint8List.sublistView(out, 0, fileOffset);
  }
}
