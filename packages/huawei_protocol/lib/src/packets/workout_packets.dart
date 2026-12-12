import 'dart:math' as math;
import 'dart:typed_data';

import '../frame.dart';
import '../tlv.dart';

/// `0x17` — workout history.
class WorkoutService {
  static const int id = 0x17;
}

/// One entry from the band's workout index (`17/07`).
class WorkoutRef {
  final int number;
  final int dataCount;
  final int paceCount;
  final int segmentsCount;
  final int spO2Count;
  final int sectionsCount;
  final int trajectoriesData;
  final int divingData;

  const WorkoutRef({
    required this.number,
    required this.dataCount,
    required this.paceCount,
    this.segmentsCount = 0,
    this.spO2Count = 0,
    this.sectionsCount = 0,
    this.trajectoriesData = 0,
    this.divingData = 0,
  });

  bool get hasTrack => trajectoriesData != 0;
}

class WorkoutCountPacket {
  static const int cmdId = 0x07;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int startEpochSec,
    required int endEpochSec,
  }) {
    final tlv = HuaweiTlv()
      ..putTlv(
        0x81,
        HuaweiTlv()
          ..putInt(0x03, startEpochSec)
          ..putInt(0x04, endEpochSec),
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WorkoutService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static ({int count, List<WorkoutRef> refs}) parse(HuaweiTlv tlv) {
    if (!tlv.contains(0x81)) return (count: 0, refs: <WorkoutRef>[]);
    final container = tlv.getObject(0x81);
    final count = container.getShort(0x02);
    final refs = <WorkoutRef>[];
    if (count == 0) return (count: 0, refs: refs);
    for (final sub in container.getObjects(0x85)) {
      final number = sub.getShort(0x06);
      final dataCount = sub.getShort(0x07);
      if (number == 0 && dataCount == 0) continue;
      refs.add(WorkoutRef(
        number: number,
        dataCount: dataCount,
        paceCount: sub.contains(0x08) ? sub.getShort(0x08) : 0,
        segmentsCount: sub.contains(0x09) ? sub.getShort(0x09) : 0,
        spO2Count: sub.contains(0x0C) ? sub.getShort(0x0C) : 0,
        sectionsCount: sub.contains(0x0D) ? sub.getShort(0x0D) : 0,
        trajectoriesData: sub.contains(0x0E) ? sub.getByte(0x0E) : 0,
        divingData: sub.contains(0x0F) ? sub.getByte(0x0F) : 0,
      ));
    }
    return (count: count, refs: refs);
  }
}

/// Band workout type codes seen in `17/08` tag `0x14`.
class WorkoutType {
  static const Map<int, String> names = {
    0x01: 'Outdoor run',
    0x02: 'Outdoor walk',
    0x03: 'Outdoor cycle',
    0x04: 'Indoor run',
    0x05: 'Indoor walk',
    0x06: 'Indoor cycle',
    0x07: 'Free training',
    0x08: 'Elliptical',
    0x09: 'Rowing machine',
    0x0A: 'Pool swim',
    0x0B: 'Open water swim',
    0x0C: 'Hiking',
    0x0D: 'Trail run',
    0x0E: 'Skipping rope',
    0x0F: 'Climbing',
    0x10: 'Yoga',
    0x11: 'Jumping jack',
    0x12: 'Sit-up',
    0x13: 'Push-up',
    0x14: 'High knee',
    0x15: 'Plank',
    0x16: 'Strength',
    0x17: 'Spinning',
    0x18: 'Indoor fitness',
    0x19: 'Golf',
    0x1A: 'Badminton',
    0x1B: 'Table tennis',
    0x1C: 'Tennis',
    0x1D: 'Basketball',
    0x1E: 'Football',
    0x1F: 'Volleyball',
    0x20: 'Baseball',
    0x21: 'Skiing',
    0x22: 'Skating',
    0x23: 'Snowboard',
    0x24: 'Cross-country ski',
    0x25: 'Rowing',
    0x26: 'Surfing',
    0x27: 'Diving',
    0x28: 'Padel',
    0x29: 'Boxing',
    0x2A: 'Martial arts',
    0x2B: 'Dance',
    0x2C: 'Stair climbing',
    0x2D: 'Cross trainer',
    0x2E: 'Frisbee',
    0x2F: 'Sailing',
    0x30: 'Paragliding',
    0xFF: 'Other',
  };

  static String name(int code) => names[code] ?? 'Workout 0x${code.toRadixString(16)}';
}

/// Summary of one workout from `17/08`.
class WorkoutSummary {
  final int number;
  final int? status;
  final int startTime;
  final int endTime;
  final int? calories;
  final int? distance;
  final int? stepCount;
  final int? totalTime;
  final int? duration;
  final int? elevationGain;
  final int? elevationLoss;
  final int? maxAltitude;
  final int? minAltitude;
  final int? workoutLoad;
  final int? aerobicEffect;
  final int? maxMet;
  final int? recoveryTime;
  final int? type;
  final int? swimType;
  final int? strokes;
  final int? avgStrokeRate;
  final int? poolLength;
  final int? laps;
  final int? avgSwolf;
  final int? avgHeartRate;
  final int? maxHeartRate;
  final int? minHeartRate;
  /// Zone boundaries the band used for this workout. Six values for running:
  /// either bpm (HR model) or s/km (pace model), decided by magnitude.
  final List<int>? zoneBounds;
  /// Seconds spent in the first five zones; the band reports no time for the
  /// open-ended top zone.
  final List<int>? zoneSeconds;

  WorkoutSummary({
    required this.number,
    this.status,
    required this.startTime,
    required this.endTime,
    this.calories,
    this.distance,
    this.stepCount,
    this.totalTime,
    this.duration,
    this.elevationGain,
    this.elevationLoss,
    this.maxAltitude,
    this.minAltitude,
    this.workoutLoad,
    this.aerobicEffect,
    this.maxMet,
    this.recoveryTime,
    this.type,
    this.swimType,
    this.strokes,
    this.avgStrokeRate,
    this.poolLength,
    this.laps,
    this.avgSwolf,
    this.avgHeartRate,
    this.maxHeartRate,
    this.minHeartRate,
    this.zoneBounds,
    this.zoneSeconds,

  });
  /// 'pace' when the band stored s/km bounds, otherwise 'bpm'.
  String? get zoneMode {
    final b = zoneBounds;
    if (b == null || b.isEmpty) return null;
    return b.any((v) => v > 300) ? 'pace' : 'bpm';
  }

  String get typeName => WorkoutType.name(type ?? 0xFF);

  Duration get durationValue => Duration(seconds: duration ?? totalTime ?? 0);

  /// Distance in metres (band reports cm for some sports).
  double get distanceMetres => (distance ?? 0).toDouble();

  static WorkoutSummary parse(HuaweiTlv tlv) {
    final c = tlv.contains(0x81) ? tlv.getObject(0x81) : tlv;

    int? hr(int which) {
      if (!c.contains(0x0C)) return null;
      final b = c.getBytes(0x0C);
      return b.length > which ? b[which] : null;
    }

    return WorkoutSummary(
      number: c.getShort(0x02),
      status: c.contains(0x03) ? c.getByte(0x03) : null,
      startTime: c.getInt(0x04),
      endTime: c.getInt(0x05),
      calories: c.contains(0x06) ? c.getInt(0x06) : null,
      distance: c.contains(0x07) ? c.getInt(0x07) : null,
      stepCount: c.contains(0x08) ? c.getInt(0x08) : null,
      totalTime: c.contains(0x09) ? c.getInt(0x09) : null,
      elevationGain: c.contains(0x0B) ? c.getInt(0x0B) : null,
      workoutLoad: c.contains(0x0D) ? c.getInt(0x0D) : null,
      aerobicEffect: c.contains(0x0E) ? c.getInt(0x0E) : null,
      maxMet: c.contains(0x10) ? c.getInt(0x10) : null,
      recoveryTime: c.contains(0x11) ? c.getShort(0x11) : null,
      duration: c.contains(0x12) ? c.getInt(0x12) : null,
      type: c.contains(0x14) ? c.getByte(0x14) : null,
      swimType: c.contains(0x15) ? c.getByte(0x15) : null,
      strokes: c.contains(0x16) ? c.getShort(0x16) : null,
      avgStrokeRate: c.contains(0x17) ? c.getShort(0x17) : null,
      poolLength: c.contains(0x18) ? c.getShort(0x18) : null,
      laps: c.contains(0x19) ? c.getShort(0x19) : null,
      avgSwolf: c.contains(0x1A) ? c.getShort(0x1A) : null,
      elevationLoss: c.contains(0x1B) ? c.getInt(0x1B) : null,
      maxAltitude: c.contains(0x1C) ? c.getInt(0x1C) : null,
      minAltitude: c.contains(0x1D) ? c.getInt(0x1D) : null,
      avgHeartRate: null,
      // Tag 0x0C is a [min, max] pair, not [avg, max]. The band reports no
      // average at all; it is derived from the per-second sample stream
      // (17/0A) or the minute samples, server-side.
      maxHeartRate: hr(1),
      minHeartRate: hr(0),
      zoneBounds: () {
        final out = <int>[];
        for (var t = 0x50; t <= 0x55; t++) {
          if (c.contains(t)) out.add(c.getShort(t));
        }
        return out.isEmpty ? null : out;
      }(),
      zoneSeconds: () {
        final out = <int>[];
        for (var t = 0x56; t <= 0x5A; t++) {
          if (c.contains(t)) out.add(c.getShort(t));
        }
        return out.isEmpty ? null : out;
      }(),
    );
  }
}

class WorkoutTotalsPacket {
  static const int cmdId = 0x08;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int workoutNumber,
  }) {
    final tlv = HuaweiTlv()
      ..putTlv(0x81, HuaweiTlv()..putShort(0x02, workoutNumber));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WorkoutService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `17/0C` pace splits. Wire format is not documented; the request mirrors
/// the captured frame `81{02:workout, 08:page}` and the response carries the
/// blob inside 0x83/0x84.
class WorkoutPacePacket {
  static const int cmdId = 0x0C;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int workoutNumber,
    int page = 0,
  }) {
    final tlv = HuaweiTlv()
      ..putTlv(
        0x81,
        HuaweiTlv()
          ..putShort(0x02, workoutNumber)
          ..putShort(0x08, page),
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WorkoutService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static ({int workoutNumber, Uint8List? raw}) parse(HuaweiTlv tlv) {
    if (!tlv.contains(0x81)) return (workoutNumber: 0, raw: null);
    final c = tlv.getObject(0x81);
    Uint8List? raw;
    for (final tag in const [0x84, 0x83, 0x82]) {
      if (c.contains(tag)) {
        raw = c.getBytes(tag);
        break;
      }
    }
    return (
      workoutNumber: c.contains(0x02) ? c.getShort(0x02) : 0,
      raw: raw,
    );
  }
}

class WorkoutDataPacket {
  static const int cmdId = 0x0A;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int workoutNumber,
    required int dataNumber,
  }) {
    final tlv = HuaweiTlv()
      ..putTlv(
        0x81,
        HuaweiTlv()
          ..putShort(0x02, workoutNumber)
          ..putShort(0x03, dataNumber)
          ..putByte(0x06, 1)
          ..putEmpty(0x07),
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WorkoutService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  /// Returns the raw per-data-number payload; the walker also exposes the
  /// parsed header so callers can log it.
  static ({int workoutNumber, int dataNumber, Uint8List? raw}) parse(
      HuaweiTlv tlv) {
    if (!tlv.contains(0x81)) {
      return (workoutNumber: 0, dataNumber: 0, raw: null);
    }
    final c = tlv.getObject(0x81);
    final workoutNumber = c.contains(0x02) ? c.getShort(0x02) : 0;
    final dataNumber = c.contains(0x03) ? c.getShort(0x03) : 0;
    Uint8List? raw;
    if (c.contains(0x84)) {
      raw = c.getBytes(0x84);
    } else if (c.contains(0x82)) {
      raw = c.getBytes(0x82);
    }
    return (workoutNumber: workoutNumber, dataNumber: dataNumber, raw: raw);
  }
}

/// One GPS point of a workout track.
class TrackPoint {
  final int timestampSec;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? speed;
  /// Per-point heart rate, when the 17/0A sample stream was merged in.
  final int? heartRate;
  /// Per-point cadence (spm), when the 17/0A sample stream was merged in.
  final int? cadence;
  /// Running dynamics from 17/0A (null when the band did not report them).
  final int? strideLengthMm;
  final int? groundContactMs;
  final int? verticalOscillation;
  final int? foreFootPct;
  final int? midFootPct;
  final int? backFootPct;
  final int? impact;
  final int? eversionDeg;

  const TrackPoint({
    required this.timestampSec,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.speed,
    this.heartRate,
    this.cadence,
    this.strideLengthMm,
    this.groundContactMs,
    this.verticalOscillation,
    this.foreFootPct,
    this.midFootPct,
    this.backFootPct,
    this.impact,
    this.eversionDeg,
  });

  bool get hasGait =>
      strideLengthMm != null ||
      groundContactMs != null ||
      verticalOscillation != null ||
      foreFootPct != null;

  TrackPoint copyWith({
    double? altitude,
    double? speed,
    int? heartRate,
    int? cadence,
    int? strideLengthMm,
    int? groundContactMs,
    int? verticalOscillation,
    int? foreFootPct,
    int? midFootPct,
    int? backFootPct,
    int? impact,
    int? eversionDeg,
  }) =>
      TrackPoint(
        timestampSec: timestampSec,
        latitude: latitude,
        longitude: longitude,
        altitude: altitude ?? this.altitude,
        speed: speed ?? this.speed,
        heartRate: heartRate ?? this.heartRate,
        cadence: cadence ?? this.cadence,
        strideLengthMm: strideLengthMm ?? this.strideLengthMm,
        groundContactMs: groundContactMs ?? this.groundContactMs,
        verticalOscillation: verticalOscillation ?? this.verticalOscillation,
        foreFootPct: foreFootPct ?? this.foreFootPct,
        midFootPct: midFootPct ?? this.midFootPct,
        backFootPct: backFootPct ?? this.backFootPct,
        impact: impact ?? this.impact,
        eversionDeg: eversionDeg ?? this.eversionDeg,
      );
}

/// Minimal GPX 1.1 writer — good enough for Strava / Komoot imports.
String buildGpx({
  required String name,
  required List<TrackPoint> points,
  String? type,
}) {
  final buf = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="HuaBand" '
        'xmlns="http://www.topografix.com/GPX/1/1">')
    ..writeln('  <trk>')
    ..writeln('    <name>${_xml(name)}</name>');
  if (type != null) buf.writeln('    <type>${_xml(type)}</type>');
  buf.writeln('    <trkseg>');
  for (final p in points) {
    buf.write('      <trkpt lat="${p.latitude.toStringAsFixed(7)}" '
        'lon="${p.longitude.toStringAsFixed(7)}">');
    if (p.altitude != null) {
      buf.write('<ele>${p.altitude!.toStringAsFixed(1)}</ele>');
    }
    buf.write('<time>${_iso(p.timestampSec)}</time>');
    if (p.speed != null) {
      buf.write('<extensions><speed>${p.speed!.toStringAsFixed(2)}</speed>'
          '</extensions>');
    }
    buf.writeln('</trkpt>');
  }
  buf
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..writeln('</gpx>');
  return buf.toString();
}

