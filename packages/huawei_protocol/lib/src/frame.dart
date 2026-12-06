import 'dart:math';
import 'dart:typed_data';

import 'constants.dart';
import 'crc16.dart';
import 'crypto.dart';
import 'tlv.dart';

class FrameParseException implements Exception {
  final String message;
  FrameParseException(this.message);
  @override
  String toString() => 'FrameParseException: $message';
}

class ParamsProvider {
  int authVersion = 0;
  int deviceSupportType = 0;
  Uint8List? secretKey;
  int sliceSize = 0xF4; // 244 default

  /// Upper bound applied to the band's advertised sliceSize. BLE GATT on
  /// Android 16 must stay <= 480 (forced 517 MTU drops larger writes); RFCOMM
  /// has no such limit, so leave this high there or every chunk gets sliced.
  int sliceCap = 0xFFFF;
  bool transactionsCrypted = true;
  int mtu = 65535;
  int encryptionCounter = 0;
  Uint8List? pinCode;
  int interval = 0;
  int authAlgo = 0;
  int encryptMethod = 0;
  Uint8List? firstKey;
  int authMode = 0;

  Uint8List nextIv() {
    if (deviceSupportType == 0x04) {
      return HuaweiCrypto.generateNonce(16);
    }
    final res = HuaweiCrypto.initializationVector(encryptionCounter);
    encryptionCounter = res.nextCounter;
    return res.iv;
  }

  bool get useGcm => encryptMethod == 0x01 || deviceSupportType == 0x04;
}

class DecodedPacket {
  final int serviceId;
  final int commandId;
  final HuaweiTlv? tlv;
  final Uint8List rawPayload; // includes serviceId + commandId
  final bool wasEncrypted;

  DecodedPacket({
    required this.serviceId,
    required this.commandId,
    required this.tlv,
    required this.rawPayload,
    required this.wasEncrypted,
  });
}

class HuaweiFrameCodec {
  Uint8List? _partialPacket;
  Uint8List? _slicedPayload;

  void reset() {
    _partialPacket = null;
    _slicedPayload = null;
  }

  static HuaweiTlv encryptTlv(ParamsProvider params, HuaweiTlv tlv) {
    final key = params.secretKey;
    if (key == null) {
      throw HuaweiCryptoException('Cannot encrypt TLV without secretKey');
    }
    final iv = params.nextIv();
    final cipherText = HuaweiCrypto.encrypt(
      params.useGcm,
      tlv.serialize(),
      key,
      iv,
    );
    return HuaweiTlv()
      ..putByte(HuaweiConstants.cryptoTagEncryption, 0x01)
      ..putBytes(HuaweiConstants.cryptoTagInitVector, iv)
      ..putBytes(HuaweiConstants.cryptoTagCipherText, cipherText);
  }

  static HuaweiTlv decryptTlv(ParamsProvider params, HuaweiTlv outer) {
    final key = params.secretKey;
    if (key == null) {
      throw HuaweiCryptoException('Cannot decrypt TLV without secretKey');
    }
    final iv = outer.getBytes(HuaweiConstants.cryptoTagInitVector);
    final cipher = outer.getBytes(HuaweiConstants.cryptoTagCipherText);
    final plain = HuaweiCrypto.decrypt(params.useGcm, cipher, key, iv);
    return HuaweiTlv.parse(plain);
  }

  static List<Uint8List> encodePacket({
    required ParamsProvider params,
    required int serviceId,
    required int commandId,
    required HuaweiTlv tlv,
    bool encrypted = true,
    bool sliced = true,
  }) {
    final wireTlv =
        (encrypted && params.transactionsCrypted) ? encryptTlv(params, tlv) : tlv;
    final serializedTlv = wireTlv.serialize();
    if (sliced) {
      return _serializeSliced(
        params.sliceSize,
        serviceId & 0xFF,
        commandId & 0xFF,
        serializedTlv,
      );
    }
    return [
      _serializeUnsliced(serviceId & 0xFF, commandId & 0xFF, serializedTlv),
    ];
  }

