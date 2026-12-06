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
  });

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
      avgHeartRate: hr(0),
      maxHeartRate: hr(1),
      minHeartRate: hr(2),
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

  const TrackPoint({
    required this.timestampSec,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.speed,
  });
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