String _iso(int epochSec) => DateTime.fromMillisecondsSinceEpoch(
      epochSec * 1000,
      isUtc: true,
    ).toIso8601String();

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Parser for the band's compressed GPS trajectory blob (`HuaweiGpsParser`).
///
/// Layout (little-endian):
///   0x00..0x1F  trim/reserved
///   0x20        fileType   — low 2 bits == 0b11 means altitude is present
///   0x21        timestamp  (u32)
///   0x25        lon_start  (f64, degrees)
///   0x2D        lat_start  (f64, degrees)
///   0x35        alt_start  (f64, only when altitude present)
///   then padding to 62 (no alt) / 70 (alt)
///   then fixed-size records of 15 bytes (no alt) / 19 bytes (alt):
///     i16 timeDelta, i16 bearingCentiDeg, f32 lonDelta, f32 latDelta,
///     u8 accuracy, u8 velocity, u8 paused, [i16 altitude, i16 altUnknown]
///
/// Deltas are radians scaled by the Krassovsky (1940) radius, so positions are
/// reconstructed relative to the first fix.
List<TrackPoint> parseHuaweiGps(Uint8List data) {
  const deg2rad = 0.017453292519943;
  const radius = 6378245.0;

  if (data.length < 0x21) return const [];
  final view = ByteData.sublistView(data);

  final fileType = data[0x20];
  final hasAltitude = (fileType & 0x03) == 0x03;

  var offset = 0x21;
  final startTimestamp = view.getUint32(offset, Endian.little);
  offset += 4;
  final startLonDeg = _f64(view, offset);
  offset += 8;
  final startLatDeg = _f64(view, offset);
  offset += 8;
  var altitude = 0.0;
  if (hasAltitude) {
    altitude = _f64(view, offset);
    offset += 8;
  }

  final recordSize = hasAltitude ? 19 : 15;
  offset = hasAltitude ? 70 : 62;
  if (offset >= data.length) return const [];

  final startLat = startLatDeg * deg2rad;
  final startLon = startLonDeg * deg2rad;
  final cosLat = _cos(startLat);

  var time = startTimestamp;
  var lat = startLat;
  var lon = startLon;

  final points = <TrackPoint>[];
  while (data.length - offset > recordSize) {
    final timeDelta = view.getInt16(offset, Endian.little);
    offset += 2;
    offset += 2; // bearing (unused)
    final lonDelta = view.getFloat32(offset, Endian.little);
    offset += 4;
    final latDelta = view.getFloat32(offset, Endian.little);
    offset += 4;
    offset += 2; // accuracy + velocity (unused)
    offset += 1; // paused flag

    time += timeDelta;
    lat += latDelta;
    lon += lonDelta;

    if (hasAltitude) {
      altitude = view.getInt16(offset, Endian.little).toDouble();
      offset += 4; // altitude + trailing unknown
    }

    points.add(TrackPoint(
      timestampSec: time,
      latitude: (lat / radius + startLat) / deg2rad,
      longitude: (lon / radius / cosLat + startLon) / deg2rad,
      altitude: hasAltitude ? altitude : null,
    ));
  }
  return points;
}