  /// Frame a body that is **already** `sId | cId | payload` with no further
  /// encryption. Used by channels whose payload is raw binary (e.g. `1C/05`
  /// AGNSS chunks) rather than a TLV.
  static List<Uint8List> encodeRawBody({
    required ParamsProvider params,
    required Uint8List body,
  }) {
    const headerLength = 4; // 0x5A + 2B len + 0x00
    const footerLength = 2; // CRC16
    if (body.length + headerLength + footerLength <= params.sliceSize) {
      final noCrc = Uint8List(headerLength + body.length);
      final bd = ByteData.sublistView(noCrc);
      noCrc[0] = HuaweiConstants.huaweiMagic;
      bd.setInt16(1, body.length + 1, Endian.big);
      noCrc[3] = 0x00;
      noCrc.setRange(4, 4 + body.length, body);
      final crc = huaweiCrc16Bytes(noCrc, 0x0000);
      final out = Uint8List(noCrc.length + footerLength);
      out.setRange(0, noCrc.length, noCrc);
      out.setRange(noCrc.length, out.length, crc);
      return [out];
    }

    // Sliced: 5A | len16(chunk+2) | slice | flag | chunk | crc16
    const sliceHeader = 5;
    const sliceFooter = 2;
    final maxChunk = params.sliceSize - sliceHeader - sliceFooter;
    final packetCount = (body.length / maxChunk).ceil();
    final frames = <Uint8List>[];
    var offset = 0;
    for (var i = 0; i < packetCount; i++) {
      final take = (body.length - offset) < maxChunk ? (body.length - offset) : maxChunk;
      final sliceType = i == 0 ? 0x01 : (i == packetCount - 1 ? 0x03 : 0x02);
      final total = sliceHeader + take + sliceFooter;
      final frame = Uint8List(total);
      final bd = ByteData.sublistView(frame);
      frame[0] = HuaweiConstants.huaweiMagic;
      bd.setInt16(1, take + 2, Endian.big);
      frame[3] = sliceType;
      frame[4] = i & 0xFF;
      frame.setRange(5, 5 + take, body, offset);
      final crc = huaweiCrc16Bytes(
        Uint8List.sublistView(frame, 0, total - sliceFooter),
        0x0000,
      );
      frame[total - 2] = crc[0];
      frame[total - 1] = crc[1];
      frames.add(frame);
      offset += take;
    }
    return frames;
  }

  static Uint8List _serializeUnsliced(
    int serviceId,
    int commandId,
    Uint8List serializedTlv,
  ) {
    const headerLength = 4; // 0x5A + 2B len + 0x00
    const bodyHeaderLength = 2; // sId + cId
    final bodyLength = bodyHeaderLength + serializedTlv.length;
    final noCrc = Uint8List(headerLength + bodyLength);
    final bd = ByteData.sublistView(noCrc);
    noCrc[0] = HuaweiConstants.huaweiMagic;
    bd.setInt16(1, bodyLength + 1, Endian.big);
    noCrc[3] = 0x00;
    noCrc[4] = serviceId;
    noCrc[5] = commandId;
    noCrc.setRange(6, 6 + serializedTlv.length, serializedTlv);
    final crc = huaweiCrc16Bytes(noCrc, 0x0000);
    final out = Uint8List(noCrc.length + 2);
    out.setRange(0, noCrc.length, noCrc);
    out.setRange(noCrc.length, out.length, crc);
    return out;
  }

  static List<Uint8List> _serializeSliced(
    int sliceSize,
    int serviceId,
    int commandId,
    Uint8List serializedTlv,
  ) {
    const headerLength = 5; // 0x5A + 2B len + slice + flag
    const bodyHeaderLength = 2;
    const footerLength = 2;
    final maxBodySize = sliceSize - headerLength - footerLength;
    final packetCount =
        ((serializedTlv.length + bodyHeaderLength) / maxBodySize).ceil();
    if (packetCount <= 1) {
      return [_serializeUnsliced(serviceId, commandId, serializedTlv)];
    }

    final frames = <Uint8List>[];
    var offset = 0;
    var slice = 0x01;
    var flag = 0x00;
    for (var i = 0; i < packetCount; i++) {
      final remaining = serializedTlv.length - offset + (i == 0 ? 2 : 0);
      final packetSize = min(sliceSize, remaining + headerLength + footerLength);
      var contentSize = packetSize - headerLength - footerLength;
      if (i == packetCount - 1) {
        slice = 0x03;
      }

      final frame = Uint8List(packetSize);
      final bd = ByteData.sublistView(frame);
      frame[0] = HuaweiConstants.huaweiMagic;
      bd.setInt16(1, packetSize - headerLength, Endian.big);
      frame[3] = slice;
      frame[4] = flag & 0xFF;
      flag++;

      var writePos = 5;
      if (slice == 0x01) {
        frame[writePos++] = serviceId;
        frame[writePos++] = commandId;
        slice = 0x02;
        contentSize -= 2;
      }
      frame.setRange(writePos, writePos + contentSize, serializedTlv, offset);
      offset += contentSize;

      final crc = huaweiCrc16Bytes(
        Uint8List.sublistView(frame, 0, packetSize - footerLength),
        0x0000,
      );
      frame[packetSize - 2] = crc[0];
      frame[packetSize - 1] = crc[1];
      frames.add(frame);
    }
    return frames;
  }

