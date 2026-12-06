import 'dart:async';
import 'dart:typed_data';

import 'constants.dart';
import 'handshake_machine.dart';
import 'packets/file_upload_packets.dart';
import 'packets/watchface_packets.dart';

/// Uploads a compiled watchface binary to Band 11 Pro over service `0x28`,
/// matching the Pass 1 official Huawei Health wire sequence:
///   1. TX 28/02 -> RX 28/02 (tag 04 = fileId, 7F = 0x186A0)
///   2. RX 28/03 -> TX 28/03 (tag 01 = fileId, tag 03 = 32B raw SHA-256)
///   3. RX 28/04 -> TX 28/04 (ACK + 09=01 if noEncrypt)
///   4. RX 28/05 -> TX 28/06 chunks (repeated until EOF)
///   5. RX 28/07 -> TX 28/07 ACK
///   6. RX 27/05 (installing/done) -> TX 27/05 ACK
class WatchfaceUploader {
  final PacketDispatcher dispatcher;
  final void Function(String msg)? log;

  WatchfaceUploader(this.dispatcher, {this.log});

  Future<bool> upload({
    required String fileName,
    required Uint8List bytes,
    String watchfaceName = '',
    String version = '2.9.0',
    void Function(int sent, int total)? onProgress,
  }) async {
    final params = dispatcher.params;
    final base = (watchfaceName.isEmpty ? fileName : watchfaceName)
        .replaceAll(RegExp(r'\.hwt$', caseSensitive: false), '');
    final m = RegExp(r'^([A-Za-z0-9]+)_(\d+\.\d+(?:\.\d+)*)$').firstMatch(base);
    final cleanId = m != null ? m.group(1)! : base.replaceAll('_', '');
    final wireVer = m != null ? m.group(2)! : version;
    final wireFileName = '${cleanId}_$wireVer';

    final done = Completer<bool>();
    var activeFileId = 1;
    FileUploadConsult? consult;

    final sub = dispatcher.unsolicitedPackets.listen((pkt) async {
      if (pkt.tlv == null) return;
      final tlv = pkt.tlv!;
      try {
        if (pkt.serviceId == WatchfaceService.id &&
            pkt.commandId == WatchfaceConfirmPacket.cmdId) {
          final wfId = tlv.getStringOrNull(0x01) ?? cleanId;
          final wfVer = tlv.getStringOrNull(0x02) ?? wireVer;
          final st = tlv.getByteOrNull(0x03) ?? 0;
          await dispatcher.transport.sendFrames(
            WatchfaceConfirmPacket.encodeRequest(
              params,
              fileName: wfId,
              version: wfVer,
            ),
          );
          log?.call('WF 27/05 confirm status=$st ($wfId/$wfVer)');
          if (st == 2) {
            // Turn 2 (`319.380` -> `319.398`): band reports installed (03=02),
            // app immediately activates via 27/03 with screen dimensions.
            await dispatcher.transport.sendFrames(
              WatchfaceOperationPacket.encodeRequest(
                params,
                fileName: wfId,
                version: wfVer,
                operation: WatchfaceOperationPacket.opActivate,
                width: 286,
                height: 482,
              ),
            );
          } else if (st == 1 && !done.isCompleted) {
            done.complete(true);
          }
          return;
        }

        if (pkt.serviceId != FileUploadService.id) return;
        switch (pkt.commandId) {
          case 0x03:
            final fid = tlv.getByteOrNull(0x01) ?? activeFileId;
            activeFileId = fid;
            log?.call('WF 28/03 hash requested for fileId=$fid');
            await dispatcher.transport.sendFrames(
              FileUploadHashSendPacket.encodeRequest(
                params,
                fileId: fid,
                fileBytes: bytes,
              ),
            );
            break;
          case 0x04:
            consult = FileUploadConsult.parse(tlv);
            activeFileId = consult!.fileId;
            log?.call(
              'WF 28/04 fileId=${consult!.fileId} unit=${consult!.unitSize} '
              'maxBlock=${consult!.maxBlockSize} noEnc=${consult!.noEncrypt}',
            );
            await dispatcher.transport.sendFrames(
              FileUploadConsult.encodeAck(
                params,
                fileId: consult!.fileId,
                noEncrypt: consult!.noEncrypt,
              ),
            );
            break;
          case 0x05:
            final next = FileUploadNextChunkParams.parse(tlv);
            final c = consult;
            if (c == null || next.nextChunkSize <= 0) return;
            final start = next.bytesUploaded.clamp(0, bytes.length);
            final end = (start + next.nextChunkSize).clamp(start, bytes.length);
            if (end <= start) return;
            final slice = Uint8List.sublistView(bytes, start, end);
            final frames = FileUploadChunkPacket.encodeChunks(
              params,
              fileId: next.fileId,
              startOffset: start,
              blockBytes: slice,
              unitSize: c.unitSize,
              encrypt: !c.noEncrypt,
            );
            await dispatcher.transport.sendFrames(frames);
            onProgress?.call(end, bytes.length);
            break;
          case 0x07:
            final status = FileUploadResultPacket.parseStatus(tlv);
            await dispatcher.transport.sendFrames(
              FileUploadResultPacket.encodeAck(params, activeFileId),
            );
            log?.call('WF 28/07 result status=$status');
            if (status != 1 && !done.isCompleted) {
              done.complete(false);
            } else {
              Future.delayed(const Duration(seconds: 3), () {
                if (!done.isCompleted) done.complete(true);
              });
            }
            break;
        }
      } catch (e) {
        log?.call('WF upload error: $e');
        if (!done.isCompleted) done.complete(false);
      }
    });

    try {
      final infoRes = await dispatcher.sendAndWait(
        FileUploadService.id,
        FileUploadInfoSendPacket.cmdId,
        FileUploadInfoSendPacket.encodeRequest(
          params,
          fileName: wireFileName,
          fileSize: bytes.length,
          watchfaceName: cleanId,
          watchfaceVersion: wireVer,
        ),
      );
      final code = infoRes.tlv?.getAsIntOr(0x7F, 0) ?? 0;
      activeFileId = infoRes.tlv?.getByteOrNull(0x04) ?? 1;
      log?.call('WF 28/02 ($wireFileName) code=0x${code.toRadixString(16)} fileId=$activeFileId');
      if (code != HuaweiConstants.resultSuccessInt) return false;

      return await done.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () {
          log?.call('WF upload timed out');
          return false;
        },
      );
    } finally {
      await sub.cancel();
    }
  }
}