double _f64(ByteData view, int offset) => view.getFloat64(offset, Endian.little);

double _cos(double x) => math.cos(x);

/// One record of the band's per-workout sample stream (`17/0A`).
///
/// This stream is NOT a GPS blob: each record is a fixed-width, bitmap-selected
/// tuple starting at the header timestamp and spacing by `intervalSec`. It is
/// the only place the band reports per-point heart rate and cadence, which is
/// why a track stored without it had no HR line, no TRIMP and no zone split.
class WorkoutSample {
  final int timestampSec;
  final int? heartRate;
  final int? cadenceSpm;
  final int? stepRate;
  final int? calories;
  // --- outer bitmap extras ---
  final int? speedCmS;      // bit 1, u16 (unit unverified: assume cm/s)
  final int? altitudeM;     // bit 5, int32 (unit unverified)
  final int? strokeRate;    // bit 4
  final int? swolf;         // bit 3
  final int? frequency;     // bit 8
  final int? cyclingPower;  // bit 9
  // --- inner (gait) bitmap, 23 fields ---
  final int? cadenceRaw;    // bit 0 (same value as cadenceSpm when present)
  final int? stepLengthMm;  // bit 1
  final int? groundContactMs; // bit 2
  final int? impact;        // bit 3
  final int? verticalOscillation; // bit 4 (Gadgetbridge: swingAngle)
  final int? foreFootPct;   // bit 5
  final int? midFootPct;    // bit 6
  final int? backFootPct;   // bit 7
  final int? eversionDeg;   // bit 8
  final int? hangTimeMs;    // bit 9
  final int? impactHangRate; // bit 10
  final int? rideCadence;   // bit 11
  final int? ap;            // bit 12  (u16/10)
  final int? vo;            // bit 13  (u16/10)
  final int? gtb;           // bit 14  (u16/100)
  final int? vr;            // bit 15  (u16/10)
  final int? ceiling;       // bit 16
  final int? temperatureC;  // bit 17
  final int? spo2Pct;       // bit 18
  final int? cns;           // bit 19

