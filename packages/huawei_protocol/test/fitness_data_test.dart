import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

void main() {
  ParamsProvider testSecrets() => ParamsProvider()
    ..deviceSupportType = 0
    ..secretKey = Uint8List(16)
    ..transactionsCrypted = true
    ..sliceSize = 0xF4;

  group('FitnessData wire vectors (from Gadgetbridge TestFitnessData)', () {
    test('MessageCount sleep & step request bytes match Gadgetbridge', () {
      // With zero IV (encryptionCounter = 0xFFFFFFFF -> next = 1, wait: Gadgetbridge test used fixed all-zero IV).
      // Verify decryption of Gadgetbridge's exact encrypted sleep & step count responses:
      final rawSleep = Uint8List.fromList([
        0x5a, 0x00, 0x2a, 0x00, 0x07, 0x0c, 0x7c, 0x01, 0x01, 0x7d, 0x10,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x7e, 0x10, 0xf6, 0xfb, 0xc0, 0xb6,
        0x4f, 0x9a, 0xfa, 0x77, 0x53, 0x28, 0x7d, 0x13, 0xca, 0x49, 0xda,
        0xfd, 0x93, 0x09,
      ]);
      final rawStep = Uint8List.fromList([
        0x5a, 0x00, 0x2a, 0x00, 0x07, 0x0a, 0x7c, 0x01, 0x01, 0x7d, 0x10,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x7e, 0x10, 0xf6, 0xfb, 0xc0, 0xb6,
        0x4f, 0x9a, 0xfa, 0x77, 0x53, 0x28, 0x7d, 0x13, 0xca, 0x49, 0xda,
        0xfd, 0xd4, 0x93,
      ]);

      final params = testSecrets();
      final codec = HuaweiFrameCodec();

      final sleepPkts = codec.feedChunk(rawSleep, params);
      expect(sleepPkts.length, 1);
      expect(sleepPkts[0].wasEncrypted, isTrue);
      expect(MessageCountPacket.parseCount(sleepPkts[0].tlv!), 0x1337);

      final stepPkts = codec.feedChunk(rawStep, params);
      expect(stepPkts.length, 1);
      expect(stepPkts[0].wasEncrypted, isTrue);
      expect(MessageCountPacket.parseCount(stepPkts[0].tlv!), 0x1337);
    });

    test('FitnessTotalsResponse sums steps, calories, distance', () {
      final item1 = HuaweiTlv()
        ..putInt(0x05, 1200)
        ..putShort(0x06, 45)
        ..putInt(0x07, 900);
      final item2 = HuaweiTlv()
        ..putInt(0x05, 300)
        ..putShort(0x06, 15)
        ..putInt(0x07, 250);
      final container = HuaweiTlv()
        ..putTlv(0x83, item1)
        ..putTlv(0x83, item2);
      final outer = HuaweiTlv()..putTlv(0x81, container);

      final totals = FitnessTotalsResponse.fromTlv(outer);
      expect(totals.totalSteps, 1500);
      expect(totals.totalCalories, 60);
      expect(totals.totalDistance, 1150);
    });

    test('StepDataResponse parses bitmap1 (steps, calories, distance, HR > 127) and bitmap2 (SpO2)', () {
      // bitmap1 = 0x80 | 0x02 (steps) | 0x04 (calories) | 0x08 (distance) | 0x40 (HR) = 0xCE
      // bitmap2 = 0x01 (spo2)
      final sampleBytes = Uint8List.fromList([
        0xCE, 0x01,
        0x00, 0x64, // steps = 100
        0x00, 0x0A, // calories = 10
        0x00, 0x50, // distance = 80
        0x96, // HR = 150 (unsigned!)
        0x62, // SpO2 = 98
      ]);
      final sub = HuaweiTlv()
        ..putByte(0x05, 3) // +3 min
        ..putBytes(0x06, sampleBytes);
      final container = HuaweiTlv()
        ..putShort(0x02, 1)
        ..putInt(0x03, 1700000000)
        ..putTlv(0x84, sub);
      final outer = HuaweiTlv()..putTlv(0x81, container);

      final resp = StepDataResponse.fromTlv(outer);
      expect(resp.samples.length, 1);
      final s = resp.samples.first;
      expect(s.timestampSec, 1700000180);
      expect(s.steps, 100);
      expect(s.calories, 10);
      expect(s.distance, 80);
      expect(s.heartRate, 150);
      expect(s.spo2, 98);
    });
  });
}
