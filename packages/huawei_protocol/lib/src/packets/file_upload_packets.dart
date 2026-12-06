import 'dart:typed_data';

import '../constants.dart';
import '../crypto.dart';
import '../frame.dart';
import '../tlv.dart';

/// `0x28` — file upload service (watchfaces `.hwt`, feature manifests, etc.).
class FileUploadService {
  static const int id = 0x28;
}

class FileUploadInfoSendPacket {
  static const int cmdId = 0x02;
  static const int typeWatchface = 0x01;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required String fileName,
    required int fileSize,
    int fileType = typeWatchface,
    String? watchfaceName,
    String? watchfaceVersion,
  }) {
    final tlv = HuaweiTlv()
      ..putString(0x01, fileName)
      ..putInt(0x02, fileSize)
      ..putByte(0x03, fileType);
    if (watchfaceName != null) tlv.putString(0x05, watchfaceName);
    if (watchfaceVersion != null) tlv.putString(0x06, watchfaceVersion);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileUploadService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class FileUploadHashSendPacket {
  static const int cmdId = 0x03;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int fileId,
    required Uint8List fileBytes,
  }) {
    // Verified from Pass 1 official capture: tag 0x03 is raw 32-byte SHA-256.
    final shaRaw = HuaweiCrypto.sha256(fileBytes);
    final tlv = HuaweiTlv()
      ..putByte(0x01, fileId)
      ..putBytes(0x03, shaRaw);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileUploadService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class FileUploadConsult {
  final int fileId;
  final String protocolVersion;
  final int unitSize;
  final int maxBlockSize;
  final int receivedSize;
  final bool noEncrypt;

  const FileUploadConsult({
    required this.fileId,
    required this.protocolVersion,
    required this.unitSize,
    required this.maxBlockSize,
    required this.receivedSize,
    required this.noEncrypt,
  });

  static FileUploadConsult parse(HuaweiTlv tlv) => FileUploadConsult(
        fileId: tlv.contains(0x01) ? tlv.getByte(0x01) : 0,
        protocolVersion: tlv.contains(0x02) ? tlv.getString(0x02) : '1.0.0',
        unitSize: tlv.contains(0x05) ? tlv.getShort(0x05) : 862,
        maxBlockSize: tlv.contains(0x06) ? tlv.getInt(0x06) : 6896,
        receivedSize: tlv.contains(0x08) ? tlv.getInt(0x08) : 0,
        noEncrypt: tlv.contains(0x09) && tlv.getByte(0x09) == 1,
      );

  static List<Uint8List> encodeAck(
    ParamsProvider params, {
    required int fileId,
    bool noEncrypt = false,
  }) {
    final tlv = HuaweiTlv()
      ..putInt(0x7F, HuaweiConstants.resultSuccessInt)
      ..putByte(0x01, fileId);
    if (noEncrypt) tlv.putByte(0x09, 0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileUploadService.id,
      commandId: 0x04,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class FileUploadNextChunkParams {
  final int fileId;
  final int bytesUploaded;
  final int nextChunkSize;

  const FileUploadNextChunkParams({
    required this.fileId,
    required this.bytesUploaded,
    required this.nextChunkSize,
  });

  static FileUploadNextChunkParams parse(HuaweiTlv tlv) =>
      FileUploadNextChunkParams(
        fileId: tlv.contains(0x01) ? tlv.getByte(0x01) : 0,
        bytesUploaded: tlv.contains(0x02) ? tlv.getInt(0x02) : 0,
        nextChunkSize: tlv.contains(0x03) ? tlv.getInt(0x03) : 0,
      );
}

/// `28/06` chunk packet:
/// `[fileId u8][chunkIdx u8][sliceStart u32 BE][chunkBytes]`
class FileUploadChunkPacket {
  static const int cmdId = 0x06;

  static List<Uint8List> encodeChunks(
    ParamsProvider params, {
    required int fileId,
    required int startOffset,
    required Uint8List blockBytes,
    required int unitSize,
    bool encrypt = true,
  }) {
    final frames = <Uint8List>[];
    final maxUnit = unitSize.clamp(64, 4096);
    var pos = 0;
    var chunkIdx = 0;

    while (pos < blockBytes.length) {
      final len = (blockBytes.length - pos).clamp(0, maxUnit);
      final raw = Uint8List(6 + len);
      raw[0] = fileId & 0xFF;
      raw[1] = chunkIdx & 0xFF;
      ByteData.sublistView(raw).setUint32(2, startOffset + pos, Endian.big);
      raw.setRange(6, 6 + len, blockBytes, pos);

      final Uint8List payload;
      if (encrypt) {
        final key = params.secretKey;
        if (key == null) {
          throw HuaweiCryptoException('Cannot encrypt chunk without secretKey');
        }
        final iv = params.nextIv();
        final ct = HuaweiCrypto.encrypt(params.useGcm, raw, key, iv);
        payload = (HuaweiTlv()
              ..putByte(HuaweiConstants.cryptoTagEncryption, 0x01)
              ..putBytes(HuaweiConstants.cryptoTagInitVector, iv)
              ..putBytes(HuaweiConstants.cryptoTagCipherText, ct))
            .serialize();
      } else {
        payload = raw;
      }
      final body = Uint8List(2 + payload.length)
        ..[0] = FileUploadService.id
        ..[1] = cmdId
        ..setRange(2, 2 + payload.length, payload);
      frames.addAll(HuaweiFrameCodec.encodeRawBody(params: params, body: body));

      pos += len;
      chunkIdx++;
    }
    return frames;
  }
}

class FileUploadResultPacket {
  static const int cmdId = 0x07;

  static int parseStatus(HuaweiTlv tlv) =>
      tlv.contains(0x02) ? tlv.getByte(0x02) : 0;

  static List<Uint8List> encodeAck(ParamsProvider params, int fileId) {
    final tlv = HuaweiTlv()
      ..putInt(0x7F, HuaweiConstants.resultSuccessInt)
      ..putByte(0x01, fileId);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileUploadService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}
