import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

/// Builds a TruSleep detail blob: 8-byte runs of
/// `duration i32le (seconds) | status u8 | extra[3]`.
Uint8List rle(List<(int minutes, int status)> runs) {
  final out = BytesBuilder();
  for (final (minutes, status) in runs) {
    final b = ByteData(8)
      ..setInt32(0, minutes * 60, Endian.little)
      ..setUint8(4, status);
    out.add(b.buffer.asUint8List());
  }
  return out.toBytes();
}

void main() {
  group('TruSleep status codes', () {
    // Gadgetbridge: HuaweiSleepSessionProvider.sleepStageToActivityKind
    test('1 light, 2 rem, 3 deep, 4 awake, 5 light (nap)', () {
      expect(SleepStageNames.of(1), 'light');
      expect(SleepStageNames.of(2), 'rem');
      expect(SleepStageNames.of(3), 'deep');
      expect(SleepStageNames.of(4), 'awake');
      expect(SleepStageNames.of(5), 'light');
    });

    test('unknown codes stay unknown instead of guessing a stage', () {
      expect(SleepStageNames.of(0), 'unknown');
      expect(SleepStageNames.of(6), 'unknown');
      expect(SleepStageNames.of(9), 'unknown');
    });
  });

  group('decodeSleepStages', () {
    test('expands each run into one minute per minute of duration', () {
      final blob = rle([(30, 1), (45, 3), (15, 2), (10, 4)]);
      final stages = decodeSleepStages(blob, 1796600000);

      expect(stages.length, 100);
      expect(stages.where((s) => s.isLight).length, 30);
      expect(stages.where((s) => s.isDeep).length, 45);
      expect(stages.where((s) => s.isRem).length, 15);
      expect(stages.where((s) => s.isAwake).length, 10);
      expect(stages.first.timestampSec, 1796600000);
      expect(stages[1].timestampSec - stages[0].timestampSec, 60);
    });

    test('a 7 h night decodes to 420 stage minutes', () {
      final blob = rle([(120, 1), (90, 3), (180, 1), (30, 4)]);
      final stages = decodeSleepStages(blob, 1796600000);
      expect(stages.length, 420);
      final asleep = stages.where((s) => !s.isAwake).length;
      expect(asleep, 390);
    });

    test('invalid records are skipped, not shifted', () {
      final good = rle([(10, 1)]);
      final bad = ByteData(8)..setUint8(4, 2); // duration 0
      final zeroStatus = ByteData(8)
        ..setInt32(0, 600, Endian.little)
        ..setUint8(4, 0);
      final blob = Uint8List.fromList(
          [...good, ...bad.buffer.asUint8List(), ...zeroStatus.buffer.asUint8List()]);
      final stages = decodeSleepStages(blob, 0);
      expect(stages.length, 10);
    });

    test('a blob that is not a whole number of 8-byte records is rejected', () {
      expect(decodeSleepStages(Uint8List(12), 0), isEmpty);
      expect(decodeSleepStages(Uint8List(0), 0), isEmpty);
    });
  });
}
