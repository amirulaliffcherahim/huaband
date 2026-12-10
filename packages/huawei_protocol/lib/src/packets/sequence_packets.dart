import 'dart:math' as math;
import 'dart:typed_data';

import '../constants.dart';
import '../crypto.dart';
import '../frame.dart';
import '../tlv.dart';

/// `0x2C` — file download service used for sequence data, sleep, stress/RRI,
/// and workout GPS tracks (`<id>_gps.bin`).
class FileDownloadService {
  static const int id = 0x2C;
}

class FileType2C {
  static const int sleepState = 0x0E;
  static const int sleepData = 0x0F;
  static const int rri = 0x10;
  static const int gps = 0x11;
  static const int pdr = 0x12;
  static const int sequenceData = 0x16;
  static const int ecgAnalysisData = 0x18;
}

class DictType2C {
  static const int skinTemp = 400012;
  static const int sleepDetails = 700013; // 0x000AAE6D
  static const int arrhythmia = 700004;   // 0x000AAE64
  static const int hrvDetails = 700021;   // 0x000AAE75
}

class FileDownloadInitPacket {
  static const int cmdId = 0x01;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required String fileName,
    required int fileType,
    required int startEpochSec,
    required int endEpochSec,
    int? dictId,
  }) {
    final tlv = HuaweiTlv()
      ..putString(0x01, fileName)
      ..putByte(0x02, fileType)
      ..putInt(0x05, startEpochSec)
      ..putInt(0x06, endEpochSec);
    if (dictId != null && dictId > 0) tlv.putInt(0x0C, dictId);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileDownloadService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static ({int fileType, int fileId, int fileSize, int? error}) parse(
      HuaweiTlv tlv) {
    if (tlv.contains(0x7F)) {
      final err = tlv.getAsIntOr(0x7F, 0);
      if (err != 0x000186A0) {
        return (fileType: 0, fileId: 0, fileSize: 0, error: err);
      }
    }
    return (
      fileType: tlv.contains(0x02) ? tlv.getByte(0x02) : 0,
      fileId: tlv.contains(0x03) ? tlv.getByte(0x03) : 0,
      fileSize: tlv.contains(0x04) ? tlv.getInt(0x04) : 0,
      error: null,
    );
  }
}

class FileInfoPacket {
  static const int cmdId = 0x03;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int fileId,
  }) {
    final tlv = HuaweiTlv()
      ..putByte(0x01, fileId)
      ..putEmpty(0x02)
      ..putEmpty(0x03)
      ..putEmpty(0x04)
      ..putEmpty(0x05);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileDownloadService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static ({int fileId, int timeout, int burstSize, int maxBlockSize, bool noEncrypt})
      parse(HuaweiTlv tlv) {
    final c = tlv.contains(0x81) ? tlv.getObject(0x81) : tlv;
    return (
      // Verified from Pass 2 capture: 2C/03 tag 01 is the file TYPE byte
      // (0x16 sequence, 0x11 gps, 0x12 pdr), echoed in 2C/05 as its own fileId.
      fileId: c.contains(0x01) ? c.getByte(0x01) : 0,
      timeout: c.contains(0x02) ? c.getByte(0x02) : 5,
      burstSize: c.contains(0x03) ? c.getShort(0x03) : 1,
      maxBlockSize: c.contains(0x04) ? c.getInt(0x04) : 4096,
      noEncrypt: c.contains(0x05) ? c.getBoolOr(0x05, false) : false,
    );
  }
}

class RequestBlockPacket {
  static const int cmdId = 0x04;

  /// `2C/04` is `01=<fileType byte> 02=<offset> 03=<size> [| 04=<dictId>]`.
  /// The band identifies the transfer by TYPE, not by a phone-assigned id
  /// (verified Pass 2: TX 2C/04 01=16 / 01=11 / 01=12).
  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int fileType,
    required int offset,
    required int size,
    int? dictId,
    bool noEncrypt = false,
  }) {
    final tlv = HuaweiTlv()
      ..putByte(0x01, fileType)
      ..putInt(0x02, offset)
      ..putInt(0x03, size);
    if (dictId != null &&
        dictId > 0 &&
        fileType == FileType2C.sequenceData) {
      tlv.putInt(0x04, dictId);
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileDownloadService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: !noEncrypt,
    );
  }
}

