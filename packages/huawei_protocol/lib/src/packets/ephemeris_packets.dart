import 'dart:typed_data';

import '../constants.dart';
import '../crc16.dart';
import '../crypto.dart';
import '../frame.dart';
import '../tlv.dart';

/// GNSS / AGNSS ephemeris transfer.
///
/// Two services participate:
///  * `0x1F` — band asks "do you have ephemeris?" then names the files it wants.
///  * `0x1C` — the actual file upload (`1C/01` file list, `1C/02` params, `1C/03` file
///    info, `1C/04` block request/ack, `1C/05` data chunks, `1C/06` complete).
///
/// Wire layout verified against the official capture — see docs/ROADMAP.md F1.
class EphemerisService {
  static const int id = 0x1F;
}

class EphemerisRequest {
  static const int cmdId = 0x01;

  final int operation;
  final int epochSec;

  EphemerisRequest({required this.operation, required this.epochSec});

  /// RX `81={02=operation, 03=epochSec}`
  static EphemerisRequest? fromTlv(HuaweiTlv tlv) {
    final inner = tlv.getObject(0x81);
    final op = inner.getByteOrNull(0x02);
    if (op == null) return null;
    return EphemerisRequest(
      operation: op,
      epochSec: inner.getAsIntOr(0x03, 0),
    );
  }