  const WorkoutSample({
    required this.timestampSec,
    this.heartRate,
    this.cadenceSpm,
    this.stepRate,
    this.calories,
    this.speedCmS,
    this.altitudeM,
    this.strokeRate,
    this.swolf,
    this.frequency,
    this.cyclingPower,
    this.cadenceRaw,
    this.stepLengthMm,
    this.groundContactMs,
    this.impact,
    this.verticalOscillation,
    this.foreFootPct,
    this.midFootPct,
    this.backFootPct,
    this.eversionDeg,
    this.hangTimeMs,
    this.impactHangRate,
    this.rideCadence,
    this.ap,
    this.vo,
    this.gtb,
    this.vr,
    this.ceiling,
    this.temperatureC,
    this.spo2Pct,
    this.cns,
  });

  /// True when any running-dynamics field is non-null.
  bool get hasGait =>
      stepLengthMm != null ||
      groundContactMs != null ||
      verticalOscillation != null ||
      foreFootPct != null ||
      impact != null ||
      eversionDeg != null;
}

/// Header + records of one `17/0A` page.
class WorkoutSeries {
  final int workoutNumber;
  final int dataNumber;
  final int startTimestamp;
  final int intervalSec;
  final int bitmap;
  final int innerBitmap;
  final List<WorkoutSample> samples;