/// `2C/05` is a bare payload, not TLV: `fileId u8 | offset i32 | unknown u8 | data`.
class BlockResponse {
  final int fileId;
  final int offset;
  final Uint8List data;

  const BlockResponse({
    required this.fileId,
    required this.offset,
    required this.data,
  });

  static BlockResponse? parse(DecodedPacket frame, [ParamsProvider? params]) {
    final raw = frame.rawPayload;
    if (raw.length < 8) return null;
    Uint8List body;
    if (raw[2] == 0x7C &&
        raw[3] == 0x01 &&
        raw[4] == 0x01 &&
        params?.secretKey != null) {
      final outer = HuaweiTlv.parse(raw, 2, raw.length - 2);
      final iv = outer.getBytes(HuaweiConstants.cryptoTagInitVector);
      final ct = outer.getBytes(HuaweiConstants.cryptoTagCipherText);
      body = HuaweiCrypto.decrypt(params!.useGcm, ct, params.secretKey!, iv);
    } else {
      body = Uint8List.sublistView(raw, 2);
    }
    if (body.length < 6) return null;
    final view = ByteData.sublistView(body);
    final fileId = body[0];
    final offset = view.getUint32(1, Endian.big);
    return BlockResponse(
      fileId: fileId,
      offset: offset,
      data: Uint8List.sublistView(body, 6),
    );
  }
}

