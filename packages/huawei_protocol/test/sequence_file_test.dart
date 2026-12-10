import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

/// Builds a sequence file with the documented big-endian layout.
Uint8List buildSequenceFile(List<({int summaryType, Uint8List details})> recs) {
  final body = BytesBuilder();
  var start = 1796200000;
  for (final r in recs) {
    final hdr = ByteData(32);
    hdr.setUint32(0, start, Endian.big);
    hdr.setUint32(4, start + 60, Endian.big);
    hdr.setUint8(8, 2); // dataVersion != 1 -> no summary block
    hdr.setUint8(9, r.summaryType);
    hdr.setInt16(10, 0, Endian.big);
    hdr.setInt32(12, r.details.length, Endian.big);
    body.add(hdr.buffer.asUint8List());
    body.add(r.details);
    start += 60;
  }
  final records = body.toBytes();

  final header = ByteData(32);
  header.setUint32(0, records.length + 32, Endian.big);
  header.setUint32(4, 0, Endian.big); // dictId
  header.setUint16(8, 0x0007, Endian.big); // fileType
  header.setUint16(10, 0x0001, Endian.big); // fileVersion

  return Uint8List.fromList([...header.buffer.asUint8List(), ...records]);
}

void main() {
  test('parses a single-record sequence file', () {
    final file = buildSequenceFile([
      (summaryType: 0x03, details: Uint8List.fromList([70, 72, 0xFF, 75])),
    ]);
    final parsed = parseSequenceFile(file)!;
    expect(parsed.fileType, 0x0007);
    expect(parsed.fileVersion, 1);
    expect(parsed.records.length, 1);
    expect(parsed.records.first.summaryType, 0x03);
    expect(parsed.records.first.startTime, 1796200000);
    expect(parsed.records.first.endTime, 1796200060);
    expect(parsed.records.first.details, [70, 72, 0xFF, 75]);
  });

  test('parses multiple records back to back', () {
    final file = buildSequenceFile([
      (summaryType: 0x03, details: Uint8List.fromList(List.filled(10, 65))),
      (summaryType: 0x04, details: Uint8List.fromList(List.filled(5, 97))),
    ]);
    final parsed = parseSequenceFile(file)!;
    expect(parsed.records.length, 2);
    expect(parsed.records[1].startTime, 1796200060);
    expect(parsed.records[1].details.length, 5);
  });

  test('rejects truncated / empty input', () {
    expect(parseSequenceFile(Uint8List(0)), isNull);
    expect(parseSequenceFile(Uint8List(20)), isNull);
  });

  test('stops cleanly on an absurd detail length', () {
    final file = buildSequenceFile([
      (summaryType: 0x03, details: Uint8List.fromList([1, 2, 3])),
    ]);
    final view = ByteData.sublistView(file);
    view.setInt32(44, 0x7FFFFFFF, Endian.big); // detailLen of record 0
    final parsed = parseSequenceFile(file)!;
    expect(parsed.records, isEmpty);
  });

  test('per-second sample decoding maps 0xFF to null', () {
    final samples = decodePerSecondSamples(
        Uint8List.fromList([70, 0xFF, 0x00, 120]));
    expect(samples, [70, null, null, 120]);
  });

  sleepAndStressTests();
}

Uint8List sleepRun(int seconds, int status) {
  final b = ByteData(8);
  b.setInt32(0, seconds, Endian.little);
  b.setUint8(4, status);
  return b.buffer.asUint8List();
}

Uint8List stressBlob(List<({int start, int end, int score, int level})> rows) {
  final out = BytesBuilder();
  final hdr = ByteData(48);
  hdr.setUint16(10, 3, Endian.big); // version 3
  out.add(hdr.buffer.asUint8List());
  for (final r in rows) {
    final e = ByteData(66);
    e.setUint32(0, r.start, Endian.big);
    e.setUint32(4, r.end, Endian.big);
    e.setUint32(8, 7, Endian.big); // algorithm
    e.setUint8(12, r.score);
    e.setUint8(13, r.level);
    out.add(e.buffer.asUint8List());
  }
  return out.toBytes();
}