  const WorkoutSeries({
    required this.workoutNumber,
    required this.dataNumber,
    required this.startTimestamp,
    required this.intervalSec,
    required this.bitmap,
    required this.innerBitmap,
    required this.samples,
  });

  bool get isEmpty => samples.isEmpty;
}

/// Byte widths of the outer record fields, indexed by bitmap bit.
/// `-1` marks the variable-length inner block (bit 6).
const List<int> _outerFieldBytes = [1, 2, 1, 2, 2, 4, -1, 2, 2, 2];

/// Byte widths of the inner record fields, indexed by inner-bitmap bit.
const List<int> _innerFieldBytes = [
  2, 2, 2, 1, 2, 1, 1, 1, 1, 2, 2, 1, 2, 2, 2, 2, 1, 1, 1, 2, 2, 1, 2
];

/// Parses one `17/0A` response page (`HuaweiWorkoutData`).
///
/// Layout (big-endian, per the official client):
///   `81/02` workout number, `81/03` data number
///   `81/04` 14-byte header — u16 number, u16 dataNumber, u32 timestamp,
///           u8 interval, u16 count, u8 recordLength, u16 bitmap
///   `81/05` records, `count × recordLength` bytes
///   `81/08` inner block length, `81/09` inner bitmap
///
/// Returns null when the payload is an error frame or truncated.
WorkoutSeries? parseWorkoutSeries(HuaweiTlv tlv) {
  if (!tlv.contains(0x81)) return null;
  final c = tlv.getObject(0x81);
  if (!c.contains(0x04) || !c.contains(0x05)) return null;

  final header = c.getBytes(0x04);
  if (header.length < 14) return null;
  final hv = ByteData.sublistView(header);
  final workoutNumber = hv.getUint16(0, Endian.big);
  final dataNumber = hv.getUint16(2, Endian.big);
  final startTimestamp = hv.getUint32(4, Endian.big);
  final intervalSec = hv.getUint8(8);
  final count = hv.getUint16(9, Endian.big);
  final recordLength = hv.getUint8(11);
  final bitmap = hv.getUint16(12, Endian.big);

  final data = c.getBytes(0x05);
  if (count <= 0 || recordLength <= 0 || data.length < count * recordLength) {
    return null;
  }
  final innerLength = c.contains(0x08) ? c.getAsInt(0x08) : 0;
  final innerBitmap = c.contains(0x09) ? c.getAsInt(0x09) : 0;

  final dv = ByteData.sublistView(data);
  final samples = <WorkoutSample>[];
  var off = 0;
  for (var i = 0; i < count; i++) {
    final recordStart = off;
    int? hr;
    int? cadence;
    int? stepRate;
    int? calories;
    int? speedCmS;
    int? altitudeM;
    int? strokeRate;
    int? swolf;
    int? frequency;
    int? cyclingPower;
    // inner (gait) fields
    int? iCadence, iStepLen, iGct, iImpact, iSwing, iFore, iMid, iBack;
    int? iEversion, iHang, iImpactHang, iRideCad, iAp, iVo, iGtb, iVr;
    int? iCeiling, iTemp, iSpo2, iCns;

    for (var bit = 0; bit < _outerFieldBytes.length; bit++) {
      if ((bitmap & (1 << bit)) == 0) continue;
      if (bit == 6) {
        // Inner block: the full running-dynamics tuple (23 fields).
        var innerOff = off;
        final innerEnd = innerLength > 0 ? off + innerLength : off;
        for (var ib = 0; ib < _innerFieldBytes.length; ib++) {
          if ((innerBitmap & (1 << ib)) == 0) continue;
          final w = _innerFieldBytes[ib];
          if (innerOff + w > data.length || innerOff + w > innerEnd) break;
          int readU8() => dv.getUint8(innerOff);
          int readU16() => dv.getUint16(innerOff, Endian.big);
          switch (ib) {
            case 0: iCadence = readU16(); break;
            case 1: iStepLen = readU16(); break;
            case 2: iGct = readU16(); break;
            case 3: iImpact = readU8(); break;
            case 4: iSwing = readU16(); break;
            case 5: iFore = readU8(); break;
            case 6: iMid = readU8(); break;
            case 7: iBack = readU8(); break;
            case 8: iEversion = readU8(); break;
            case 9: iHang = readU16(); break;
            case 10: iImpactHang = readU16(); break;
            case 11: iRideCad = readU8(); break;
            case 12: iAp = (readU16() / 10).round(); break;
            case 13: iVo = (readU16() / 10).round(); break;
            case 14: iGtb = (readU16() / 100).round(); break;
            case 15: iVr = (readU16() / 10).round(); break;
            case 16: iCeiling = readU8(); break;
            case 17: iTemp = readU8(); break;
            case 18: iSpo2 = readU8(); break;
            case 19: iCns = readU16(); break;
          }
          innerOff += w;
        }
        if (iCadence != null) cadence = iCadence;
        off += innerLength;
        continue;
      }
      final w = _outerFieldBytes[bit];
      if (w <= 0 || off + w > data.length) break;
      switch (bit) {
        case 0:
          hr = dv.getUint8(off);
          break;
        case 1:
          speedCmS = dv.getUint16(off, Endian.big);
          break;
        case 2:
          stepRate = dv.getUint8(off);
          break;
        case 3:
          swolf = dv.getUint16(off, Endian.big);
          break;
        case 4:
          strokeRate = dv.getUint16(off, Endian.big);
          break;
        case 5:
          altitudeM = dv.getInt32(off, Endian.big);
          break;
        case 7:
          calories = dv.getUint16(off, Endian.big);
          break;
        case 8:
          frequency = dv.getUint16(off, Endian.big);
          break;
        case 9:
          cyclingPower = dv.getUint16(off, Endian.big);
          break;
      }
      off += w;
    }

    // Firmware that omits inner-bit 0 still reports stepRate (outer bit 2):
    // that IS cadence in steps per minute.
    final cadenceFinal = (cadence != null && cadence > 0 && cadence < 300)
        ? cadence
        : (stepRate != null && stepRate > 0 && stepRate < 300 ? stepRate : null);
    // speed raw is decimetres per second (16..26 for a 1.6-2.6 m/s run);
    // stride = speed / (cadence/60), reported in mm per step.
    final speedMps = (speedCmS != null && speedCmS > 0) ? speedCmS / 10.0 : null;
    final strideMm = (iStepLen != null && iStepLen > 0)
        ? iStepLen
        : (speedMps != null && cadenceFinal != null && cadenceFinal > 0)
            ? ((speedMps / (cadenceFinal / 60.0)) * 1000).round()
            : null;

    samples.add(WorkoutSample(
      timestampSec: startTimestamp + intervalSec * i,
      heartRate: (hr != null && hr > 25 && hr < 250) ? hr : null,
      cadenceSpm: cadenceFinal,
      stepRate: (stepRate != null && stepRate > 0) ? stepRate : null,
      calories: calories,
      speedCmS: (speedCmS != null && speedCmS > 0) ? speedCmS : null,
      altitudeM: altitudeM,
      strokeRate: strokeRate,
      swolf: swolf,
      frequency: frequency,
      cyclingPower: cyclingPower,
      cadenceRaw: iCadence,
      stepLengthMm: strideMm,
      groundContactMs: (iGct != null && iGct > 0) ? iGct : null,
      impact: iImpact,
      verticalOscillation: (iSwing != null && iSwing > 0) ? iSwing : null,
      foreFootPct: (iFore != null && iFore > 0) ? iFore : null,
      midFootPct: (iMid != null && iMid > 0) ? iMid : null,
      backFootPct: (iBack != null && iBack > 0) ? iBack : null,
      eversionDeg: iEversion,
      hangTimeMs: iHang,
      impactHangRate: iImpactHang,
      rideCadence: iRideCad,
      ap: iAp,
      vo: iVo,
      gtb: iGtb,
      vr: iVr,
      ceiling: iCeiling,
      temperatureC: iTemp,
      spo2Pct: iSpo2,
      cns: iCns,
    ));

    // Trust the header record length over a partial bitmap walk.
    off = recordStart + recordLength;
    if (off > data.length) break;
  }

  return WorkoutSeries(
    workoutNumber: workoutNumber,
    dataNumber: dataNumber,
    startTimestamp: startTimestamp,
    intervalSec: intervalSec,
    bitmap: bitmap,
    innerBitmap: innerBitmap,
    samples: samples,
  );
}