  /// Feed incoming BLE/RFCOMM chunk(s). Returns 0..N decoded packets.
  List<DecodedPacket> feedChunk(Uint8List chunk, ParamsProvider params) {
    final results = <DecodedPacket>[];
    var data = chunk;
    if (_partialPacket != null) {
      final combined = Uint8List(_partialPacket!.length + chunk.length)
        ..setRange(0, _partialPacket!.length, _partialPacket!)
        ..setRange(_partialPacket!.length, _partialPacket!.length + chunk.length, chunk);
      data = combined;
      _partialPacket = null;
    }

    var cursor = 0;
    while (cursor < data.length) {
      final sliceView = Uint8List.sublistView(data, cursor);
      if (sliceView.isEmpty) break;
      final magic = sliceView[0];
      if (magic != HuaweiConstants.huaweiMagic) {
        _partialPacket = null;
        throw FrameParseException(
          'Magic mismatch: 0x${magic.toRadixString(16)} != 0x5A',
        );
      }
      if (sliceView.length < 3) {
        _partialPacket = Uint8List.fromList(sliceView);
        break;
      }
      final expectedSize =
          ByteData.sublistView(sliceView).getInt16(1, Endian.big);
      if (expectedSize < 0) {
        _partialPacket = null;
        throw FrameParseException('Negative expectedSize: $expectedSize');
      }
      // Need 3 (header) + expectedSize (slice/payload) + 2 (CRC)
      final totalFrameLen = 3 + expectedSize + 2;
      if (sliceView.length < totalFrameLen) {
        _partialPacket = Uint8List.fromList(sliceView);
        break;
      }

      final frameBytes = Uint8List.sublistView(sliceView, 0, totalFrameLen);
      final expectedCrc =
          ByteData.sublistView(frameBytes).getUint16(totalFrameLen - 2, Endian.big);
      final actualCrc = huaweiCrc16(
        Uint8List.sublistView(frameBytes, 0, totalFrameLen - 2),
        0x0000,
      );
      if (actualCrc != expectedCrc) {
        _partialPacket = null;
        throw FrameParseException(
          'CRC mismatch: 0x${actualCrc.toRadixString(16)} != 0x${expectedCrc.toRadixString(16)}',
        );
      }

      final isSliced = frameBytes[3];
      var addLen = 1;
      if (isSliced == 1 || isSliced == 2 || isSliced == 3) {
        // frameBytes[4] is slice index/flag
        addLen = 2;
      }
      var newPayload = Uint8List.fromList(
        Uint8List.sublistView(frameBytes, 3 + addLen, 3 + expectedSize),
      );

      cursor += totalFrameLen;

      if (isSliced == 1 || isSliced == 2 || isSliced == 3) {
        if (_slicedPayload != null) {
          final merged = Uint8List(_slicedPayload!.length + newPayload.length)
            ..setRange(0, _slicedPayload!.length, _slicedPayload!)
            ..setRange(
              _slicedPayload!.length,
              _slicedPayload!.length + newPayload.length,
              newPayload,
            );
          newPayload = merged;
        }
        if (isSliced != 3) {
          _slicedPayload = newPayload;
          continue;
        }
        _slicedPayload = null;
      }

      if (newPayload.length < 2) {
        throw FrameParseException('Payload too short: ${newPayload.length}');
      }
      final sId = newPayload[0] & 0xFF;
      final cId = newPayload[1] & 0xFF;

      final isRawBinary = (sId == 0x0A && cId == 0x05) ||
          (sId == 0x28 && cId == 0x06) ||
          (sId == 0x2C && cId == 0x05) ||
          (sId == 0x1C && cId == 0x05);
      if (isRawBinary) {
        results.add(DecodedPacket(
          serviceId: sId,
          commandId: cId,
          tlv: null,
          rawPayload: newPayload,
          wasEncrypted: false,
        ));
        continue;
      }

      var tlv = HuaweiTlv.parse(newPayload, 2, newPayload.length - 2);
      var wasEncrypted = false;
      if (params.secretKey != null &&
          tlv.contains(HuaweiConstants.cryptoTagEncryption) &&
          tlv.getBoolOr(HuaweiConstants.cryptoTagEncryption, false)) {
        tlv = decryptTlv(params, tlv);
        wasEncrypted = true;
      }

      results.add(DecodedPacket(
        serviceId: sId,
        commandId: cId,
        tlv: tlv,
        rawPayload: newPayload,
        wasEncrypted: wasEncrypted,
      ));
    }

    return results;
  }
}