class FileDownloadCompletePacket {
  static const int cmdId = 0x06;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int fileId,
    int status = 0,
  }) {
    final tlv = HuaweiTlv()
      ..putByte(0x01, fileId)
      ..putByte(0x02, status);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FileDownloadService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

// ---------------------------------------------------------------------------
// Sequence file container
// ---------------------------------------------------------------------------

/// One `SequenceData` record inside a sequence file.
class SequenceRecord {
  final int startTime;
  final int endTime;
  final int dataVersion;
  final int summaryType;
  final Uint8List? summary;
  final Uint8List details;

  const SequenceRecord({
    required this.startTime,
    required this.endTime,
    required this.dataVersion,
    required this.summaryType,
    this.summary,
    required this.details,
  });
}

class SequenceFile {
  final int dataSize;
  final int dictId;
  final int fileType;
  final int fileVersion;
  final List<SequenceRecord> records;

  const SequenceFile({
    required this.dataSize,
    required this.dictId,
    required this.fileType,
    required this.fileVersion,
    required this.records,
  });
}

/// Parses a downloaded `2C` sequence file.
///
/// Big-endian header: `dataSize u32 | dictId u32 | fileType u16 |
/// fileVersion u16 | extra[20]`, then fixed 32-byte record headers:
/// `startTime u32 | endTime u32 | dataVersion u8 | summaryType u8 |
/// summaryLen i16 | detailLen i32 | extra[16]`, followed by the summary
/// (only when dataVersion == 1) and the detail blob.
SequenceFile? parseSequenceFile(Uint8List data) {
  if (data.length < 32) return null;
  final view = ByteData.sublistView(data);

  final dataSize = view.getUint32(0, Endian.big);
  final dictId = view.getUint32(4, Endian.big);
  final fileType = view.getUint16(8, Endian.big);
  final fileVersion = view.getUint16(10, Endian.big);

  var offset = 32;
  final records = <SequenceRecord>[];

  while (data.length - offset >= 32) {
    final startTime = view.getUint32(offset, Endian.big);
    final endTime = view.getUint32(offset + 4, Endian.big);
    final dataVersion = data[offset + 8];
    final summaryType = data[offset + 9];
    final summaryLen = view.getInt16(offset + 10, Endian.big);
    final detailLen = view.getInt32(offset + 12, Endian.big);
    // header fields (12) + 16 extra bytes + 4 already covered = 32 total
    offset += 32;

    Uint8List? summary;
    if (dataVersion == 1 && summaryLen > 0 && data.length - offset >= summaryLen) {
      summary = Uint8List.sublistView(data, offset, offset + summaryLen);
      offset += summaryLen;
    }

    // Guard against the corrupted detailLen seen in some real files.
    if (detailLen <= 0 || detailLen > 20 * 1024 * 1024) break;
    if (data.length - offset < detailLen) break;

    records.add(SequenceRecord(
      startTime: startTime,
      endTime: endTime,
      dataVersion: dataVersion,
      summaryType: summaryType,
      summary: summary,
      details: Uint8List.sublistView(data, offset, offset + detailLen),
    ));
    offset += detailLen;
  }

  return SequenceFile(
    dataSize: dataSize,
    dictId: dictId,
    fileType: fileType,
    fileVersion: fileVersion,
    records: records,
  );
}

/// Decodes a per-second heart-rate detail blob: one signed byte per second,
/// `-1` meaning "no reading".
List<int?> decodePerSecondSamples(Uint8List details) => [
      for (final b in details) (b == 0xFF || b == 0x00) ? null : b,
    ];

// ---------------------------------------------------------------------------
// Per-type detail decoders
// ---------------------------------------------------------------------------

/// The band's TruSleep `status` byte. Codes come from Gadgetbridge's
/// `HuaweiSleepSessionProvider.sleepStageToActivityKind` (checked against the
/// shipped source): 1 light, 2 rem, 3 deep, 4 awake, 5 light (nap).
///
/// The previous table was shifted by one — it called code 1 "awake", which made
/// a normal night read 47% awake.
class SleepStageNames {
  static const Map<int, String> byCode = {
    1: 'light',
    2: 'rem',
    3: 'deep',
    4: 'awake',
    5: 'light', // nap
  };

  static String of(int code) => byCode[code] ?? 'unknown';
}

class SleepStage {
  final int timestampSec;

  /// Raw band status byte.
  final int rawStatus;

  const SleepStage(this.timestampSec, this.rawStatus);

  String get name => SleepStageNames.of(rawStatus);

  bool get isAwake => name == 'awake';
  bool get isDeep => name == 'deep';
  bool get isRem => name == 'rem';
  bool get isLight => name == 'light';
}

/// TruSleep detail blob: little-endian runs of `duration i32 | status u8 |
/// extra[3]` — 8 bytes per record, `duration` in seconds and divisible by 60.
/// Each run expands into one [SleepStage] per minute.
List<SleepStage> decodeSleepStages(Uint8List details, int startTimeSec) {
  if (details.isEmpty || details.length % 8 != 0) return const [];
  final view = ByteData.sublistView(details);
  final out = <SleepStage>[];
  var time = startTimeSec;

  var offset = 0;
  while (details.length - offset >= 8) {
    final duration = view.getInt32(offset, Endian.little);
    final status = details[offset + 4];
    offset += 8; // duration(4) + status(1) + extra(3)

    if (duration == 0 || status == 0 || duration % 60 != 0) continue;
    final minutes = duration ~/ 60;
    if (minutes > 1440) continue;
    for (var i = 0; i < minutes; i++) {
      out.add(SleepStage(time, status));
      time += 60;
    }
  }
  return out;
}

/// A stress sample from the RRI/config stream.
class StressEntry {
  final int startTimeSec;
  final int endTimeSec;
  final int algorithm;
  final int score;
  final int level;
  final int flag;
  final int type;

  const StressEntry({
    required this.startTimeSec,
    required this.endTimeSec,
    required this.algorithm,
    required this.score,
    required this.level,
    required this.flag,
    required this.type,
  });

  /// 0-29 relaxed, 30-59 normal, 60-79 high, 80-100 very high.
  String get label {
    if (score < 30) return 'relaxed';
    if (score < 60) return 'normal';
    if (score < 80) return 'high';
    return 'very high';
  }
}

/// Stress blob: big-endian, `fileSize u64 | bitmap u16 | version u16`, 48-byte
/// header, then 66-byte entries. Only version 3 is implemented — no other
/// version has ever been observed from a band.
List<StressEntry> decodeStressEntries(Uint8List details) {
  if (details.length < 48) return const [];
  final view = ByteData.sublistView(details);
  final version = view.getUint16(10, Endian.big);
  if (version != 3) return const [];

  final out = <StressEntry>[];
  var offset = 48;
  while (details.length - offset >= 66) {
    final start = view.getUint32(offset, Endian.big);
    final end = view.getUint32(offset + 4, Endian.big);
    if (start == 0 || end == 0) {
      offset += 66;
      continue;
    }
    out.add(StressEntry(
      startTimeSec: start,
      endTimeSec: end,
      algorithm: view.getUint32(offset + 8, Endian.big),
      score: details[offset + 12],
      level: details[offset + 13],
      flag: details[offset + 14],
      type: details[offset + 15],
    ));
    offset += 66;
  }
  return out;
}

/// HRV detail blob: one unsigned byte per sample, `0xFF` meaning "no reading".
List<int?> decodeHrvSamples(Uint8List details) => [
      for (final b in details) b == 0xFF ? null : b,
    ];

/// One optical inter-beat interval (RRI in ms) paired with its signal quality
/// index (`sqi`, where 0 = unusable motion/noise artifact).
class RriSqiSample {
  final int timestampSec;
  final int rriMs;
  final int sqi;

  const RriSqiSample({
    required this.timestampSec,
    required this.rriMs,
    required this.sqi,
  });
}

/// Decode `rrisqi_data.bin` (`0x10`) payload into [RriSqiSample]s.
/// Supports packed 3-byte `(u16 LE rri_ms, u8 sqi)` records when a raw detail
/// blob is passed from a [SequenceRecord].
List<RriSqiSample> decodeRriSqiEntries(
  Uint8List details, {
  int startTimeSec = 0,
}) {
  if (details.length < 3) return const [];
  final view = ByteData.sublistView(details);
  final out = <RriSqiSample>[];
  var t = startTimeSec;
  for (var i = 0; i + 3 <= details.length; i += 3) {
    final rri = view.getUint16(i, Endian.little);
    final sqi = details[i + 2];
    if (rri >= 300 && rri <= 2000) {
      out.add(RriSqiSample(timestampSec: t, rriMs: rri, sqi: sqi));
      t += (rri / 1000).round().clamp(1, 3);
    }
  }
  return out;
}

/// SQI-gated + 20% local 5-beat median ectopic filter -> rMSSD (ms) & ln(rMSSD).
({double rmssdMs, double lnRmssd, int validBeats, double avgSqi})?
    computeRmssdFromRri(List<RriSqiSample> samples, {int minSqi = 1}) {
  final gated = [
    for (final s in samples)
      if (s.sqi >= minSqi && s.rriMs >= 300 && s.rriMs <= 2000) s,
  ];
  if (gated.length < 10) return null;

  final clean = <int>[];
  for (var i = 0; i < gated.length; i++) {
    final lo = math.max(0, i - 2);
    final hi = math.min(gated.length - 1, i + 2);
    final win = [for (var j = lo; j <= hi; j++) gated[j].rriMs]..sort();
    final med = win[win.length ~/ 2];
    if ((gated[i].rriMs - med).abs() / med <= 0.20) {
      clean.add(gated[i].rriMs);
    }
  }
  if (clean.length < 10) return null;

  var sumSq = 0.0;
  for (var i = 1; i < clean.length; i++) {
    final d = (clean[i] - clean[i - 1]).toDouble();
    sumSq += d * d;
  }
  final rmssd = math.sqrt(sumSq / (clean.length - 1));
  if (rmssd <= 0) return null;
  final avgSqi = gated.fold<int>(0, (s, e) => s + e.sqi) / gated.length;
  return (
    rmssdMs: (rmssd * 10).round() / 10,
    lnRmssd: (math.log(rmssd) * 1000).round() / 1000,
    validBeats: clean.length,
    avgSqi: (avgSqi * 10).round() / 10,
  );
}

/// Convenience: decode a [SequenceFile] by its record summary codes.
/// `0x03` is treated as sleep stages, anything else falls back to
/// per-second samples so nothing is silently dropped.
({List<SleepStage> stages, List<int?> samples}) decodeSequence(
    SequenceFile file) {
  final stages = <SleepStage>[];
  final samples = <int?>[];
  for (final r in file.records) {
    if (r.summaryType == 0x03) {
      stages.addAll(decodeSleepStages(r.details, r.startTime));
    } else {
      samples.addAll(decodePerSecondSamples(r.details));
    }
  }
  return (stages: stages, samples: samples);
}