/// Merges the `17/0A` heart-rate/cadence series into a 1 Hz GPS track.
///
/// A point only takes a value from a record within `intervalSec × 1.5`; wider
/// gaps are left null rather than smeared across the run.
List<TrackPoint> enrichTrackWithSeries(
  List<TrackPoint> track,
  List<WorkoutSample> samples, {
  int intervalSec = 5,
}) {
  if (track.isEmpty || samples.isEmpty) return track;
  final tolerance = (intervalSec <= 0 ? 5 : intervalSec) * 1.5;
  final out = <TrackPoint>[];
  var j = 0;
  for (final p in track) {
    while (j + 1 < samples.length && samples[j + 1].timestampSec <= p.timestampSec) {
      j++;
    }
    WorkoutSample? best;
    var bestDelta = double.infinity;
    final lo = math.max(0, j - 1);
    final hi = math.min(samples.length - 1, j + 1);
    for (var k = lo; k <= hi; k++) {
      final d = (samples[k].timestampSec - p.timestampSec).abs().toDouble();
      if (d < bestDelta) {
        bestDelta = d;
        best = samples[k];
      }
    }
    if (best == null || bestDelta > tolerance) {
      out.add(p);
      continue;
    }
    out.add(p.copyWith(
      heartRate: best.heartRate,
      cadence: best.cadenceSpm,
      speed: (best.speedCmS != null && best.speedCmS! > 0)
          ? best.speedCmS! / 10.0
          : p.speed,
      strideLengthMm: best.stepLengthMm,
      groundContactMs: best.groundContactMs,
      verticalOscillation: best.verticalOscillation,
      foreFootPct: best.foreFootPct,
      midFootPct: best.midFootPct,
      backFootPct: best.backFootPct,
      impact: best.impact,
      eversionDeg: best.eversionDeg,
    ));
  }
  return out;
}
