import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

/// Builds a `17/0A` page the way the band does: a 14-byte header plus
/// bitmap-selected records. Bit 0 is heart rate (u8); bit 6 is the inner block
/// whose own bitmap bit 0 is cadence (u16).
HuaweiTlv buildSeriesPage({
  required int workoutNumber,
  required int dataNumber,
  required int startTs,
  required int intervalSec,
  required List<int?> heartRates,
  required List<int?> cadences,
  bool includeInner = true,
}) {
  final bitmap = includeInner ? 0x0041 : 0x0001;
  final innerBitmap = includeInner ? 0x0001 : 0x0000;
  final innerLength = includeInner ? 2 : 0;
  final recordLength = 1 + innerLength;

  final header = ByteData(14);
  header.setUint16(0, workoutNumber, Endian.big);
  header.setUint16(2, dataNumber, Endian.big);
  header.setUint32(4, startTs, Endian.big);
  header.setUint8(8, intervalSec);
  header.setUint16(9, heartRates.length, Endian.big);
  header.setUint8(11, recordLength);
  header.setUint16(12, bitmap, Endian.big);

  final data = ByteData(heartRates.length * recordLength);
  for (var i = 0; i < heartRates.length; i++) {
    final off = i * recordLength;
    data.setUint8(off, heartRates[i] ?? 0);
    if (includeInner) {
      data.setUint16(off + 1, cadences[i] ?? 0, Endian.big);
    }
  }

  final container = HuaweiTlv()
    ..putShort(0x02, workoutNumber)
    ..putShort(0x03, dataNumber)
    ..putBytes(0x04, header.buffer.asUint8List())
    ..putBytes(0x05, data.buffer.asUint8List());
  if (includeInner) {
    container
      ..putByte(0x08, innerLength)
      ..putShort(0x09, innerBitmap);
  }

  return HuaweiTlv()..putTlv(0x81, container);
}

void main() {
  group('17/0A workout sample stream', () {
    test('parses HR + cadence records with a 5 s spacing', () {
      final tlv = buildSeriesPage(
        workoutNumber: 2,
        dataNumber: 1,
        startTs: 1796724603,
        intervalSec: 5,
        heartRates: [117, 118, 0, 121],
        cadences: [156, 158, 160, 162],
      );

      final page = parseWorkoutSeries(tlv);
      expect(page, isNotNull);
      expect(page!.workoutNumber, 2);
      expect(page.dataNumber, 1);
      expect(page.intervalSec, 5);
      expect(page.samples.length, 4);
      expect(
        [for (final s in page.samples) s.timestampSec],
        [1796724603, 1796724608, 1796724613, 1796724618],
      );
      expect([for (final s in page.samples) s.heartRate], [117, 118, null, 121]);
      expect([for (final s in page.samples) s.cadenceSpm], [156, 158, 160, 162]);
    });

    test('a page without the inner block still yields heart rate', () {
      final tlv = buildSeriesPage(
        workoutNumber: 2,
        dataNumber: 1,
        startTs: 1796724603,
        intervalSec: 5,
        heartRates: [150, 151],
        cadences: [0, 0],
        includeInner: false,
      );
      final page = parseWorkoutSeries(tlv)!;
      expect([for (final s in page.samples) s.heartRate], [150, 151]);
      expect(page.samples.every((s) => s.cadenceSpm == null), isTrue);
    });

    test('error frame and truncated payloads return null', () {
      expect(parseWorkoutSeries(HuaweiTlv()..putInt(0x7F, 0x23281)), isNull);
      final bad = HuaweiTlv()
        ..putTlv(
          0x81,
          HuaweiTlv()
            ..putShort(0x02, 2)
            ..putBytes(0x04, Uint8List(14))
            ..putBytes(0x05, Uint8List(2)),
        );
      expect(parseWorkoutSeries(bad), isNull);
    });
  });

  group('track enrichment', () {
    test('attaches the nearest sample within 1.5 intervals', () {
      final track = [
        for (var i = 0; i < 12; i++)
          TrackPoint(
            timestampSec: 1796724603 + i,
            latitude: 3.1247 + i * 0.00001,
            longitude: 101.7761 + i * 0.00001,
          ),
      ];
      final samples = [
        const WorkoutSample(
            timestampSec: 1796724603, heartRate: 117, cadenceSpm: 156),
        const WorkoutSample(
            timestampSec: 1796724608, heartRate: 122, cadenceSpm: 160),
      ];

      final out = enrichTrackWithSeries(track, samples, intervalSec: 5);
      expect(out.length, track.length);
      // Points within 7.5 s of a record take its values.
      expect(out.first.heartRate, 117);
      expect(out[1].heartRate, 117);
      expect(out[4].heartRate, 122);
      expect(out[5].heartRate, 122);
      expect(out[11].heartRate, 122);
      expect(out.first.cadence, 156);
      expect(out.first.altitude, isNull);
    });

    test('leaves points alone when no record is close enough', () {
      final track = [
        const TrackPoint(
            timestampSec: 1796724603, latitude: 3.12, longitude: 101.77),
      ];
      final samples = [
        const WorkoutSample(timestampSec: 1796724900, heartRate: 150),
      ];
      final out = enrichTrackWithSeries(track, samples, intervalSec: 5);
      expect(out.single.heartRate, isNull);
    });
  });

  group('17/08 summary heart rate', () {
    test('0x0C is a min/max pair, not avg/max', () {
      final container = HuaweiTlv()
        ..putShort(0x02, 2)
        ..putInt(0x04, 1796724602)
        ..putInt(0x05, 1796727197)
        ..putBytes(0x0C, Uint8List.fromList([102, 190]))
        ..putByte(0x14, 1)
        ..putInt(0x12, 2594)
        ..putInt(0x07, 6020);
      final summary = WorkoutSummary.parse(HuaweiTlv()..putTlv(0x81, container));

      expect(summary.minHeartRate, 102);
      expect(summary.maxHeartRate, 190);
      expect(summary.avgHeartRate, isNull,
          reason: 'the band reports no average; it is derived from samples');
      expect(summary.duration, 2594);
      expect(summary.distance, 6020);
      expect(summary.typeName, 'Outdoor run');
    });
  });
}