void sleepAndStressTests() {
  test('sleep stages expand per minute', () {
    final blob = Uint8List.fromList([
      ...sleepRun(180, 1), // 3 minutes light (1 = light)
      ...sleepRun(60, 3), // 1 minute deep (3 = deep)
    ]);
    final stages = decodeSleepStages(blob, 1796200000);
    expect(stages.length, 4);
    expect(stages[0].name, 'light');
    expect(stages[2].timestampSec, 1796200120);
    expect(stages[3].name, 'deep');
  });

  test('sleep decoder drops invalid runs', () {
    final blob = Uint8List.fromList([
      ...sleepRun(180, 0), // status 0 -> skip
      ...sleepRun(90, 2), // not divisible by 60 -> skip
      ...sleepRun(60, 4), // ok (4 = awake)
    ]);
    final stages = decodeSleepStages(blob, 1000);
    expect(stages.length, 1);
    expect(stages.first.name, 'awake');
  });

  test('stress entries decode with labels', () {
    final blob = stressBlob([
      (start: 1796200000, end: 1796200300, score: 20, level: 1),
      (start: 1796200300, end: 1796200600, score: 85, level: 4),
    ]);
    final e = decodeStressEntries(blob);
    expect(e.length, 2);
    expect(e[0].label, 'relaxed');
    expect(e[1].label, 'very high');
    expect(e[1].startTimeSec, 1796200300);
  });

  test('stress rejects unknown versions', () {
    final blob = stressBlob([
      (start: 1, end: 2, score: 10, level: 1),
    ]);
    final v = ByteData.sublistView(blob);
    v.setUint16(10, 1, Endian.big);
    expect(decodeStressEntries(blob), isEmpty);
  });

  test('hrv samples map 0xFF to null', () {
    expect(decodeHrvSamples(Uint8List.fromList([12, 0xFF, 40])), [12, null, 40]);
  });

  test('RRI/SQI decoder filters low-SQI and >20% ectopic beats before rMSSD', () {
    final raw = BytesBuilder();
    void addBeat(int ms, int sqi) {
      final bd = ByteData(3)
        ..setUint16(0, ms, Endian.little)
        ..setUint8(2, sqi);
      raw.add(bd.buffer.asUint8List());
    }
    for (var i = 0; i < 14; i++) {
      addBeat(i.isEven ? 900 : 940, 100);
      if (i == 5) addBeat(1500, 0);   // low SQI -> dropped
      if (i == 9) addBeat(1400, 100); // >20% ectopic -> dropped
    }
    final parsed = decodeRriSqiEntries(raw.toBytes(), startTimeSec: 1796500000);
    final res = computeRmssdFromRri(parsed);
    expect(res, isNotNull);
    expect(res!.validBeats, 14);
    expect(res.rmssdMs, closeTo(40.0, 0.5));
    expect(res.lnRmssd, closeTo(3.689, 0.02));
  });

  test('2C init packet uses top-level TLV tags (no 0x81 wrapper)', () {
    final params = ParamsProvider()..secretKey = Uint8List(32);
    final frames = FileDownloadInitPacket.encodeRequest(
      params,
      fileName: 'sequence_data',
      fileType: FileType2C.sequenceData,
      startEpochSec: 1796200000,
      endEpochSec: 1796203600,
      dictId: DictType2C.sleepDetails,
    );
    expect(frames.length, 1);
    final f = frames.first;
    // Frame layout: 5A | len16 | 00 | serviceId | commandId | ... | crc16
    expect(f[0], 0x5A);
    expect(f[3], 0x00);
    expect(f[4], 0x2C); // serviceId
    expect(f[5], 0x01); // commandId
  });
}