  /// Reply `7F=000186A0`
  static List<Uint8List> encodeAck(ParamsProvider params) {
    final tlv = HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: EphemerisService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class EphemerisDataRequest {
  static const int cmdId = 0x02;

  /// TX `81=` (empty) — "tell me which files you want".
  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x81);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: EphemerisService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  /// `1F/02` reply carrying the gated/unsupported result.
  static List<Uint8List> encodeUnsupported(ParamsProvider params) {
    final tlv = HuaweiTlv()..putInt(0x7F, HuaweiConstants.resultUnsupportedInt);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: EphemerisService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  /// RX `81={04=?, 05=?, 06="<url>"}`
  static ({int tag4, int tag5, String url})? parseResponse(HuaweiTlv tlv) {
    if (!tlv.contains(0x81)) return null;
    final inner = tlv.getObject(0x81);
    final url = inner.getStringOrNull(0x06);
    if (url == null) return null;
    return (
      tag4: inner.getByteOrNull(0x04) ?? 0,
      tag5: inner.getByteOrNull(0x05) ?? 0,
      url: url,
    );
  }
}

class EphemerisOperator {
  static const int cmdId = 0x03;

  /// TX `01=03` — "ephemeris ready".
  static List<Uint8List> encodeReady(ParamsProvider params) =>
      encodeStatus(params, 0x03);

  /// TX `01=05` — "unavailable / error" (Gadgetbridge SendEphemerisFileStatusRequest(0x05)).
  static List<Uint8List> encodeUnavailable(ParamsProvider params) =>
      encodeStatus(params, 0x05);

  static List<Uint8List> encodeStatus(ParamsProvider params, int status) {
    final tlv = HuaweiTlv()..putByte(0x01, status);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: EphemerisService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  /// TX `01=02` — "no data for this request" (lets the band move on instead of
  /// waiting out its own timeout when we cannot serve the format it asked for).
  static List<Uint8List> encodeNoData(ParamsProvider params) {
    final tlv = HuaweiTlv()..putByte(0x01, 0x02);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: EphemerisService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// File upload service `0x1C`.
class GpsFileService {
  static const int id = 0x1C;

  /// Band is currently asking for a file: default chunk size from capture.
  static const int defaultTransferSize = 0x035E; // 862
  static const int defaultMaxDataSize = 0x1AF0; // 6896
}

class GpsFileListRequest {
  static const int cmdId = 0x01;

  /// RX `02=01` → we answer with the file name we are offering.
  static List<Uint8List> encodeReply(ParamsProvider params, String fileName) {
    final tlv = HuaweiTlv()..putString(0x01, fileName);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsFileService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class GpsFileParamsRequest {
  static const int cmdId = 0x02;

  final String protocolVersion;
  final int transferSize;
  final int maxDataSize;
  final int timeoutSec;

  GpsFileParamsRequest({
    required this.protocolVersion,
    required this.transferSize,
    required this.maxDataSize,
    required this.timeoutSec,
  });

  /// RX `01=<proto> 02=01 03=<transferSize u16> 04=<maxDataSize u32> 05=<timeout u16> 06=01`
  static GpsFileParamsRequest? fromTlv(HuaweiTlv tlv) {
    return GpsFileParamsRequest(
      protocolVersion: tlv.getStringOrNull(0x01) ?? '1.0.0',
      transferSize:
          tlv.contains(0x03) ? tlv.getShort(0x03) : GpsFileService.defaultTransferSize,
      maxDataSize:
          tlv.contains(0x04) ? tlv.getInt(0x04) : GpsFileService.defaultMaxDataSize,
      timeoutSec: tlv.contains(0x05) ? tlv.getShort(0x05) : 5,
    );
  }

  static List<Uint8List> encodeAck(ParamsProvider params) {
    final tlv = HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsFileService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class GpsFileInfoRequest {
  static const int cmdId = 0x03;

  final String fileName;

  GpsFileInfoRequest({required this.fileName});

  /// RX `01="<fileName>"`
  static GpsFileInfoRequest? fromTlv(HuaweiTlv tlv) {
    final name = tlv.getStringOrNull(0x01);
    return name == null ? null : GpsFileInfoRequest(fileName: name);
  }

  /// TX `02=<fileLen u32> 03=<crc16 u16>` — the band verifies both before upload.
  static List<Uint8List> encodeReply(
    ParamsProvider params,
    Uint8List file, {
    int crcInit = 0x0000,
  }) {
    final tlv = HuaweiTlv()
      ..putInt(0x02, file.length)
      ..putShort(0x03, huaweiCrc16(file, crcInit));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsFileService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class GpsFileBlockRequest {
  static const int cmdId = 0x04;

  final int offset;
  final int length;

  GpsFileBlockRequest({required this.offset, required this.length});

  /// RX `01=<fileName> 02=<offset u32> 03=<length u32>`
  static GpsFileBlockRequest? fromTlv(HuaweiTlv tlv) {
    if (!tlv.contains(0x02)) return null;
    return GpsFileBlockRequest(
      offset: tlv.getAsInt(0x02),
      length: tlv.contains(0x03) ? tlv.getAsInt(0x03) : 0,
    );
  }

  /// TX `7F=000186A0 02=<SHA256 UPPER HEX ascii> 03=<offset u32>`
  static List<Uint8List> encodeAck(
    ParamsProvider params,
    Uint8List file,
    int offset,
  ) {
    final digest = HuaweiCrypto.hexUpper(HuaweiCrypto.sha256(file));
    final tlv = HuaweiTlv()
      ..putBytes(0x7F, HuaweiConstants.resultSuccess)
      ..putString(0x02, digest)
      ..putInt(0x03, offset);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsFileService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class GpsFileChunk {
  static const int cmdId = 0x05;

  /// `1C/05` carries *raw* plaintext (`[chunkIndex u8 | data]`) wrapped in the
  /// normal `7C/7D/7E` crypto envelope — the payload is not a TLV.
  static List<Uint8List> encodeChunks(
    ParamsProvider params,
    Uint8List file, {
    required int offset,
    required int length,
    required int transferSize,
  }) {
    final end = (offset + length).clamp(0, file.length);
    final frames = <Uint8List>[];
    var pos = offset;
    var index = 0;
    while (pos < end) {
      final take = (end - pos) < transferSize ? (end - pos) : transferSize;
      final plain = Uint8List(1 + take)
        ..[0] = index & 0xFF
        ..setRange(1, 1 + take, file, pos);
      frames.addAll(_encodeRaw(params, plain));
      pos += take;
      index++;
    }
    return frames;
  }

  /// Encrypt one raw chunk and return **all** frames it needs.
  static List<Uint8List> _encodeRaw(ParamsProvider params, Uint8List plain) {
    final key = params.secretKey;
    if (key == null) {
      throw HuaweiCryptoException('Cannot encrypt: no session key');
    }
    final iv = params.nextIv();
    final cipher = HuaweiCrypto.encrypt(params.useGcm, plain, key, iv);
    final tlv = HuaweiTlv()
      ..putByte(HuaweiConstants.cryptoTagEncryption, 0x01)
      ..putBytes(HuaweiConstants.cryptoTagInitVector, iv)
      ..putBytes(HuaweiConstants.cryptoTagCipherText, cipher);
    final serialized = tlv.serialize();
    final body = Uint8List(2 + serialized.length)
      ..[0] = GpsFileService.id
      ..[1] = cmdId
      ..setRange(2, 2 + serialized.length, serialized);
    return HuaweiFrameCodec.encodeRawBody(params: params, body: body);
  }
}

class GpsFileCompleteRequest {
  static const int cmdId = 0x06;

  /// RX `01=01` (or `01=03`) → ack.
  static int? parseStatus(HuaweiTlv tlv) => tlv.getByteOrNull(0x01);

  static List<Uint8List> encodeAck(ParamsProvider params) {
    final tlv = HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsFileService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}
