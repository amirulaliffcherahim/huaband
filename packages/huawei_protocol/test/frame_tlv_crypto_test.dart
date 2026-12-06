import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('CRC16 & Framing', () {
    test('LinkParams request matches exact Gadgetbridge wire bytes', () {
      final params = ParamsProvider();
      final tlv = HuaweiTlv()
        ..putEmpty(0x01)
        ..putEmpty(0x02)
        ..putEmpty(0x03)
        ..putEmpty(0x04);

      final frames = HuaweiFrameCodec.encodePacket(
        params: params,
        serviceId: 0x01,
        commandId: 0x01,
        tlv: tlv,
        encrypted: false,
      );

      expect(frames.length, 1);
      expect(
        frames[0],
        equals(Uint8List.fromList([
          0x5A, 0x00, 0x0B, 0x00, 0x01, 0x01,
          0x01, 0x00, 0x02, 0x00, 0x03, 0x00, 0x04, 0x00,
          0xF1, 0x3B,
        ])),
      );
    });

    test('Unsliced frame round-trips through feedChunk with partial BLE splits', () {
      final params = ParamsProvider()..transactionsCrypted = false;
      final tlv = HuaweiTlv()
        ..putInt(0x7F, HuaweiConstants.resultSuccessInt)
        ..putString(0x02, 'HUAWEI Band 11 Pro-877');

      final frames = HuaweiFrameCodec.encodePacket(
        params: params,
        serviceId: 0x01,
        commandId: 0x07,
        tlv: tlv,
        encrypted: false,
      );
      expect(frames.length, 1);

      final codec = HuaweiFrameCodec();
      final raw = frames[0];
      // Split across arbitrary 5-byte chunks
      final decoded = <DecodedPacket>[];
      for (var i = 0; i < raw.length; i += 5) {
        final end = (i + 5 < raw.length) ? i + 5 : raw.length;
        decoded.addAll(codec.feedChunk(Uint8List.sublistView(raw, i, end), params));
      }
      expect(decoded.length, 1);
      expect(decoded[0].serviceId, 0x01);
      expect(decoded[0].commandId, 0x07);
      expect(decoded[0].tlv!.getInt(0x7F), HuaweiConstants.resultSuccessInt);
      expect(decoded[0].tlv!.getString(0x02), 'HUAWEI Band 11 Pro-877');
    });

    test('Sliced frame reassembly round-trip', () {
      final params = ParamsProvider()
        ..sliceSize = 30
        ..transactionsCrypted = false;
      final bigData = Uint8List.fromList(List.generate(80, (i) => i & 0xFF));
      final tlv = HuaweiTlv()..putBytes(0x05, bigData);

      final frames = HuaweiFrameCodec.encodePacket(
        params: params,
        serviceId: 0x07,
        commandId: 0x04,
        tlv: tlv,
        encrypted: false,
        sliced: true,
      );
      expect(frames.length, greaterThan(2));

      final codec = HuaweiFrameCodec();
      final decoded = <DecodedPacket>[];
      for (final f in frames) {
        decoded.addAll(codec.feedChunk(f, params));
      }
      expect(decoded.length, 1);
      expect(decoded[0].tlv!.getBytes(0x05), equals(bigData));
    });
  });

  group('TLV & VarInt', () {
    test('VarInt big-endian encoding >= 128', () {
      final encoded = HuaweiVarInt.encode(300);
      expect(encoded, equals(Uint8List.fromList([0x82, 0x2C])));
      final decoded = HuaweiVarInt.decode(encoded, 0);
      expect(decoded.value, 300);
      expect(decoded.size, 2);
    });

    test('Nested container TLVs (MSB 0x80)', () {
      final child = HuaweiTlv()..putInt(0x02, 42);
      final parent = HuaweiTlv()..putTlv(0x81, child);
      final parsed = HuaweiTlv.parse(parent.serialize());
      final containers = parsed.getAllContainerObjects();
      expect(containers.length, 1);
      expect(containers[0].getInt(0x02), 42);
    });
  });

  group('HuaweiCrypto', () {
    test('AES-128-CBC and AES-128-GCM encrypt/decrypt round-trip', () {
      final key = Uint8List.fromList(List.generate(16, (i) => i + 1));
      final iv = Uint8List.fromList(List.generate(16, (i) => 16 - i));
      final plain = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9]);

      final cbcEnc = HuaweiCrypto.encrypt(false, plain, key, iv);
      final cbcDec = HuaweiCrypto.decrypt(false, cbcEnc, key, iv);
      expect(cbcDec, equals(plain));

      final gcmEnc = HuaweiCrypto.encrypt(true, plain, key, iv);
      final gcmDec = HuaweiCrypto.decrypt(true, gcmEnc, key, iv);
      expect(gcmDec, equals(plain));
    });

    test('Encrypted packet round-trip via HuaweiFrameCodec', () {
      final key = Uint8List.fromList(List.generate(16, (i) => 0xA0 + i));
      final txParams = ParamsProvider()
        ..secretKey = key
        ..deviceSupportType = 0x04 // GCM + random nonce
        ..transactionsCrypted = true;
      final rxParams = ParamsProvider()
        ..secretKey = key
        ..deviceSupportType = 0x04
        ..transactionsCrypted = true;

      final tlv = HuaweiTlv()..putByte(0x01, 0x55);
      final frames = HuaweiFrameCodec.encodePacket(
        params: txParams,
        serviceId: 0x01,
        commandId: 0x08,
        tlv: tlv,
        encrypted: true,
      );
      final codec = HuaweiFrameCodec();
      final decoded = codec.feedChunk(frames[0], rxParams);
      expect(decoded.length, 1);
      expect(decoded[0].wasEncrypted, isTrue);
      expect(decoded[0].tlv!.getByte(0x01), 0x55);
    });

    test('createSecretKey produces 16-byte deterministic key', () {
      final c = HuaweiCrypto(authVersion: 2);
      final k1 = c.createSecretKey('AA:BB:CC:DD:EE:FF');
      final k2 = c.createSecretKey('AA:BB:CC:DD:EE:FF');
      expect(k1.length, 16);
      expect(k1, equals(k2));
    });
  });
}
